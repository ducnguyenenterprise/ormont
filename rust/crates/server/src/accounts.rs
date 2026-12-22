//! Sign up, sign in and sign out. The password never reaches the server: the client proves it
//! with a key derived from it.

use axum::{Json, extract::State, http::StatusCode};
use hmac::{Hmac, KeyInit, Mac};
use ormont_core::{KdfParams, SALT_LEN};
use serde::{Deserialize, Serialize};
use sha2::Sha256;

use crate::{
    Store,
    error::ApiError,
    session::{self, Session},
    store::NewAccount,
    wire::{ApiJson, base64_bytes},
};

const AUTH_KEY_LEN: usize = 32;
const MAX_WRAPPED_KEY_LEN: usize = 128;
/// The longest address SMTP can deliver to (RFC 5321).
const MAX_EMAIL_LEN: usize = 254;

/// `ormont_core::KdfParams` as it appears in JSON.
#[derive(Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Params {
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
}

impl From<KdfParams> for Params {
    fn from(params: KdfParams) -> Self {
        Self {
            memory_kib: params.memory_kib,
            iterations: params.iterations,
            parallelism: params.parallelism,
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SignUp {
    email: String,
    #[serde(with = "base64_bytes")]
    salt: Vec<u8>,
    params: Params,
    #[serde(with = "base64_bytes")]
    wrapped_data_key: Vec<u8>,
    #[serde(with = "base64_bytes")]
    auth_key: Vec<u8>,
}

#[derive(Serialize)]
pub(crate) struct NewSession {
    token: String,
}

pub(crate) async fn sign_up(
    State(store): State<Store>,
    ApiJson(request): ApiJson<SignUp>,
) -> Result<(StatusCode, Json<NewSession>), ApiError> {
    let email = normalize_email(&request.email)?;
    if request.salt.len() != SALT_LEN
        || request.auth_key.len() != AUTH_KEY_LEN
        || !(1..=MAX_WRAPPED_KEY_LEN).contains(&request.wrapped_data_key.len())
    {
        return Err(ApiError::InvalidInput("a key field has the wrong length"));
    }
    let account_id = store
        .create_account(NewAccount {
            email,
            salt: request.salt,
            params: request.params,
            wrapped_data_key: request.wrapped_data_key,
            auth_key_digest: session::digest(&request.auth_key),
        })
        .await?
        .ok_or(ApiError::EmailTaken)?;
    let token = session::start(&store, account_id).await?;
    Ok((StatusCode::CREATED, Json(NewSession { token })))
}

#[derive(Deserialize)]
pub(crate) struct ChallengeRequest {
    email: String,
}

#[derive(Serialize)]
pub(crate) struct Challenge {
    #[serde(with = "base64_bytes")]
    salt: Vec<u8>,
    params: Params,
}

/// What a second device needs before it can derive its auth key.
pub(crate) async fn challenge(
    State(store): State<Store>,
    ApiJson(request): ApiJson<ChallengeRequest>,
) -> Result<Json<Challenge>, ApiError> {
    let email = normalize_email(&request.email)?;
    let challenge = match store.key_derivation(email.clone()).await? {
        Some((salt, params)) => Challenge { salt, params },
        // An unknown email gets an answer that looks real and never changes, so this endpoint
        // does not reveal who has an account.
        None => Challenge {
            salt: decoy_salt(store.decoy_key(), &email),
            params: KdfParams::default().into(),
        },
    };
    Ok(Json(challenge))
}

fn decoy_salt(key: &[u8], email: &str) -> Vec<u8> {
    let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("HMAC takes a key of any length");
    mac.update(email.as_bytes());
    mac.finalize().into_bytes()[..SALT_LEN].to_vec()
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SignIn {
    email: String,
    #[serde(with = "base64_bytes")]
    auth_key: Vec<u8>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SignedIn {
    token: String,
    #[serde(with = "base64_bytes")]
    wrapped_data_key: Vec<u8>,
}

pub(crate) async fn sign_in(
    State(store): State<Store>,
    ApiJson(request): ApiJson<SignIn>,
) -> Result<Json<SignedIn>, ApiError> {
    let email = normalize_email(&request.email)?;
    let credentials = store
        .credentials(email)
        .await?
        // Digests are compared, so timing says nothing useful about the key itself.
        .filter(|found| found.auth_key_digest == session::digest(&request.auth_key))
        .ok_or(ApiError::InvalidCredentials)?;
    let token = session::start(&store, credentials.account_id).await?;
    Ok(Json(SignedIn {
        token,
        wrapped_data_key: credentials.wrapped_data_key,
    }))
}

pub(crate) async fn sign_out(
    State(store): State<Store>,
    session: Session,
) -> Result<StatusCode, ApiError> {
    store.delete_session(session.token_digest).await?;
    Ok(StatusCode::NO_CONTENT)
}

/// One account per address, however it was typed.
fn normalize_email(email: &str) -> Result<String, ApiError> {
    let email = email.trim().to_lowercase();
    let well_formed = email.len() <= MAX_EMAIL_LEN
        && !email.contains(char::is_whitespace)
        && email
            .split_once('@')
            .is_some_and(|(local, domain)| !local.is_empty() && !domain.is_empty());
    if well_formed {
        Ok(email)
    } else {
        Err(ApiError::InvalidInput("that is not an email address"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_email_is_trimmed_and_lower_cased() {
        let email = normalize_email("  Ada@Example.COM ").unwrap();

        assert_eq!(email, "ada@example.com");
    }

    #[test]
    fn text_that_is_no_address_is_refused() {
        let too_long = format!("{}@example.com", "a".repeat(MAX_EMAIL_LEN));
        for text in [
            "",
            "ada",
            "@example.com",
            "ada@",
            "a da@example.com",
            &too_long,
        ] {
            assert!(normalize_email(text).is_err(), "{text:?}");
        }
    }

    // RFC 4231, test case 2, cut to the salt length.
    #[test]
    fn the_decoy_salt_is_hmac_sha256_of_the_email() {
        let salt = decoy_salt(b"Jefe", "what do ya want for nothing?");

        let hex: String = salt.iter().map(|byte| format!("{byte:02x}")).collect();
        assert_eq!(hex, "5bdcc146bf60754e6a042426089575c7");
    }
}
