//! The one format for encrypted bytes, on disk and on the wire:
//! `version (1) || nonce (24) || XChaCha20-Poly1305 ciphertext and tag`.

use chacha20poly1305::{
    KeyInit, XChaCha20Poly1305, XNonce,
    aead::{Aead, Payload},
};

use crate::{CoreError, random};

const VERSION: u8 = 1;
const NONCE_LEN: usize = 24;

pub(crate) type Key = [u8; 32];

pub(crate) fn seal(key: &Key, associated_data: &[u8], plaintext: &[u8]) -> Vec<u8> {
    // 24 random bytes are safe to draw per message; no counter has to be stored or synced.
    seal_with_nonce(key, random(), associated_data, plaintext)
}

fn seal_with_nonce(
    key: &Key,
    nonce: [u8; NONCE_LEN],
    associated_data: &[u8],
    plaintext: &[u8],
) -> Vec<u8> {
    let payload = Payload {
        msg: plaintext,
        aad: associated_data,
    };
    let ciphertext = XChaCha20Poly1305::new(&(*key).into())
        .encrypt(&XNonce::from(nonce), payload)
        .expect("a record is far below the cipher's length limit");
    [&[VERSION][..], &nonce, &ciphertext].concat()
}

/// Opening has two steps so that callers can tell an unreadable box (`parse` fails) from a key,
/// id or content that does not match (`open` returns `None`).
pub(crate) struct SealedBox<'a> {
    nonce: [u8; NONCE_LEN],
    ciphertext: &'a [u8],
}

impl<'a> SealedBox<'a> {
    pub(crate) fn parse(bytes: &'a [u8]) -> Result<Self, CoreError> {
        let [VERSION, rest @ ..] = bytes else {
            return Err(CoreError::Tampered);
        };
        let (nonce, ciphertext) = rest.split_first_chunk().ok_or(CoreError::Tampered)?;
        Ok(Self {
            nonce: *nonce,
            ciphertext,
        })
    }

    pub(crate) fn open(&self, key: &Key, associated_data: &[u8]) -> Option<Vec<u8>> {
        let payload = Payload {
            msg: self.ciphertext,
            aad: associated_data,
        };
        XChaCha20Poly1305::new(&(*key).into())
            .decrypt(&XNonce::from(self.nonce), payload)
            .ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // draft-irtf-cfrg-xchacha-03, appendix A.3.1.
    const PLAINTEXT: &[u8] = b"Ladies and Gentlemen of the class of '99: If I could offer you \
only one tip for the future, sunscreen would be it.";
    const ASSOCIATED_DATA: [u8; 12] = [
        0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7,
    ];
    const CIPHERTEXT_AND_TAG: &str = "\
bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb\
731c7f1b0b4aa6440bf3a82f4eda7e39ae64c6708c54c216cb96b72e1213b452\
2f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f76b2383565d3fff9\
21f9664c97637da9768812f615c68b13b52e\
c0875924c1c7987947deafd8780acf49";

    fn vector_key() -> Key {
        std::array::from_fn(|i| 0x80 + i as u8)
    }

    fn vector_nonce() -> [u8; NONCE_LEN] {
        std::array::from_fn(|i| 0x40 + i as u8)
    }

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|byte| format!("{byte:02x}")).collect()
    }

    #[test]
    fn matches_the_published_xchacha20_poly1305_vector() {
        let sealed = seal_with_nonce(&vector_key(), vector_nonce(), &ASSOCIATED_DATA, PLAINTEXT);

        assert_eq!(sealed[0], VERSION);
        assert_eq!(sealed[1..25], vector_nonce());
        assert_eq!(hex(&sealed[25..]), CIPHERTEXT_AND_TAG);
        let opened = SealedBox::parse(&sealed)
            .unwrap()
            .open(&vector_key(), &ASSOCIATED_DATA);
        assert_eq!(opened.as_deref(), Some(PLAINTEXT));
    }

    #[test]
    fn every_seal_draws_a_new_nonce() {
        let key = vector_key();

        assert_ne!(seal(&key, b"", b"same"), seal(&key, b"", b"same"));
    }

    #[test]
    fn an_unknown_version_byte_is_unreadable() {
        let mut sealed = seal(&vector_key(), b"", b"coffee");
        sealed[0] = 2;

        assert_eq!(SealedBox::parse(&sealed).err(), Some(CoreError::Tampered));
    }

    #[test]
    fn a_truncated_box_is_unreadable() {
        for bytes in [&[][..], &[VERSION], &[VERSION; NONCE_LEN]] {
            assert_eq!(SealedBox::parse(bytes).err(), Some(CoreError::Tampered));
        }
    }
}
