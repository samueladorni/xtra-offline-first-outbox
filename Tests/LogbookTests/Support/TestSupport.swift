//
//  TestSupport.swift
//  LogbookTests
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation
import Testing
import LogbookDomain

extension Tag {
    /// Pure rules: merge and backoff.
    @Tag static var policy: Self
    /// Pins a crash that shipped once.
    @Tag static var regression: Self
}

enum Fixtures {
    static func date(_ minute: Int) -> Date {
        Date(timeIntervalSince1970: 1_790_000_000 + TimeInterval(minute * 60))
    }

    static func exercise(_ name: String, at minute: Int = 0, deleted: Bool = false) -> Exercise {
        Exercise(name: name, modifiedAt: date(minute), isDeleted: deleted)
    }
}

/// A remote whose answers are decided by the test.
actor ScriptedRemote: SyncRemote {
    private(set) var pushed: [Exercise] = []
    private var failures: [String: [SyncError]] = [:]
    private var beforePush: (@Sendable (Exercise) async -> Void)?
    private var serverChanges = RemoteChanges(exercises: [], cursor: SyncCursor(position: 0))

    /// The next pushes of the exercise called `name` fail with `errors`, in order.
    func failPushes(of name: String, with errors: SyncError...) {
        failures[name, default: []] += errors
    }

    func onPush(_ hook: @escaping @Sendable (Exercise) async -> Void) {
        beforePush = hook
    }

    func respond(with changes: RemoteChanges) {
        serverChanges = changes
    }

    func push(_ exercise: Exercise) async throws(SyncError) {
        await beforePush?(exercise)
        if var queue = failures[exercise.name], !queue.isEmpty {
            let error = queue.removeFirst()
            failures[exercise.name] = queue
            throw error
        }
        pushed.append(exercise)
    }

    func changes(since cursor: SyncCursor?) async throws(SyncError) -> RemoteChanges {
        serverChanges
    }
}

/// Sleeps return at once, so scheduled syncs run as soon as the test awaits them.
struct ImmediateClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    var now: Instant { Instant() }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        await Task.yield()
    }
}
