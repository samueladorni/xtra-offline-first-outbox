//
//  SyncEngine.swift
//  LogbookDomain
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation

/// Pushes the outbox in order and pulls what changed on the server.
///
/// - Push: operations are sent oldest first. A failure stops the flush so later changes never
///   overtake earlier ones, and the caller is told when to try again.
/// - Poison operations: a change the server keeps rejecting is dropped after `maxRejections`
///   attempts, otherwise it would block everything queued behind it forever.
/// - Pull: incremental from the last cursor, merged through `LocalStore.merge`.
public actor SyncEngine {
    public enum FlushOutcome: Equatable, Sendable {
        case alreadyRunning
        case synced(pushed: Int, dropped: Int)
        case retry(after: Duration, pushed: Int, dropped: Int)
    }

    private let store: any LocalStore
    private let remote: any SyncRemote
    private let backoff: BackoffPolicy
    private let maxRejections: Int
    private var isFlushing = false

    public init(
        store: any LocalStore,
        remote: any SyncRemote,
        backoff: BackoffPolicy = BackoffPolicy(),
        maxRejections: Int = 3
    ) {
        self.store = store
        self.remote = remote
        self.backoff = backoff
        self.maxRejections = maxRejections
    }

    public func flush() async -> FlushOutcome {
        // The actor is reentrant: without this flag a second flush could start while the first
        // is suspended on the network and send the same operation twice.
        guard !isFlushing else { return .alreadyRunning }
        isFlushing = true
        defer { isFlushing = false }

        var pushed = 0
        var dropped = 0
        for operation in await store.pendingOperations() {
            do throws(SyncError) {
                try await remote.push(operation.exercise)
                await store.remove(operation)
                pushed += 1
            } catch {
                await store.recordFailure(of: operation, message: error.localizedDescription)
                let attempts = operation.attempts + 1
                if error.isRejection, attempts >= maxRejections {
                    await store.remove(operation)
                    dropped += 1
                    continue
                }
                return .retry(after: backoff.delay(afterAttempts: attempts), pushed: pushed, dropped: dropped)
            }
        }
        return .synced(pushed: pushed, dropped: dropped)
    }

    /// Returns how many exercises changed locally.
    @discardableResult
    public func pull() async throws(SyncError) -> Int {
        let cursor = await store.cursor()
        let changes = try await remote.changes(since: cursor)
        var applied = 0
        for exercise in changes.exercises {
            if await store.merge(exercise) {
                applied += 1
            }
        }
        await store.setCursor(changes.cursor)
        return applied
    }
}
