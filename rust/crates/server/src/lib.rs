//! The HTTP API. The server keeps accounts and sealed records; it never holds a key that opens them.

mod accounts;
mod error;
mod records;
mod session;
mod store;
mod wire;

use axum::{
    Router,
    extract::DefaultBodyLimit,
    routing::{delete, get, post},
};
use tower_http::trace::{DefaultMakeSpan, DefaultOnResponse, TraceLayer};
use tracing::Level;

use crate::error::ApiError;
pub use crate::store::Store;

/// Comfortably above a full batch of records.
const MAX_BODY_BYTES: usize = 1024 * 1024;

pub fn router(store: Store) -> Router {
    Router::new()
        .route("/healthz", get(async || "ok"))
        .route("/v1/accounts", post(accounts::sign_up))
        .route("/v1/sessions/challenge", post(accounts::challenge))
        .route("/v1/sessions", post(accounts::sign_in))
        .route("/v1/sessions/current", delete(accounts::sign_out))
        .route("/v1/records", get(records::pull).post(records::push))
        .fallback(async || ApiError::NotFound)
        .method_not_allowed_fallback(async || ApiError::MethodNotAllowed)
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        // Method, path, status and latency only: headers and bodies carry tokens and keys.
        .layer(
            TraceLayer::new_for_http()
                .make_span_with(DefaultMakeSpan::new().level(Level::INFO))
                .on_response(DefaultOnResponse::new().level(Level::INFO)),
        )
        .with_state(store)
}
