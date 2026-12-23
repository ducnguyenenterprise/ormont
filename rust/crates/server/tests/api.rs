//! The HTTP API against a real SQLite file, without a socket.

use axum::{
    Router,
    body::{Body, to_bytes},
    http::{Method, Request, StatusCode, header},
};
use base64::{Engine, engine::general_purpose::STANDARD};
use ormont_server::{Store, router};
use serde_json::{Value, json};
use tempfile::TempDir;
use tower::ServiceExt;

const EMAIL: &str = "ada@example.com";
const COFFEE: &str = "6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10";
const TAXI: &str = "0b9b7f0e-8a52-4d0f-9f55-1d3c2b4a5e61";

struct Server {
    app: Router,
    directory: TempDir,
}

impl Server {
    fn new() -> Self {
        let directory = tempfile::tempdir().unwrap();
        let app = open(&directory);
        Self { app, directory }
    }

    fn restart(&mut self) {
        self.app = open(&self.directory);
    }

    async fn send(&self, request: Request<Body>) -> (StatusCode, Value) {
        let response = self.app.clone().oneshot(request).await.unwrap();
        let status = response.status();
        let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
        (status, serde_json::from_slice(&body).unwrap_or(Value::Null))
    }

    async fn call(
        &self,
        method: Method,
        path: &str,
        token: Option<&str>,
        body: Option<Value>,
    ) -> (StatusCode, Value) {
        let mut request = Request::builder().method(method).uri(path);
        if let Some(token) = token {
            request = request.header(header::AUTHORIZATION, format!("Bearer {token}"));
        }
        let body = match body {
            Some(value) => {
                request = request.header(header::CONTENT_TYPE, "application/json");
                Body::from(value.to_string())
            }
            None => Body::empty(),
        };
        self.send(request.body(body).unwrap()).await
    }

    async fn post(&self, path: &str, token: Option<&str>, body: Value) -> (StatusCode, Value) {
        self.call(Method::POST, path, token, Some(body)).await
    }

    async fn get(&self, path: &str, token: &str) -> (StatusCode, Value) {
        self.call(Method::GET, path, Some(token), None).await
    }

    /// Creates an account and returns its session token.
    async fn sign_up(&self, email: &str) -> String {
        let (status, body) = self.post("/v1/accounts", None, account(email)).await;
        assert_eq!(status, StatusCode::CREATED, "{body}");
        body["token"].as_str().unwrap().to_owned()
    }

    async fn push(&self, token: &str, records: Value) -> Value {
        let (status, body) = self
            .post("/v1/records", Some(token), json!({ "records": records }))
            .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        body
    }

    async fn pull(&self, token: &str, query: &str) -> Value {
        let (status, body) = self.get(&format!("/v1/records{query}"), token).await;
        assert_eq!(status, StatusCode::OK, "{body}");
        body
    }
}

fn open(directory: &TempDir) -> Router {
    router(Store::open(&directory.path().join("ormont.db")).unwrap())
}

fn bytes(fill: u8, length: usize) -> String {
    STANDARD.encode(vec![fill; length])
}

fn account(email: &str) -> Value {
    json!({
        "email": email,
        "salt": bytes(1, 16),
        "params": { "memoryKib": 65536, "iterations": 3, "parallelism": 1 },
        "wrappedDataKey": bytes(2, 73),
        "authKey": bytes(3, 32),
    })
}

fn change(id: &str, base_seq: i64, content: u8) -> Value {
    json!({ "id": id, "baseSeq": base_seq, "sealed": bytes(content, 60) })
}

fn error_code(body: &Value) -> &str {
    body["error"]["code"].as_str().unwrap_or_default()
}

#[tokio::test]
async fn reports_that_it_is_up() {
    let server = Server::new();

    let (status, _) = server.call(Method::GET, "/healthz", None, None).await;

    assert_eq!(status, StatusCode::OK);
}

#[tokio::test]
async fn signing_in_returns_the_wrapped_data_key() {
    let server = Server::new();
    server.sign_up(EMAIL).await;

    let request = json!({ "email": " ADA@example.com", "authKey": bytes(3, 32) });
    let (status, body) = server.post("/v1/sessions", None, request).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["wrappedDataKey"], bytes(2, 73));
    server.pull(body["token"].as_str().unwrap(), "").await;
}

#[tokio::test]
async fn an_email_can_only_be_registered_once() {
    let server = Server::new();
    server.sign_up(EMAIL).await;

    let (status, body) = server
        .post("/v1/accounts", None, account("Ada@Example.com"))
        .await;

    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(error_code(&body), "email_taken");
}

#[tokio::test]
async fn a_wrong_key_and_an_unknown_email_look_the_same() {
    let server = Server::new();
    server.sign_up(EMAIL).await;

    let wrong_key = json!({ "email": EMAIL, "authKey": bytes(9, 32) });
    let unknown = json!({ "email": "bob@example.com", "authKey": bytes(3, 32) });
    let first = server.post("/v1/sessions", None, wrong_key).await;
    let second = server.post("/v1/sessions", None, unknown).await;

    assert_eq!(first.0, StatusCode::UNAUTHORIZED);
    assert_eq!(error_code(&first.1), "invalid_credentials");
    assert_eq!(first, second);
}

#[tokio::test]
async fn a_challenge_does_not_reveal_who_has_an_account() {
    let mut server = Server::new();
    server.sign_up(EMAIL).await;
    let challenge = |email: &str| json!({ "email": email });

    let (_, known) = server
        .post("/v1/sessions/challenge", None, challenge(EMAIL))
        .await;
    let (status, unknown) = server
        .post("/v1/sessions/challenge", None, challenge("bob@example.com"))
        .await;
    let (_, another) = server
        .post("/v1/sessions/challenge", None, challenge("eve@example.com"))
        .await;
    server.restart();
    let (_, later) = server
        .post("/v1/sessions/challenge", None, challenge("bob@example.com"))
        .await;

    assert_eq!(known["salt"], bytes(1, 16));
    assert_eq!(status, StatusCode::OK);
    assert_eq!(unknown["params"], known["params"]);
    assert_eq!(
        STANDARD
            .decode(unknown["salt"].as_str().unwrap())
            .unwrap()
            .len(),
        16
    );
    assert_ne!(unknown["salt"], another["salt"]);
    assert_eq!(unknown, later);
}

#[tokio::test]
async fn records_need_a_valid_token() {
    let server = Server::new();
    server.sign_up(EMAIL).await;

    for token in [None, Some("not-a-token")] {
        let (status, body) = server.call(Method::GET, "/v1/records", token, None).await;

        assert_eq!(status, StatusCode::UNAUTHORIZED);
        assert_eq!(error_code(&body), "unauthorized");
    }
}

#[tokio::test]
async fn signing_out_ends_that_session_only() {
    let server = Server::new();
    let phone = server.sign_up(EMAIL).await;
    let request = json!({ "email": EMAIL, "authKey": bytes(3, 32) });
    let (_, body) = server.post("/v1/sessions", None, request).await;
    let tablet = body["token"].as_str().unwrap();

    let (status, _) = server
        .call(Method::DELETE, "/v1/sessions/current", Some(&phone), None)
        .await;

    assert_eq!(status, StatusCode::NO_CONTENT);
    assert_eq!(
        server.get("/v1/records", &phone).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(server.get("/v1/records", tablet).await.0, StatusCode::OK);
}

#[tokio::test]
async fn an_expired_token_is_refused() {
    let server = Server::new();
    let token = server.sign_up(EMAIL).await;

    let database = rusqlite::Connection::open(server.directory.path().join("ormont.db")).unwrap();
    let thirty_days: i64 = database
        .query_row("SELECT expires_at - unixepoch() FROM sessions", [], |row| {
            row.get(0)
        })
        .unwrap();
    database
        .execute("UPDATE sessions SET expires_at = unixepoch() - 1", [])
        .unwrap();

    let (status, body) = server.get("/v1/records", &token).await;

    assert!(
        (thirty_days - 30 * 24 * 60 * 60).abs() < 60,
        "{thirty_days}"
    );
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert_eq!(error_code(&body), "unauthorized");
}

#[tokio::test]
async fn pushed_records_come_back_in_pages() {
    let server = Server::new();
    let token = server.sign_up(EMAIL).await;

    let pushed = server
        .push(&token, json!([change(COFFEE, 0, 4), change(TAXI, 0, 5)]))
        .await;
    let first = server.pull(&token, "?limit=1").await;
    let second = server.pull(&token, "?since=1&limit=1").await;
    let nothing = server.pull(&token, "?since=2").await;

    assert_eq!(
        pushed["accepted"],
        json!([{ "id": COFFEE, "seq": 1 }, { "id": TAXI, "seq": 2 }])
    );
    assert_eq!(
        first["records"],
        json!([{ "id": COFFEE, "seq": 1, "sealed": bytes(4, 60) }])
    );
    assert_eq!(
        (&first["nextSince"], &first["hasMore"]),
        (&json!(1), &json!(true))
    );
    assert_eq!(second["records"][0]["id"], TAXI);
    assert_eq!(
        (&second["nextSince"], &second["hasMore"]),
        (&json!(2), &json!(false))
    );
    assert_eq!(
        nothing,
        json!({ "records": [], "nextSince": 2, "hasMore": false })
    );
}

#[tokio::test]
async fn a_change_on_a_stale_version_returns_the_current_one() {
    let server = Server::new();
    let token = server.sign_up(EMAIL).await;
    server.push(&token, json!([change(COFFEE, 0, 4)])).await;
    server.push(&token, json!([change(COFFEE, 1, 5)])).await;

    let stale = server.push(&token, json!([change(COFFEE, 1, 6)])).await;
    let unchanged = server.pull(&token, "").await;
    let retried = server.push(&token, json!([change(COFFEE, 2, 6)])).await;

    let current = json!({ "id": COFFEE, "seq": 2, "sealed": bytes(5, 60) });
    assert_eq!(stale, json!({ "accepted": [], "conflicts": [current] }));
    assert_eq!(unchanged["records"], json!([current]));
    assert_eq!(retried["accepted"], json!([{ "id": COFFEE, "seq": 3 }]));
}

#[tokio::test]
async fn a_batch_built_on_an_unknown_version_stores_nothing() {
    let server = Server::new();
    let token = server.sign_up(EMAIL).await;

    let request = json!({ "records": [change(COFFEE, 0, 4), change(TAXI, 7, 5)] });
    let (status, body) = server.post("/v1/records", Some(&token), request).await;

    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(error_code(&body), "invalid_input");
    assert_eq!(server.pull(&token, "").await["records"], json!([]));
}

#[tokio::test]
async fn accounts_cannot_see_or_overwrite_each_other() {
    let server = Server::new();
    let ada = server.sign_up(EMAIL).await;
    let bob = server.sign_up("bob@example.com").await;
    server.push(&ada, json!([change(COFFEE, 0, 4)])).await;

    let before = server.pull(&bob, "").await;
    let same_id = server.push(&bob, json!([change(COFFEE, 0, 9)])).await;
    let adas = server.pull(&ada, "").await;

    assert_eq!(before["records"], json!([]));
    assert_eq!(same_id["accepted"], json!([{ "id": COFFEE, "seq": 1 }]));
    assert_eq!(adas["records"][0]["sealed"], bytes(4, 60));
}

#[tokio::test]
async fn bad_input_is_explained_not_stored() {
    let server = Server::new();
    let token = server.sign_up(EMAIL).await;
    let with = |field: &str, value: Value| {
        let mut body = account("bob@example.com");
        body[field] = value;
        body
    };
    let too_long = json!({ "id": COFFEE, "baseSeq": 0, "sealed": bytes(4, 64 * 1024 + 1) });
    let too_many: Vec<Value> = (0..101).map(|_| change(COFFEE, 0, 4)).collect();
    let cases = [
        ("/v1/accounts", with("email", json!("bob"))),
        ("/v1/accounts", with("salt", json!(bytes(1, 8)))),
        ("/v1/accounts", with("authKey", json!(bytes(3, 16)))),
        ("/v1/accounts", with("wrappedDataKey", json!(""))),
        ("/v1/accounts", with("salt", json!("not base64!"))),
        ("/v1/accounts", json!({ "email": "bob@example.com" })),
        ("/v1/sessions/challenge", json!({ "email": "" })),
        (
            "/v1/records",
            json!({ "records": [change("expense-1", 0, 4)] }),
        ),
        ("/v1/records", json!({ "records": too_many })),
        ("/v1/records", json!({ "records": [too_long] })),
    ];

    for (path, body) in cases {
        let (status, response) = server.post(path, Some(&token), body.clone()).await;

        assert_eq!(status, StatusCode::BAD_REQUEST, "{path} {body}");
        assert_eq!(error_code(&response), "invalid_input");
    }
    let (status, response) = server.get("/v1/records?since=soon", &token).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(error_code(&response), "invalid_input");
    assert_eq!(server.pull(&token, "").await["records"], json!([]));
}

#[tokio::test]
async fn an_oversized_body_is_refused() {
    let server = Server::new();

    let request = json!({ "email": "a".repeat(2 * 1024 * 1024) });
    let (status, body) = server.post("/v1/sessions/challenge", None, request).await;

    assert_eq!(status, StatusCode::PAYLOAD_TOO_LARGE);
    assert_eq!(error_code(&body), "payload_too_large");
}

#[tokio::test]
async fn unknown_endpoints_answer_in_the_same_shape() {
    let server = Server::new();

    let missing = server.call(Method::GET, "/v1/nothing", None, None).await;
    let method = server.call(Method::PUT, "/v1/records", None, None).await;

    assert_eq!(missing.0, StatusCode::NOT_FOUND);
    assert_eq!(error_code(&missing.1), "not_found");
    assert_eq!(method.0, StatusCode::METHOD_NOT_ALLOWED);
    assert_eq!(error_code(&method.1), "method_not_allowed");
}
