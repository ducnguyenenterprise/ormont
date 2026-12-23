#!/usr/bin/env bash
# Builds the Rust core for devices and the Apple-silicon simulator and packages it, with its
# generated Swift bindings, into the local Swift package ios/OrmontCore.
#
# Needs Xcode and rustup with the targets aarch64-apple-ios and aarch64-apple-ios-sim.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
package="$root/ios/OrmontCore"
framework="$package/OrmontCoreFFI.xcframework"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/rust/target}"
export IPHONEOS_DEPLOYMENT_TARGET=18.0
# Panic messages name source files; the committed library must not carry the paths of the Mac that built it.
export RUSTFLAGS="--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}/registry/src=/cargo --remap-path-prefix=$root=/ormont"

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

cd "$root/rust"

slices=()
for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  # Asking for a static library alone lets link-time optimisation apply to it.
  cargo rustc --locked --release --package ormont-core --lib --crate-type staticlib --target "$target"
  mkdir "$staging/$target"
  library="$staging/$target/libormont_core.a"
  xcrun strip -S -o "$library" "$CARGO_TARGET_DIR/$target/release/libormont_core.a"
  slices+=(-library "$library" -headers "$staging/include")
done

# The generator reads the interface out of the compiled device library.
cargo run --locked --package ormont-core --features bindgen --bin uniffi-bindgen-swift -- \
  --swift-sources --headers --modulemap \
  --module-name OrmontCoreFFI --modulemap-filename module.modulemap \
  "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libormont_core.a" "$staging/generated"

# A folder of its own keeps this module map from colliding with another binary package's.
mkdir -p "$staging/include/OrmontCoreFFI" "$package/Sources/OrmontCore"
mv "$staging"/generated/*.h "$staging/generated/module.modulemap" "$staging/include/OrmontCoreFFI/"
mv "$staging/generated/OrmontCore.swift" "$package/Sources/OrmontCore/"

rm -rf "$framework"
xcodebuild -create-xcframework "${slices[@]}" -output "$framework"

# Shows whether the committed library was built from the committed sources.
(cd "$root" && git ls-files rust/Cargo.toml rust/Cargo.lock rust/crates/core | xargs cat | shasum -a 256 | cut -d " " -f 1) \
  > "$package/core-sources.sha256"

du -h "$framework"/*/libormont_core.a
