//! Sync: pull what changed since a sequence number, push changes made on top of one.

use axum::{
    Json,
    extract::{Query, State, rejection::QueryRejection},
};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::{
    Store,
    error::ApiError,
    session::Session,
    wire::{ApiJson, base64_bytes},
};

/// The most records one push takes and one page of a pull returns.
const BATCH_LIMIT: usize = 100;

/// Many times the longest expense the app can make; keeps a full page of a pull within bounds.
const MAX_SEALED_LEN: usize = 64 * 1024;

#[derive(Serialize)]
pub(crate) struct Record {
    pub id: Uuid,
    pub seq: i64,
    #[serde(with = "base64_bytes")]
    pub sealed: Vec<u8>,
}

#[derive(Deserialize)]
pub(crate) struct PullQuery {
    #[serde(default)]
    since: i64,
    limit: Option<usize>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Page {
    records: Vec<Record>,
    next_since: i64,
    has_more: bool,
}

pub(crate) async fn pull(
    State(store): State<Store>,
    session: Session,
    query: Result<Query<PullQuery>, QueryRejection>,
) -> Result<Json<Page>, ApiError> {
    let Query(query) =
        query.map_err(|_| ApiError::InvalidInput("since and limit must be numbers"))?;
    let limit = query.limit.unwrap_or(BATCH_LIMIT).clamp(1, BATCH_LIMIT);
    // One row past the page says whether there is another.
    let mut records = store
        .records_since(session.account_id, query.since, limit + 1)
        .await?;
    let has_more = records.len() > limit;
    records.truncate(limit);
    let next_since = records.last().map_or(query.since, |record| record.seq);
    Ok(Json(Page {
        records,
        next_since,
        has_more,
    }))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Change {
    pub id: Uuid,
    /// The sequence number this change was made on top of; 0 for a new record.
    pub base_seq: i64,
    #[serde(with = "base64_bytes")]
    pub sealed: Vec<u8>,
}

#[derive(Deserialize)]
pub(crate) struct Push {
    records: Vec<Change>,
}

#[derive(Serialize)]
pub(crate) struct Accepted {
    pub id: Uuid,
    pub seq: i64,
}

#[derive(Default, Serialize)]
pub(crate) struct PushOutcome {
    pub accepted: Vec<Accepted>,
    /// Records that changed since `baseSeq`, as the server has them now.
    pub conflicts: Vec<Record>,
}

pub(crate) async fn push(
    State(store): State<Store>,
    session: Session,
    ApiJson(request): ApiJson<Push>,
) -> Result<Json<PushOutcome>, ApiError> {
    if request.records.len() > BATCH_LIMIT {
        return Err(ApiError::InvalidInput("at most 100 records per request"));
    }
    if request
        .records
        .iter()
        .any(|record| record.sealed.len() > MAX_SEALED_LEN)
    {
        return Err(ApiError::InvalidInput("a record is longer than 64 KiB"));
    }
    let outcome = store.apply(session.account_id, request.records).await?;
    Ok(Json(outcome))
}
