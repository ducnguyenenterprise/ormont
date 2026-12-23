<p align="center"><img src="docs/images/ormont.png" width="480" alt="Ormont"></p>

# Ormont

A private expense tracker for iPhone and iPad. Know where it goes. Keep it to yourself.

Ormont works without a server. Optional sync keeps several devices in step through a small server that
stores only encrypted records.

[Website](https://ducnguyenenterprise.github.io/ormont/) ·
[Try it in the browser](https://appetize.io/app/b_3kejjykhsueemrils3aaoobcsq?device=iphone17pro&osVersion=27.2&scale=auto)
(three minutes a visit; choose **Explore with sample data**) ·
Films: [25 seconds](https://ducnguyenenterprise.github.io/ormont/media/promo.mp4),
[every screen in 80 seconds](https://ducnguyenenterprise.github.io/ormont/media/tour.mp4)

| Expenses | Edit an expense | Dark |
|---|---|---|
| <img src="docs/images/iphone-list.png" width="240" alt="Expense list on iPhone"> | <img src="docs/images/iphone-form.png" width="240" alt="Expense form on iPhone"> | <img src="docs/images/iphone-dark.png" width="240" alt="Expense list on iPhone in dark mode"> |

<img src="docs/images/ipad.png" width="736" alt="Filters, list and detail on iPad">

## Run the app

Needs an Apple silicon Mac and Xcode 27.3. The app runs on iOS 18 or later. Building it does not need Rust:
the core is committed as an XCFramework.

1. Open `ios/Ormont.xcodeproj` and wait for the packages to resolve.
2. Choose an iPhone or iPad simulator and press Run.
3. The first build stops and asks about package macros. Open the message, choose **Trust & Enable** for
   each, and run again.

**Explore with sample data** on the first screen opens a throwaway account with about three months of
invented expenses.

## Run the server

Needs Rust 1.100 or later.

```sh
cd rust
cargo run --release -p ormont-server      # http://127.0.0.1:8080, data in ./ormont.db
```

Options and endpoints are in [docs/api.md](docs/api.md). The server speaks plain HTTP and does not limit
sign-in attempts: put a TLS proxy with rate limiting in front before it is reachable by anyone else.

## Sync a second device

With the server running, two simulators on the same Mac are enough.

1. On the first, create an account. In **Settings**, enter `http://127.0.0.1:8080` as the server and turn on
   **Encrypted sync**.
2. On the second, choose **Sign in**, turn on **Sync from a server**, and enter the same address, email and
   password.

## Tests

The lanes need Rust, the iPhone 17 and iPad Pro 11-inch (M5) simulators, and Ruby 3.3 or later with Bundler.
The Ruby in macOS is too old; `brew install ruby` works.

```sh
bundle install
bundle exec fastlane lint              # rustfmt, clippy, swift format
bundle exec fastlane test              # Rust tests; app unit and integration tests against a real server
bundle exec fastlane ui_test           # UI tests on iPhone and iPad, portrait and landscape
bundle exec fastlane build_simulator   # simulator app and server binary, zipped in build/
```

`test` and `ui_test` take `device:"<simulator name>"`. After a change to the Rust core, rebuild the
XCFramework and Swift bindings with `scripts/build-core.sh`, which needs
`rustup target add aarch64-apple-ios aarch64-apple-ios-sim`. CI runs `bundle exec fastlane core`, which
rebuilds them and fails if the committed library or bindings are out of date.

`ios/capture-screens.sh` photographs the screens and states of the app; its header explains how to run it.

## Architecture

- `ios/Ormont` is SwiftUI with [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).
- `App/` and `Features/` hold reducers and views: accounts, expenses, categories, settings.
- `Models/` holds the rules as plain values: money, days, validation, filtering, the merge rule.
- `Clients/` holds everything with a side effect: database, keychain, crypto, location, accounts, sync.
- The database ([GRDB](https://github.com/groue/GRDB.swift), SQLite) is the source of truth; screens observe it.
- Money is a whole number of minor units in one currency per account.
- `rust/crates/core` derives keys and seals records; the app calls it through UniFFI (`ios/OrmontCore`).
- `rust/crates/server` stores accounts and sealed records in SQLite.
- Sync pulls, then pushes; on a conflict the later change wins.

More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/decisions](docs/decisions).

## Requirements

| Requirement | In the app | Tests |
|---|---|---|
| Email and password registration and sign-in | Create account, Sign in | `AuthFeatureTests`, `AccountTests`, `SessionTests`, `account.rs` |
| Add an expense: title, date, amount, category, location, notes | New expense | `ExpenseFormFeatureTests`, `testSignUpAddEditDeleteAndUndo` |
| Validation and edge cases | Messages beside each field | `ExpenseDraftTests`, `MoneyTests`, `testSavingNamesEveryMissingField` |
| Predefined categories, chosen per expense | New expense, Category | `testSearchFilterAndSort`, `testCustomCategoryFromCreationToDeletion` |
| Custom categories | Settings, Categories | `CategoriesFeatureTests`, `testCustomCategoryFromCreationToDeletion` |
| List of expenses | Expenses, with the month's total | `ExpensesFeatureTests`, `ExpenseQueryTests` |
| Sorting and filtering | Sort menu, Filter, search | `ExpenseQueryTests`, `testSearchFilterAndSort` |
| Edit and delete | Detail, swipe actions, Undo | `ExpensesFeatureTests`, `testSignUpAddEditDeleteAndUndo` |
| Screen sizes and orientations | Stack on iPhone, columns on iPad, Dynamic Type | `LandscapeExpenseFlowTests`; UI suite on iPhone and iPad |
| Graceful errors and feedback | Empty, no-result, failed and offline states | `reportsALoadFailureAndRetries`, `saysWhenADeleteCannotBeSaved`, `saysWhenTheServerIsOutOfReach` |

## Left out on purpose

Budgets, charts, receipts, more than one currency per account, sharing, push notifications, Android,
account deletion, and changing the password or currency.

- **No password reset.** The password is the only way to the key that opens synced records.
- **No sign-in rate limiting** in the server. It is needed, with TLS, before a public deployment.
- **Simulators only.** The app has not been tried on a physical device.
- **Apple silicon only.** The simulator slice of the core is arm64.

## License

[MIT](LICENSE)
