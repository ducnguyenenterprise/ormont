//! The SQLite database: the schema and every query.

use std::{
    path::Path,
    sync::{Arc, Mutex, PoisonError},
};

use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};

use crate::{
    accounts::Params,
    error::ApiError,
    records::{Accepted, Change, PushOutcome, Record},
    session::Sha256Digest,
};

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS accounts (
    id               INTEGER PRIMARY KEY,
    email            TEXT    NOT NULL UNIQUE,
    salt             BLOB    NOT NULL,
    memory_kib       INTEGER NOT NULL,
    iterations       INTEGER NOT NULL,
    parallelism      INTEGER NOT NULL,
    wrapped_data_key BLOB    NOT NULL,
    auth_key_digest  BLOB    NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS sessions (
    token_digest BLOB    PRIMARY KEY,
    account_id   INTEGER NOT NULL REFERENCES accounts (id),
    expires_at   INTEGER NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS records (
    account_id INTEGER NOT NULL REFERENCES accounts (id),
    id         BLOB    NOT NULL,
    seq        INTEGER NOT NULL,
    sealed     BLOB    NOT NULL,
    PRIMARY KEY (account_id, id),
    UNIQUE (account_id, seq)
) STRICT;

CREATE TABLE IF NOT EXISTS server_keys (
    name  TEXT PRIMARY KEY,
    value BLOB NOT NULL
) STRICT;
";

pub(crate) struct NewAccount {
    pub email: String,
    pub salt: Vec<u8>,
    pub params: Params,
    pub wrapped_data_key: Vec<u8>,
    pub auth_key_digest: Sha256Digest,
}

pub(crate) struct Credentials {
    pub account_id: i64,
    pub auth_key_digest: Sha256Digest,
    pub wrapped_data_key: Vec<u8>,
}

/// A handle to the database, cheap to clone into every request.
#[derive(Clone)]
pub struct Store {
    connection: Arc<Mutex<Connection>>,
    decoy_key: [u8; 32],
}

impl Store {
    /// Opens the database file, creating it and its tables if needed.
    pub fn open(path: &Path) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let connection = Connection::open(path)?;
        connection.pragma_update(None, "journal_mode", "WAL")?;
        connection.pragma_update(None, "foreign_keys", true)?;
        connection.execute_batch(SCHEMA)?;

        // Kept in the database so that decoy challenges survive a restart.
        let mut fresh = [0; 32];
        getrandom::fill(&mut fresh)?;
        connection.execute(
            "INSERT OR IGNORE INTO server_keys (name, value) VALUES ('decoy', ?1)",
            [fresh],
        )?;
        let decoy_key = connection.query_row(
            "SELECT value FROM server_keys WHERE name = 'decoy'",
            [],
            |row| row.get(0),
        )?;

        Ok(Self {
            connection: Arc::new(Mutex::new(connection)),
            decoy_key,
        })
    }

    pub(crate) fn decoy_key(&self) -> &[u8] {
        &self.decoy_key
    }

    /// Runs queries off the async threads; SQLite blocks on disk.
    async fn run<T: Send + 'static>(
        &self,
        work: impl FnOnce(&mut Connection) -> Result<T, ApiError> + Send + 'static,
    ) -> Result<T, ApiError> {
        let connection = Arc::clone(&self.connection);
        tokio::task::spawn_blocking(move || {
            // A panic cannot leave the database half-written: open transactions roll back.
            let mut connection = connection.lock().unwrap_or_else(PoisonError::into_inner);
            work(&mut connection)
        })
        .await
        .map_err(|error| ApiError::Internal(Box::new(error)))?
    }

    /// Returns the new account's id, or `None` if the email is taken.
    pub(crate) async fn create_account(
        &self,
        account: NewAccount,
    ) -> Result<Option<i64>, ApiError> {
        self.run(move |db| {
            let id = db
                .query_row(
                    "INSERT INTO accounts (email, salt, memory_kib, iterations, parallelism,
                                           wrapped_data_key, auth_key_digest)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                     ON CONFLICT (email) DO NOTHING
                     RETURNING id",
                    params![
                        account.email,
                        account.salt,
                        account.params.memory_kib,
                        account.params.iterations,
                        account.params.parallelism,
                        account.wrapped_data_key,
                        account.auth_key_digest,
                    ],
                    |row| row.get(0),
                )
                .optional()?;
            Ok(id)
        })
        .await
    }

    pub(crate) async fn key_derivation(
        &self,
        email: String,
    ) -> Result<Option<(Vec<u8>, Params)>, ApiError> {
        self.run(move |db| {
            let found = db
                .query_row(
                    "SELECT salt, memory_kib, iterations, parallelism
                     FROM accounts WHERE email = ?1",
                    [email],
                    |row| {
                        let params = Params {
                            memory_kib: row.get(1)?,
                            iterations: row.get(2)?,
                            parallelism: row.get(3)?,
                        };
                        Ok((row.get(0)?, params))
                    },
                )
                .optional()?;
            Ok(found)
        })
        .await
    }

    pub(crate) async fn credentials(&self, email: String) -> Result<Option<Credentials>, ApiError> {
        self.run(move |db| {
            let found = db
                .query_row(
                    "SELECT id, auth_key_digest, wrapped_data_key FROM accounts WHERE email = ?1",
                    [email],
                    |row| {
                        Ok(Credentials {
                            account_id: row.get(0)?,
                            auth_key_digest: row.get(1)?,
                            wrapped_data_key: row.get(2)?,
                        })
                    },
                )
                .optional()?;
            Ok(found)
        })
        .await
    }

    pub(crate) async fn create_session(
        &self,
        account_id: i64,
        token_digest: Sha256Digest,
        now: i64,
        expires_at: i64,
    ) -> Result<(), ApiError> {
        self.run(move |db| {
            db.execute("DELETE FROM sessions WHERE expires_at <= ?1", [now])?;
            db.execute(
                "INSERT INTO sessions (token_digest, account_id, expires_at) VALUES (?1, ?2, ?3)",
                params![token_digest, account_id, expires_at],
            )?;
            Ok(())
        })
        .await
    }

    pub(crate) async fn account_for_session(
        &self,
        token_digest: Sha256Digest,
        now: i64,
    ) -> Result<Option<i64>, ApiError> {
        self.run(move |db| {
            let account_id = db
                .query_row(
                    "SELECT account_id FROM sessions WHERE token_digest = ?1 AND expires_at > ?2",
                    params![token_digest, now],
                    |row| row.get(0),
                )
                .optional()?;
            Ok(account_id)
        })
        .await
    }

    pub(crate) async fn delete_session(&self, token_digest: Sha256Digest) -> Result<(), ApiError> {
        self.run(move |db| {
            db.execute(
                "DELETE FROM sessions WHERE token_digest = ?1",
                [token_digest],
            )?;
            Ok(())
        })
        .await
    }

    pub(crate) async fn records_since(
        &self,
        account_id: i64,
        since: i64,
        limit: usize,
    ) -> Result<Vec<Record>, ApiError> {
        self.run(move |db| {
            let mut query = db.prepare_cached(
                "SELECT id, seq, sealed FROM records
                 WHERE account_id = ?1 AND seq > ?2 ORDER BY seq LIMIT ?3",
            )?;
            let records = query
                .query_map(params![account_id, since, limit as i64], |row| {
                    Ok(Record {
                        id: uuid::Uuid::from_bytes(row.get(0)?),
                        seq: row.get(1)?,
                        sealed: row.get(2)?,
                    })
                })?
                .collect::<Result<_, _>>()?;
            Ok(records)
        })
        .await
    }

    /// Stores each change made on top of the current version and reports the others, all in one
    /// transaction.
    pub(crate) async fn apply(
        &self,
        account_id: i64,
        changes: Vec<Change>,
    ) -> Result<PushOutcome, ApiError> {
        self.run(move |db| {
            let transaction = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
            let mut last_seq: i64 = transaction.query_row(
                "SELECT COALESCE(MAX(seq), 0) FROM records WHERE account_id = ?1",
                [account_id],
                |row| row.get(0),
            )?;
            let mut outcome = PushOutcome::default();
            for change in changes {
                let id = change.id.into_bytes();
                let current: Option<(i64, Vec<u8>)> = transaction
                    .query_row(
                        "SELECT seq, sealed FROM records WHERE account_id = ?1 AND id = ?2",
                        params![account_id, id],
                        |row| Ok((row.get(0)?, row.get(1)?)),
                    )
                    .optional()?;
                match current {
                    Some((seq, sealed)) if seq != change.base_seq => {
                        outcome.conflicts.push(Record {
                            id: change.id,
                            seq,
                            sealed,
                        });
                    }
                    None if change.base_seq != 0 => {
                        return Err(ApiError::InvalidInput(
                            "baseSeq names a version of a record this account does not have",
                        ));
                    }
                    _ => {
                        last_seq += 1;
                        transaction.execute(
                            "INSERT INTO records (account_id, id, seq, sealed)
                             VALUES (?1, ?2, ?3, ?4)
                             ON CONFLICT (account_id, id)
                             DO UPDATE SET seq = excluded.seq, sealed = excluded.sealed",
                            params![account_id, id, last_seq, change.sealed],
                        )?;
                        outcome.accepted.push(Accepted {
                            id: change.id,
                            seq: last_seq,
                        });
                    }
                }
            }
            transaction.commit()?;
            Ok(outcome)
        })
        .await
    }
}
