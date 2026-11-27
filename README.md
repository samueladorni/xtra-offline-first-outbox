# Offline First Outbox

The sync model behind an app that has to work in a gym basement: local writes first, an ordered outbox, backoff, poison messages and a merge policy, all testable without a network.

## The story

[Massell](https://astrall.app) is a workout tracker. People use it where the signal is worst, so every change is written locally and synced later. Getting the happy path working took a day. The edge cases took weeks, and most of them turned into one rule each:

- two edits to the same exercise before a sync should cost one request, not two;
- if the first change in the queue fails, nothing behind it may overtake it;
- a change the server keeps refusing must not block the queue forever;
- an edit made while the previous version is on its way to the server must not be lost;
- a pull must never overwrite a local edit that hasn't been sent yet.

And one crash: the retry delay was computed as `2^attempts` with a `Double` converted to `Int`. A device that stayed offline long enough reached an attempt count where the value no longer fits, and the conversion trapped. The fix is to clamp the exponent before computing anything. There is a test that runs the old formula in a separate process and expects it to crash.

This repository is that sync engine, extracted into a small app so I remember why each line is there.

## How it works

- **Outbox.** `LocalStore.save(_:)` writes the exercise and queues it in one step. There is at most one pending operation per exercise: a new edit replaces the queued one and keeps its place in line.
- **Push.** `SyncEngine.flush()` sends operations oldest first. On a transient error it stops and returns `.retry(after:)` with exponential backoff (4 s, 8 s, 16 s, capped at 5 minutes). On a rejection (`422` and friends) it retries a few times, then drops the operation so it stops blocking everything behind it.
- **Edits during a push.** An operation is removed only if its payload still matches what was sent; a newer edit saved in the meantime stays queued.
- **Reentrancy.** `SyncEngine` is an actor, and actors are reentrant: a second `flush()` could start while the first is suspended on the network and send the same operation twice. A flag makes the second call return `.alreadyRunning`.
- **Pull and merge.** `pull()` is incremental from a cursor. `MergePolicy` is last write wins on `modifiedAt`, except that a pending local change always wins and remote deletions always propagate. The decision and the write happen inside the store in one step, so a local edit can't slip in between them.
- **Typed throws.** The remote speaks `throws(SyncError)`, so the engine handles `.offline`, `.rejected` and `.server` exhaustively without casting.

## The demo app

A list of exercises with a simulated server you can switch between online, offline and rejecting. Go offline, add and rename a few exercises, and watch them wait with their attempt count. Come back online and the queue drains in order. "Edit from another device" renames an exercise on the server to show the merge rules.

## Structure

```
Sources/
  LogbookDomain/        Exercise, PendingOperation, MergePolicy, BackoffPolicy, SyncEngine, protocols
  LogbookData/          InMemoryLocalStore, SimulatedServer, seed data
  LogbookPresentation/  LogbookViewModel (@Observable, MainActor by default)
App/
  Logbook/              SwiftUI views and the composition root
Tests/
  LogbookTests/
```

In the real app the store is backed by SwiftData and the remote by Supabase RPCs; both sit behind the same two protocols.

## Tests

- an exit test (`#expect(processExitsWith: .failure)`) runs the original backoff formula with 64 attempts and expects the process to crash;
- the backoff table is a parameterized test over `zip(attempts, seconds)`, including `Int.min` and `Int.max`;
- merge rules are a table of named scenarios, each one shown by name in the test report;
- a scripted remote with a hook before each push lets a test save a new edit while the previous one is "on the network", and another test hold a flush open to call a second one;
- view model tests use a custom `Clock` whose sleeps return immediately, so debounce and retry timers run without waiting.

## Running

Requires Xcode 26 or later.

- App: open `App/Logbook.xcodeproj` and run the `Logbook` scheme on an iOS 26 simulator.
- Tests: `swift test` from the repository root, or open `Package.swift` in Xcode and press Cmd+U. The exit test runs on macOS only.

## License

MIT
