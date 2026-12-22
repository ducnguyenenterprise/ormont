//! Sealing one record. The record id is authenticated with the content, so the server cannot
//! hand one record's bytes back under another record's id.

use uuid::Uuid;
use zeroize::Zeroizing;

use crate::{
    CoreError,
    sealed_box::{self, Key, SealedBox},
};

/// Encrypts a record under the account's data key.
#[uniffi::export]
pub fn seal_record(
    data_key: Vec<u8>,
    record_id: String,
    plaintext: Vec<u8>,
) -> Result<Vec<u8>, CoreError> {
    let key = parse_key(data_key)?;
    let id = parse_id(&record_id)?;
    Ok(sealed_box::seal(&key, id.as_bytes(), &plaintext))
}

/// Decrypts a record. Fails if a single byte changed or the record id is not the one it was
/// sealed for.
#[uniffi::export]
pub fn open_record(
    data_key: Vec<u8>,
    record_id: String,
    sealed: Vec<u8>,
) -> Result<Vec<u8>, CoreError> {
    let key = parse_key(data_key)?;
    let id = parse_id(&record_id)?;
    SealedBox::parse(&sealed)?
        .open(&key, id.as_bytes())
        .ok_or(CoreError::Tampered)
}

fn parse_key(data_key: Vec<u8>) -> Result<Zeroizing<Key>, CoreError> {
    let data_key = Zeroizing::new(data_key);
    Key::try_from(data_key.as_slice())
        .map(Zeroizing::new)
        .map_err(|_| CoreError::InvalidInput)
}

fn parse_id(record_id: &str) -> Result<Uuid, CoreError> {
    Uuid::parse_str(record_id).map_err(|_| CoreError::InvalidInput)
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10";
    const OTHER_ID: &str = "0b9b7f0e-8a52-4d0f-9f55-1d3c2b4a5e61";

    fn key() -> Vec<u8> {
        vec![7; 32]
    }

    fn sealed() -> Vec<u8> {
        seal_record(key(), ID.into(), b"Coffee 45000".to_vec()).unwrap()
    }

    #[test]
    fn a_sealed_record_opens_again() {
        let opened = open_record(key(), ID.into(), sealed()).unwrap();

        assert_eq!(opened, b"Coffee 45000");
    }

    #[test]
    fn the_id_is_the_same_in_either_letter_case() {
        // Swift writes UUIDs in capitals, the server in lower case.
        let opened = open_record(key(), ID.to_uppercase(), sealed()).unwrap();

        assert_eq!(opened, b"Coffee 45000");
    }

    #[test]
    fn a_record_moved_to_another_id_does_not_open() {
        let result = open_record(key(), OTHER_ID.into(), sealed());

        assert_eq!(result.err(), Some(CoreError::Tampered));
    }

    #[test]
    fn any_altered_byte_is_detected() {
        let original = sealed();
        for position in 0..original.len() {
            let mut altered = original.clone();
            altered[position] ^= 1;

            let result = open_record(key(), ID.into(), altered);

            assert_eq!(result.err(), Some(CoreError::Tampered), "byte {position}");
        }
    }

    #[test]
    fn another_account_cannot_open_the_record() {
        let result = open_record(vec![8; 32], ID.into(), sealed());

        assert_eq!(result.err(), Some(CoreError::Tampered));
    }

    #[test]
    fn refuses_a_short_key_and_a_malformed_id() {
        let short_key = seal_record(vec![7; 16], ID.into(), Vec::new());
        let bad_id = seal_record(key(), "expense-1".into(), Vec::new());

        assert_eq!(short_key.err(), Some(CoreError::InvalidInput));
        assert_eq!(bad_id.err(), Some(CoreError::InvalidInput));
    }
}
