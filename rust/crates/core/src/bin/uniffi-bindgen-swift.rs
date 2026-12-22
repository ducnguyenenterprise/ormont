//! Generates the Swift bindings; run by `scripts/build-core.sh`.

fn main() {
    uniffi::uniffi_bindgen_swift();
}
