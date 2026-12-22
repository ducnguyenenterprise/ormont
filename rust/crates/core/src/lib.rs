//! The cryptography behind Ormont: a password becomes keys, and records are sealed with them.
//!
//! The app reaches this crate through UniFFI (Swift module `OrmontCore`). Nothing here knows what
//! an expense is; callers hand over bytes and a record id.

mod account;
mod error;
mod record;
mod sealed_box;

pub use account::{
    KdfParams, NewAccountKeys, SALT_LEN, UnlockedKeys, create_account_keys, derive_auth_key,
    unlock_account,
};
pub use error::CoreError;
pub use record::{open_record, seal_record};

uniffi::setup_scaffolding!();

fn random<const N: usize>() -> [u8; N] {
    let mut bytes = [0; N];
    getrandom::fill(&mut bytes).expect("the operating system provides randomness");
    bytes
}
