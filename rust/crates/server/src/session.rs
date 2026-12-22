//! Bearer tokens. The client holds the token; the database holds only its digest.

use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::{
    extract::FromRequestParts,
    http::{header::AUTHORIZATION, request::Parts},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use sha2::{Digest, Sha256};

use crate::{Store, error::ApiError};

const LIFETIME: Duration = Duration::from_secs(30 * 24 * 60 * 60);

pub(crate) type Sha256Digest = [u8; 32];

pub(crate) fn digest(bytes: &[u8]) -> Sha256Digest {
    Sha256::digest(bytes).into()
}

/// Opens a session for an account and returns the token to hand to the client.
pub(crate) async fn start(store: &Store, account_id: i64) -> Result<String, ApiError> {
    let mut random = [0; 32];
    getrandom::fill(&mut random).map_err(|error| ApiError::Internal(Box::new(error)))?;
    let token = URL_SAFE_NO_PAD.encode(random);
    let now = unix_time();
    store
        .create_session(
            account_id,
            digest(token.as_bytes()),
            now,
            now + LIFETIME.as_secs() as i64,
        )
        .await?;
    Ok(token)
}

/// An authenticated request. Taking it as an argument is what protects a handler.
pub(crate) struct Session {
    pub account_id: i64,
    pub token_digest: Sha256Digest,
}

impl FromRequestParts<Store> for Session {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, store: &Store) -> Result<Self, Self::Rejection> {
        let token = parts
            .headers
            .get(AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.strip_prefix("Bearer "))
            .ok_or(ApiError::Unauthorized)?;
        let token_digest = digest(token.as_bytes());
        let account_id = store
            .account_for_session(token_digest, unix_time())
            .await?
            .ok_or(ApiError::Unauthorized)?;
        Ok(Self {
            account_id,
            token_digest,
        })
    }
}

fn unix_time() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("the clock is after 1970")
        .as_secs() as i64
}

#[cfg(test)]
mod tests {
    use super::*;

    // FIPS 180-2, appendix B.1.
    #[test]
    fn matches_the_published_sha256_vector() {
        let hex: String = digest(b"abc")
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect();

        assert_eq!(
            hex,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }
}
