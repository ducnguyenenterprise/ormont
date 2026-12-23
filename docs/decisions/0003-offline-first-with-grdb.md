# 0003: Offline first, with GRDB

## Context

Adding an expense must work at any moment, with or without a server, and sync has to know which rows the
server has not seen.

## Choice

SQLite on the device is the source of truth, through GRDB. Screens observe it. Each row carries `updatedAt`,
`isDeleted`, `seq` and `isDirty`; sync reads and clears those, and nothing else in the app waits for the
network.

## Cost

- A schema and row types to maintain, with migrations from here on.
- Deleted rows stay in the database.
- The whole library is loaded and filtered in memory, which suits personal expense volumes, not very large
  ones.

SwiftData was not chosen: explicit SQL types keep the sync columns, the transactions and the tests on a real
file in plain view.
