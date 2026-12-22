//! Every failure leaves the server as `{ "error": { "code", "message" } }`.

use axum::{
    Json,
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde::Serialize;

#[derive(Debug)]
pub(crate) enum ApiError {
    InvalidInput(&'static str),
    InvalidCredentials,
    Unauthorized,
    NotFound,
    MethodNotAllowed,
    EmailTaken,
    PayloadTooLarge,
    /// Logged, never shown to the client.
    Internal(Box<dyn std::error::Error + Send + Sync>),
}

#[derive(Serialize)]
struct Body {
    error: Detail,
}

#[derive(Serialize)]
struct Detail {
    code: &'static str,
    message: &'static str,
}

impl ApiError {
    fn parts(&self) -> (StatusCode, &'static str, &'static str) {
        use StatusCode as Status;
        match self {
            Self::InvalidInput(message) => (Status::BAD_REQUEST, "invalid_input", message),
            Self::InvalidCredentials => (
                Status::UNAUTHORIZED,
                "invalid_credentials",
                "wrong email or password",
            ),
            Self::Unauthorized => (Status::UNAUTHORIZED, "unauthorized", "sign in again"),
            Self::NotFound => (Status::NOT_FOUND, "not_found", "no such endpoint"),
            Self::MethodNotAllowed => (
                Status::METHOD_NOT_ALLOWED,
                "method_not_allowed",
                "this endpoint does not take that method",
            ),
            Self::EmailTaken => (
                Status::CONFLICT,
                "email_taken",
                "an account with this email already exists",
            ),
            Self::PayloadTooLarge => (
                Status::PAYLOAD_TOO_LARGE,
                "payload_too_large",
                "the request body is too large",
            ),
            Self::Internal(_) => (
                Status::INTERNAL_SERVER_ERROR,
                "internal",
                "something went wrong on the server",
            ),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        if let Self::Internal(source) = &self {
            tracing::error!(error = %source, "request failed");
        }
        let (status, code, message) = self.parts();
        let error = Detail { code, message };
        (status, Json(Body { error })).into_response()
    }
}

impl From<rusqlite::Error> for ApiError {
    fn from(error: rusqlite::Error) -> Self {
        Self::Internal(Box::new(error))
    }
}
