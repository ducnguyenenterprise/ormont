//! End to end: two devices built on `ormont-core` sync through the running server binary, and
//! nothing they wrote can be found in its database or its logs.

use std::{
    collections::HashMap,
    fs,
    io::{BufRead, BufReader},
    path::Path,
    process::{Child, Command, Stdio},
    thread::{self, JoinHandle},
};

use base64::{Engine, engine::general_purpose::STANDARD};
use ormont_core::{
    KdfParams, create_account_keys, derive_auth_key, open_record, seal_record, unlock_account,
};
use serde_json::{Value, json};
use ureq::Agent;

const EMAIL: &str = "ada@example.com";
const PASSWORD: &str = "correct horse battery";
const COFFEE: &str = "6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10";
const CATEGORY: &str = "0b9b7f0e-8a52-4d0f-9f55-1d3c2b4a5e61";

struct Server {
    process: Child,
    url: String,
    log: Option<JoinHandle<String>>,
}

impl Server {
    fn start(database: &Path) -> Self {
        let mut process = Command::new(env!("CARGO_BIN_EXE_ormont-server"))
            .env("ORMONT_ADDR", "127.0.0.1:0")
            .env("ORMONT_DB", database)
            .env("RUST_LOG", "info")
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let mut output = BufReader::new(process.stdout.take().unwrap());
        // The port is chosen by the system, so the server's own log says where it is.
        let mut log = String::new();
        let address = loop {
            let mut line = String::new();
            assert_ne!(output.read_line(&mut line).unwrap(), 0, "stopped: {log}");
            log.push_str(&line);
            if let Some((_, address)) = line.split_once("listening addr=") {
                break address.trim().to_owned();
            }
        };
        let log = thread::spawn(move || {
            for line in output.lines() {
                log.push_str(&line.unwrap());
                log.push('\n');
            }
            log
        });
        Self {
            process,
            url: format!("http://{address}"),
            log: Some(log),
        }
    }

    /// Stops the server the way a service manager would and returns everything it logged.
    fn stop(mut self) -> String {
        let pid = self.process.id().to_string();
        let kill = Command::new("kill").args(["-TERM", &pid]).status().unwrap();
        assert!(kill.success());
        assert!(self.process.wait().unwrap().success(), "unclean stop");
        self.log.take().unwrap().join().unwrap()
    }
}

impl Drop for Server {
    /// A failed assertion must not leave a server running.
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

/// What the app keeps per device.
struct Device {
    agent: Agent,
    url: String,
    token: String,
    auth_key: Vec<u8>,
    data_key: Vec<u8>,
    /// Record id to the sequence number last seen and the opened content.
    records: HashMap<String, (i64, Value)>,
    since: i64,
}

impl Device {
    fn sign_up(url: &str) -> Self {
        let keys = create_account_keys(PASSWORD.into()).unwrap();
        let agent = agent();
        let body = json!({
            "email": EMAIL,
            "salt": STANDARD.encode(&keys.salt),
            "params": {
                "memoryKib": keys.params.memory_kib,
                "iterations": keys.params.iterations,
                "parallelism": keys.params.parallelism,
            },
            "wrappedDataKey": STANDARD.encode(&keys.wrapped_data_key),
            "authKey": STANDARD.encode(&keys.auth_key),
        });
        let session = post(&agent, &format!("{url}/v1/accounts"), None, &body);
        Self::new(url, agent, &session, keys.auth_key, keys.data_key)
    }

    /// A second device knows only the email and the password.
    fn sign_in(url: &str) -> Self {
        let agent = agent();
        let challenge = post(
            &agent,
            &format!("{url}/v1/sessions/challenge"),
            None,
            &json!({ "email": EMAIL }),
        );
        let number = |name: &str| challenge["params"][name].as_u64().unwrap() as u32;
        let params = KdfParams {
            memory_kib: number("memoryKib"),
            iterations: number("iterations"),
            parallelism: number("parallelism"),
        };
        let salt = decode(&challenge["salt"]);
        let auth_key = derive_auth_key(PASSWORD.into(), salt.clone(), params).unwrap();
        let session = post(
            &agent,
            &format!("{url}/v1/sessions"),
            None,
            &json!({ "email": EMAIL, "authKey": STANDARD.encode(&auth_key) }),
        );
        let wrapped = decode(&session["wrappedDataKey"]);
        let keys = unlock_account(PASSWORD.into(), salt, params, wrapped).unwrap();
        Self::new(url, agent, &session, keys.auth_key, keys.data_key)
    }

    fn new(url: &str, agent: Agent, session: &Value, auth_key: Vec<u8>, data_key: Vec<u8>) -> Self {
        Self {
            agent,
            url: url.to_owned(),
            token: session["token"].as_str().unwrap().to_owned(),
            auth_key,
            data_key,
            records: HashMap::new(),
            since: 0,
        }
    }

    fn pull(&mut self) {
        let url = format!("{}/v1/records?since={}", self.url, self.since);
        let mut response = self
            .agent
            .get(url)
            .header("authorization", format!("Bearer {}", self.token))
            .call()
            .unwrap();
        let page: Value = response.body_mut().read_json().unwrap();
        for record in page["records"].as_array().unwrap() {
            let id = record["id"].as_str().unwrap();
            let entry = (record["seq"].as_i64().unwrap(), self.open(id, record));
            self.records.insert(id.to_owned(), entry);
        }
        self.since = page["nextSince"].as_i64().unwrap();
    }

    /// Sends a new version of a record; returns the server's answer.
    fn push(&mut self, id: &str, content: Value) -> Value {
        let base_seq = self.records.get(id).map_or(0, |(seq, _)| *seq);
        let sealed = seal_record(
            self.data_key.clone(),
            id.into(),
            content.to_string().into_bytes(),
        )
        .unwrap();
        let body = json!({ "records": [
            { "id": id, "baseSeq": base_seq, "sealed": STANDARD.encode(sealed) }
        ]});
        let url = format!("{}/v1/records", self.url);
        let answer = post(&self.agent, &url, Some(&self.token), &body);
        if let Some(accepted) = answer["accepted"].get(0) {
            let seq = accepted["seq"].as_i64().unwrap();
            self.records.insert(id.to_owned(), (seq, content));
        }
        answer
    }

    fn open(&self, id: &str, record: &Value) -> Value {
        let sealed = decode(&record["sealed"]);
        let plaintext = open_record(self.data_key.clone(), id.into(), sealed).unwrap();
        serde_json::from_slice(&plaintext).unwrap()
    }

    fn content(&self, id: &str) -> &Value {
        &self.records[id].1
    }
}

fn agent() -> Agent {
    Agent::new_with_defaults()
}

fn post(agent: &Agent, url: &str, token: Option<&str>, body: &Value) -> Value {
    let mut request = agent.post(url);
    if let Some(token) = token {
        request = request.header("authorization", format!("Bearer {token}"));
    }
    let mut response = request.send_json(body).unwrap();
    response.body_mut().read_json().unwrap()
}

fn decode(value: &Value) -> Vec<u8> {
    STANDARD.decode(value.as_str().unwrap()).unwrap()
}

fn expense(title: &str, updated_at: i64, deleted: bool) -> Value {
    json!({
        "kind": "expense",
        "updatedAt": updated_at,
        "deleted": deleted,
        "value": { "title": title, "amount": 4_500_000, "notes": "cardamom for Grandmother" },
    })
}

fn contains(haystack: &[u8], needle: &[u8]) -> bool {
    haystack
        .windows(needle.len())
        .any(|window| window == needle)
}

#[test]
fn two_devices_sync_and_the_server_learns_nothing() {
    let directory = tempfile::tempdir().unwrap();
    let server = Server::start(&directory.path().join("ormont.db"));

    let mut phone = Device::sign_up(&server.url);
    let category = json!({
        "kind": "category", "updatedAt": 1, "deleted": false,
        "value": { "name": "Saffron Fund", "symbol": "leaf", "colour": "olive" },
    });
    phone.push(CATEGORY, category.clone());
    phone.push(COFFEE, expense("Zanzibar spice market", 2, false));

    let mut tablet = Device::sign_in(&server.url);
    tablet.pull();
    assert_eq!(tablet.content(CATEGORY), &category);
    assert_eq!(tablet.content(COFFEE), phone.content(COFFEE));

    // Both edit the same expense; the phone's edit is the later one but arrives second.
    tablet.push(COFFEE, expense("Zanzibar market, tablet", 3, false));
    let phones_edit = expense("Zanzibar market, phone", 4, false);
    let answer = phone.push(COFFEE, phones_edit.clone());
    let conflict = &answer["conflicts"][0];
    let theirs = phone.open(COFFEE, conflict);
    assert_eq!(theirs, expense("Zanzibar market, tablet", 3, false));
    phone
        .records
        .insert(COFFEE.into(), (conflict["seq"].as_i64().unwrap(), theirs));
    let retry = phone.push(COFFEE, phones_edit.clone());
    assert_eq!(retry["conflicts"], json!([]));

    tablet.pull();
    assert_eq!(tablet.content(COFFEE), &phones_edit);

    // A deletion is just another version of the record.
    let deletion = expense("Zanzibar market, phone", 5, true);
    phone.pull();
    phone.push(COFFEE, deletion.clone());
    tablet.pull();
    assert_eq!(tablet.content(COFFEE), &deletion);

    let log = server.stop();

    let stored: Vec<u8> = fs::read_dir(directory.path())
        .unwrap()
        .flat_map(|file| fs::read(file.unwrap().path()).unwrap())
        .collect();
    // The email is stored as typed, which shows that this search does find what is there.
    assert!(contains(&stored, EMAIL.as_bytes()));
    let secrets: [&[u8]; 9] = [
        PASSWORD.as_bytes(),
        &phone.data_key,
        &phone.auth_key,
        phone.token.as_bytes(),
        tablet.token.as_bytes(),
        b"Zanzibar",
        b"cardamom",
        b"Saffron Fund",
        b"updatedAt",
    ];
    for secret in secrets {
        assert!(
            !contains(&stored, secret),
            "found in the database: {secret:?}"
        );
    }

    assert!(log.contains("uri=/v1/records"), "{log}");
    for secret in [EMAIL, PASSWORD, &phone.token, &tablet.token] {
        assert!(!log.contains(secret), "found in the log: {secret}");
    }
}
