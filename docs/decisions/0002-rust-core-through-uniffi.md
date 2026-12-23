# 0002: A Rust core, reached through UniFFI

## Context

Key derivation and record encryption must behave identically in every client, and the server's tests need
to act as real clients. CryptoKit has neither Argon2id nor XChaCha20-Poly1305.

## Choice

A small crate, `ormont-core`, built on the RustCrypto libraries. UniFFI generates the Swift bindings. The
XCFramework and the generated Swift are committed, so building the app needs Xcode only.

## Cost

- Two toolchains. Changing the core means running `scripts/build-core.sh` and committing its output.
- Binary files in the repository that a reviewer cannot read. CI builds them from source before testing and
  fails if the committed Swift bindings differ.
- Only arm64 slices: no Intel simulator.
- Keys cross the language boundary as byte arrays; Swift does not erase its copies.

The core knows nothing about expenses: it takes bytes and a record id.
