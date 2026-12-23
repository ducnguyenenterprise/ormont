# 0001: The Composable Architecture for the app

## Context

The app has forms with validation, a list with search, filter and sort, delayed actions (undo, debounced
sync) and two layouts over the same state. These need to be testable without a simulator screen.

## Choice

SwiftUI with The Composable Architecture (TCA). Each feature is a reducer: state, actions and effects. The
database, keychain, sync, crypto, location and clock are dependencies that tests replace.

## Cost

- The largest dependency of the project, with macros that have to be trusted on first build and that add to
  build time.
- More ceremony than plain observable objects for the simplest screens.
- Upgrades can require code changes, so versions are pinned in `Package.resolved`.

In return, every feature is tested with `TestStore`, which fails on any state change or effect a test did not
expect.
