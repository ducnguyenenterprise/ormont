//! Account keys. A password is stretched with Argon2id and split with HKDF into two keys:
//! `auth_key`, which proves the password to the sync server, and `wrap_key`, which never leaves
//! this module and seals the random `data_key` that encrypts the records.

use argon2::{Algorithm, Argon2, Params, Version};
use hkdf::Hkdf;
use sha2::Sha256;
use zeroize::Zeroizing;

use crate::{
    CoreError, random,
    sealed_box::{self, Key, SealedBox},
};

pub const SALT_LEN: usize = 16;

const AUTH_KEY_INFO: &[u8] = b"ormont/v1/auth";
const WRAP_KEY_INFO: &[u8] = b"ormont/v1/wrap";
/// The data key is the only thing `wrap_key` ever seals, so there is no id to bind it to.
const NO_ASSOCIATED_DATA: &[u8] = b"";

/// Argon2id cost settings, stored with the account so they can be raised for new accounts later.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct KdfParams {
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
}

impl Default for KdfParams {
    fn default() -> Self {
        Self {
            memory_kib: 64 * 1024,
            iterations: 3,
            parallelism: 1,
        }
    }
}

impl KdfParams {
    /// A second device takes these from the sync server, which is not trusted: weaker settings
    /// would make the auth key cheap to brute-force, huge ones would exhaust the device. The lower
    /// bounds stay where they are when the defaults rise, or older accounts could not be opened.
    fn is_acceptable(self) -> bool {
        (64 * 1024..=256 * 1024).contains(&self.memory_kib)
            && (3..=16).contains(&self.iterations)
            && (1..=4).contains(&self.parallelism)
    }
}

#[derive(uniffi::Record)]
pub struct NewAccountKeys {
    pub salt: Vec<u8>,
    pub params: KdfParams,
    pub wrapped_data_key: Vec<u8>,
    pub auth_key: Vec<u8>,
    pub data_key: Vec<u8>,
}

#[derive(uniffi::Record)]
pub struct UnlockedKeys {
    pub auth_key: Vec<u8>,
    pub data_key: Vec<u8>,
}

/// Creates the keys of a new account. Slow on purpose: call it off the main thread.
#[uniffi::export]
pub fn create_account_keys(password: String) -> Result<NewAccountKeys, CoreError> {
    let password = Zeroizing::new(password);
    let salt: [u8; SALT_LEN] = random();
    let params = KdfParams::default();
    let keys = DerivedKeys::new(&password, &salt, params)?;
    let data_key = Zeroizing::new(random::<32>());

    Ok(NewAccountKeys {
        salt: salt.to_vec(),
        params,
        wrapped_data_key: sealed_box::seal(&keys.wrap, NO_ASSOCIATED_DATA, data_key.as_slice()),
        auth_key: keys.auth.to_vec(),
        data_key: data_key.to_vec(),
    })
}

/// Derives the key that signs this account in on a sync server. Slow on purpose.
#[uniffi::export]
pub fn derive_auth_key(
    password: String,
    salt: Vec<u8>,
    params: KdfParams,
) -> Result<Vec<u8>, CoreError> {
    let password = Zeroizing::new(password);
    Ok(DerivedKeys::new(&password, &salt, params)?.auth.to_vec())
}

/// Checks a password by opening the account's data key with it. Slow on purpose.
#[uniffi::export]
pub fn unlock_account(
    password: String,
    salt: Vec<u8>,
    params: KdfParams,
    wrapped_data_key: Vec<u8>,
) -> Result<UnlockedKeys, CoreError> {
    let password = Zeroizing::new(password);
    let wrapped = SealedBox::parse(&wrapped_data_key)?;
    let keys = DerivedKeys::new(&password, &salt, params)?;
    let data_key = wrapped
        .open(&keys.wrap, NO_ASSOCIATED_DATA)
        .ok_or(CoreError::WrongPassword)?;

    Ok(UnlockedKeys {
        auth_key: keys.auth.to_vec(),
        data_key,
    })
}

struct DerivedKeys {
    auth: Zeroizing<Key>,
    wrap: Zeroizing<Key>,
}

impl DerivedKeys {
    fn new(password: &str, salt: &[u8], params: KdfParams) -> Result<Self, CoreError> {
        if salt.len() != SALT_LEN || !params.is_acceptable() {
            return Err(CoreError::InvalidInput);
        }
        let master = stretch(password.as_bytes(), salt, params)?;
        Ok(Self {
            auth: expand(master.as_slice(), AUTH_KEY_INFO),
            wrap: expand(master.as_slice(), WRAP_KEY_INFO),
        })
    }
}

fn stretch(password: &[u8], salt: &[u8], params: KdfParams) -> Result<Zeroizing<Key>, CoreError> {
    let params = Params::new(
        params.memory_kib,
        params.iterations,
        params.parallelism,
        None,
    )
    .map_err(|_| CoreError::InvalidInput)?;
    let mut key = Zeroizing::new([0; 32]);
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(password, salt, key.as_mut_slice())
        // Parameters were accepted above, so what is left is running out of memory.
        .map_err(|_| CoreError::InvalidInput)?;
    Ok(key)
}

fn expand(input_key: &[u8], info: &[u8]) -> Zeroizing<Key> {
    let mut key = Zeroizing::new([0; 32]);
    Hkdf::<Sha256>::new(None, input_key)
        .expand(info, key.as_mut_slice())
        .expect("32 bytes is a valid HKDF output length");
    key
}

#[cfg(test)]
mod tests {
    use super::*;

    const PASSWORD: &str = "correct horse battery";

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|byte| format!("{byte:02x}")).collect()
    }

    fn new_account() -> NewAccountKeys {
        create_account_keys(PASSWORD.into()).unwrap()
    }

    fn unlock(account: &NewAccountKeys, password: &str) -> Result<UnlockedKeys, CoreError> {
        unlock_account(
            password.into(),
            account.salt.clone(),
            account.params,
            account.wrapped_data_key.clone(),
        )
    }

    // The reference implementation's test suite (phc-winner-argon2, src/test.c).
    #[test]
    fn matches_the_published_argon2id_vector() {
        let params = KdfParams {
            memory_kib: 65_536,
            iterations: 2,
            parallelism: 1,
        };

        let key = stretch(b"password", b"somesalt", params).unwrap();

        assert_eq!(
            hex(key.as_slice()),
            "09316115d5cf24ed5a15a31a3ba326e5cf32edc24702987c02b6566f61913cf7"
        );
    }

    // RFC 5869, test case 3 (no salt, no info): the first 32 bytes of the output.
    #[test]
    fn matches_the_published_hkdf_sha256_vector() {
        let key = expand(&[0x0b; 22], b"");

        assert_eq!(
            hex(key.as_slice()),
            "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d"
        );
    }

    #[test]
    fn the_right_password_recovers_both_keys() {
        let account = new_account();

        let unlocked = unlock(&account, PASSWORD).unwrap();

        assert_eq!(unlocked.data_key, account.data_key);
        assert_eq!(unlocked.auth_key, account.auth_key);
        let derived = derive_auth_key(PASSWORD.into(), account.salt, account.params).unwrap();
        assert_eq!(derived, account.auth_key);
    }

    #[test]
    fn a_wrong_password_is_reported_as_such() {
        let account = new_account();

        let result = unlock(&account, "correct horse staple");

        assert_eq!(result.err(), Some(CoreError::WrongPassword));
    }

    #[test]
    fn accounts_never_share_keys_or_salt() {
        let first = new_account();
        let second = new_account();

        assert_ne!(first.salt, second.salt);
        assert_ne!(first.data_key, second.data_key);
        assert_ne!(first.auth_key, second.auth_key);
        assert_ne!(first.auth_key, first.data_key);
    }

    #[test]
    fn a_wrapped_key_in_an_unknown_format_is_not_a_wrong_password() {
        let mut account = new_account();
        account.wrapped_data_key[0] = 9;

        let result = unlock(&account, PASSWORD);

        assert_eq!(result.err(), Some(CoreError::Tampered));
    }

    #[test]
    fn refuses_parameters_a_hostile_server_could_send() {
        let strong = KdfParams::default();
        let hostile = [
            KdfParams {
                memory_kib: 8,
                ..strong
            },
            KdfParams {
                iterations: 1,
                ..strong
            },
            KdfParams {
                memory_kib: 1024 * 1024,
                ..strong
            },
            KdfParams {
                parallelism: 0,
                ..strong
            },
        ];

        for params in hostile {
            let result = derive_auth_key(PASSWORD.into(), vec![0; SALT_LEN], params);

            assert_eq!(result.err(), Some(CoreError::InvalidInput), "{params:?}");
        }
    }

    #[test]
    fn refuses_a_salt_of_the_wrong_length() {
        let result = derive_auth_key(PASSWORD.into(), vec![0; 8], KdfParams::default());

        assert_eq!(result.err(), Some(CoreError::InvalidInput));
    }
}
