# Architecture

```mermaid
flowchart LR
  subgraph app[App on iPhone or iPad]
    views[SwiftUI views] <--> features[TCA features]
    features --> database[DatabaseClient]
    features --> accounts[AccountClient]
    features --> sync[SyncClient]
    features --> location[LocationClient]
    database --> sqlite[(SQLite, GRDB)]
    sqlite -. observation .-> features
    accounts --> database
    accounts --> keychain[KeychainClient]
    accounts --> crypto[CryptoClient]
    accounts --> sync
    sync --> database
    sync --> keychain
    sync --> crypto
    crypto --> core[OrmontCore, Rust]
  end
  sync <-- "JSON over HTTP(S), sealed records" --> server[ormont-server]
  server --> store[(SQLite)]
```

Features hold state and decisions; they reach the outside world only through clients, which tests replace.
The sample account is the same app over an in-memory database: `DatabaseClient.use(.sample)` switches the
store behind the client.

Rules that need no side effect (money, days, validation, filtering, merging) are plain types in `Models/`.

## An expense, from form to server

1. `ExpenseFormFeature` holds an `ExpenseDraft`, the text as typed. Save turns it into an `Expense` or into
   one message per field.
2. `DatabaseClient` writes the row, marked unsent and stamped with the device's time in milliseconds.
3. A GRDB observation publishes the new library; the list, month summary and filters follow from it.
4. When sync is on, the count of unsent rows starts a two-second delay, restarted by further changes.
5. `SyncEngine` pulls, then pushes. Each record is JSON (`kind`, `updatedAt`, `deleted`, `value`) sealed by
   the core before it leaves the device.

A day is stored as a Gregorian `yyyy-MM-dd` without a time zone, and an amount as `Int64` minor units.

## Keys

| Key | From | Used for | Kept |
|---|---|---|---|
| master | Argon2id(password, salt; 64 MiB, 3 passes, 1 lane) | deriving the next two | never |
| `auth_key` | HKDF-SHA256, `ormont/v1/auth` | signing in to a server | Keychain while signed in; server keeps its SHA-256 |
| `wrap_key` | HKDF-SHA256, `ormont/v1/wrap` | sealing the data key | never |
| `data_key` | 32 random bytes | sealing records | Keychain while signed in; elsewhere only sealed by `wrap_key` |

- Sealed data is XChaCha20-Poly1305: a version byte, a random 24-byte nonce, ciphertext and tag. A record's
  id is its associated data, so the server cannot pass one record off as another.
- No password or password verifier is stored. Signing in on the device means the data key opens.
- While signed in, the Keychain holds the data key, the auth key and the session token, readable only when
  the device is unlocked and not restored to another one. The auth key lets sync sign in again after a token
  expires (30 days).
- A second device asks the server for the salt and parameters, derives `auth_key`, receives the sealed data
  key and opens it. The core refuses parameters weaker than the defaults, or absurdly large ones.

## Sync and conflicts

- Each record on the server has a `seq` that rises per account. A device pulls everything after the last
  `seq` it saw.
- A push names the `seq` the change was made on. If the server's record has moved on, it returns its version
  instead of storing the change.
- The device keeps the later `updatedAt` (on a tie, the server's) and pushes again if its own won. After three
  rounds of conflicts, what is left waits for the next sync.
- Deleting keeps the row as a tombstone, so the deletion travels like any other change.
- A new session, whether the first or after a refused token, starts by treating every record as unsent and
  pulling from the beginning. A server that lost its data is filled again this way, and one that did not
  settles on the records it already has.
- Sync runs when the app starts or returns to the foreground, after changes, on pull to refresh and on
  **Sync now**. With the server out of reach, changes stay on the device and the app says so.
- A server that already has another account under the same email is never merged into; the person is offered
  sign-out and sign-in.

The HTTP API is described in [api.md](api.md).

## Limits

- **A public server needs TLS and sign-in rate limiting** in front of it. It provides neither. The app allows
  plain HTTP for local networking only.
- **The server sees** email addresses, record ids, record counts, sizes and times. It does not see what a
  record is, its date or amount, or whether it was deleted. Records are padded to steps of 256 bytes, so a
  size only tells a long note from a short one.
- **The server could hand out an older version of a record.** A sealed record proves its id and its key, not
  that it is the latest; detecting a rollback needs state shared between devices.
- **A server restored from an older backup goes unnoticed while the session is still valid.** Signing in again
  repairs it.
- **Sign-up tells whether an email is registered** (409). The sign-in challenge does not: it answers unknown
  emails with stable, made-up parameters.
- **A weak password can be guessed offline** by whoever holds the server's database, at one Argon2id run per
  guess: it contains the salt and the sealed data key.
- **The database on the device is not encrypted by the app.** It relies on iOS file protection. Signing out
  removes the keys from the Keychain and leaves the data on the device. It is part of the device's backups, on
  purpose: without a server they are the only way to a new phone.
- **Last writer wins** compares device clocks and replaces whole records: of two edits to one expense, one is
  lost.
- **Category names** are unique on a device; two devices working apart can create the same name twice.
- **An unreadable record stops sync** with an error instead of being skipped.
- **Not tried on a physical device.** The simulator slice of the core is arm64 only.
- **No password reset**, by construction.
