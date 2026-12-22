/// Every way a call into the core can fail.
#[derive(Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
pub enum CoreError {
    /// The password does not open the account's data key.
    #[error("wrong password")]
    WrongPassword,
    /// An argument has the wrong length or shape, or the derivation parameters are unacceptable.
    #[error("invalid input")]
    InvalidInput,
    /// A sealed box was altered, moved to another record, or written in an unknown format.
    #[error("sealed data was tampered with or is unreadable")]
    Tampered,
}
