# Sync API

The server stores accounts and sealed records. It never receives a password or a key that opens a record.

## Running it

```sh
cd rust
cargo run --release -p ormont-server                      # 127.0.0.1:8080, ./ormont.db
ORMONT_ADDR=127.0.0.1:9000 ORMONT_DB=/tmp/o.db cargo run --release -p ormont-server
```

`--addr` and `--db` do the same as the two variables; `RUST_LOG` sets the log level. The server speaks plain
HTTP and has no rate limit on sign-in: put a TLS proxy with rate limiting in front before exposing it.

## Conventions

- JSON in and out. Byte fields are standard base64 with padding.
- Protected endpoints take `Authorization: Bearer <token>`. Tokens last 30 days.
- A sealed record is `version (1 byte) || nonce (24) || XChaCha20-Poly1305 ciphertext and tag`, with the record
  id as associated data. The server does not look inside.
- Request bodies are limited to 1 MiB, and one sealed record to 64 KiB.

Every error has the same shape:

```json
{ "error": { "code": "email_taken", "message": "an account with this email already exists" } }
```

| Status | Code | When |
|---|---|---|
| 400 | `invalid_input` | the body or query is not what the endpoint expects |
| 401 | `invalid_credentials` | wrong email or auth key |
| 401 | `unauthorized` | missing, unknown, expired or signed-out token |
| 404 | `not_found` | no such endpoint |
| 405 | `method_not_allowed` | the endpoint exists, the method does not |
| 409 | `email_taken` | the email already has an account |
| 413 | `payload_too_large` | body over 1 MiB |
| 500 | `internal` | logged on the server, no detail returned |

## GET /healthz

```http
GET /healthz

200 ok
```

## POST /v1/accounts

Creates an account and signs it in. `salt` is 16 bytes, `authKey` 32 bytes, `wrappedDataKey` at most 128 bytes.
The email is trimmed and lower-cased.

```http
POST /v1/accounts
{"email":"ada@example.com","salt":"Q0m/zP+1N3uyMG7ShPmEGw==","params":{"memoryKib":65536,"iterations":3,"parallelism":1},"wrappedDataKey":"AbkypBXMjS4KMbvT098fOl/gAP6dBz+Rdp7HPIEXl7Cp2LGZMlHl4u3w1ZlEYJ3N4MvnxvPeli+jP+AaJEZmx+sm7zW+g+MQNA==","authKey":"ecO8coRn6kslsOZsKrDJBEEs5WEdB4bXlXKfr2T3pzI="}

201
{"token":"LiuLYeo3skoye_ldbqA8Dmprqgff9ClaiqvBWw6wM3w"}
```

The same request again:

```http
409
{"error":{"code":"email_taken","message":"an account with this email already exists"}}
```

## POST /v1/sessions/challenge

What a second device needs to derive its auth key. An unknown email gets a made-up salt that stays the same
from one call to the next, so the answer does not reveal who has an account.

```http
POST /v1/sessions/challenge
{"email":"ada@example.com"}

200
{"salt":"Q0m/zP+1N3uyMG7ShPmEGw==","params":{"memoryKib":65536,"iterations":3,"parallelism":1}}
```

## POST /v1/sessions

```http
POST /v1/sessions
{"email":"ada@example.com","authKey":"ecO8coRn6kslsOZsKrDJBEEs5WEdB4bXlXKfr2T3pzI="}

200
{"token":"5k1VciTlOiSANkrKj0RfzMITZP4tgDI8sWcFlv05dAM","wrappedDataKey":"AbkypBXMjS4KMbvT098fOl/gAP6dBz+Rdp7HPIEXl7Cp2LGZMlHl4u3w1ZlEYJ3N4MvnxvPeli+jP+AaJEZmx+sm7zW+g+MQNA=="}
```

With a wrong key:

```http
401
{"error":{"code":"invalid_credentials","message":"wrong email or password"}}
```

## DELETE /v1/sessions/current

Signs out the token that is sent.

```http
DELETE /v1/sessions/current
Authorization: Bearer 5k1VciTlOiSANkrKj0RfzMITZP4tgDI8sWcFlv05dAM

204
```

## POST /v1/records

Up to 100 changes, applied in one transaction. `baseSeq` is the `seq` of the version the change was made on,
0 for a new record. A change on the current version is accepted and gets the next `seq` of the account.

```http
POST /v1/records
Authorization: Bearer <token>
{"records":[{"id":"6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10","baseSeq":0,"sealed":"Ad5BF2hJg78GViK1Mp5NNxs8Ekhth91o1ltqioI1EYnaOX7GSm//4PbMmfCWtuU0Hegns+2ynLrP"}]}

200
{"accepted":[{"id":"6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10","seq":1}],"conflicts":[]}
```

A change on an older version is not stored; the answer carries the current one for the client to merge:

```http
POST /v1/records
Authorization: Bearer <token>
{"records":[{"id":"6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10","baseSeq":0,"sealed":"Ae10uhNxFbHpzw6uatgFkmKOjbjVgF3a3n2VPEf44yAMccsjEpWHXbf/L9+HNL+i5fpp5QhNJTOv"}]}

200
{"accepted":[],"conflicts":[{"id":"6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10","seq":1,"sealed":"Ad5BF2hJg78GViK1Mp5NNxs8Ekhth91o1ltqioI1EYnaOX7GSm//4PbMmfCWtuU0Hegns+2ynLrP"}]}
```

A `baseSeq` above 0 for a record the account does not have is `400 invalid_input`, and nothing in that request
is stored.

## GET /v1/records?since=&lt;seq&gt;&limit=&lt;n&gt;

Records changed after `since` (default 0), oldest change first, at most `limit` (default and maximum 100).
Ask again with `since = nextSince` while `hasMore` is true. Ids come back in lower case.

```http
GET /v1/records?since=0&limit=100
Authorization: Bearer <token>

200
{"records":[{"id":"6f1c1d3a-5b1e-4c57-9d0b-2a6f4f1f9a10","seq":1,"sealed":"Ad5BF2hJg78GViK1Mp5NNxs8Ekhth91o1ltqioI1EYnaOX7GSm//4PbMmfCWtuU0Hegns+2ynLrP"}],"nextSince":1,"hasMore":false}
```
