# 0004: Encrypted sync, last writer wins

## Context

Expenses are private. A server is wanted only to move them between one person's devices.

## Choice

Each expense, custom category and the account's currency is one record, encrypted whole on the device. The
server orders records by a per-account sequence number and refuses a change made on an old version. The
client, which alone can read both, keeps the later `updatedAt`.

## Cost

- The server cannot search, total or validate anything.
- Concurrent edits to one record are not merged field by field: the earlier one is lost. With one person on
  their own devices this is rare.
- The result depends on device clocks.
- Losing the password loses the synced data.
