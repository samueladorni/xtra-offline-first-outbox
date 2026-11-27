//
//  SyncEngineTests.swift
//  LogbookTests
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Testing
import LogbookData
import LogbookDomain

struct SyncEngineTests {
    private let store = InMemoryLocalStore()
    private let remote = ScriptedRemote()
    private let engine: SyncEngine
    private let squat = Fixtures.exercise("Squat", at: 1)
    private let bench = Fixtures.exercise("Bench", at: 2)

    init() {
        engine = SyncEngine(store: store, remote: remote)
    }

    @Test
    func pushesOneCollapsedOperationPerExerciseInQueueOrder() async {
        await store.save(squat)
        await store.save(bench)
        await store.save(squat.renamed("Back squat", at: Fixtures.date(3)))

        let outcome = await engine.flush()

        let pushed = await remote.pushed.map(\.name)
        let pending = await store.pendingOperations()
        #expect(outcome == .synced(pushed: 2, dropped: 0))
        #expect(pushed == ["Back squat", "Bench"])
        #expect(pending.isEmpty)
    }

    @Test
    func aTransientFailureStopsTheFlushAndKeepsTheOrder() async {
        await store.save(squat)
        await store.save(bench)
        await remote.failPushes(of: "Squat", with: .offline)

        let outcome = await engine.flush()

        let pending = await store.pendingOperations()
        let pushed = await remote.pushed
        #expect(outcome == .retry(after: .seconds(4), pushed: 0, dropped: 0))
        #expect(pending.map(\.exercise.name) == ["Squat", "Bench"])
        #expect(pending.first?.attempts == 1)
        #expect(pushed.isEmpty)
    }

    @Test
    func aChangeTheServerKeepsRejectingIsDroppedSoItStopsBlockingTheQueue() async {
        let rejection = SyncError.rejected(status: 422, reason: "invalid")
        await store.save(squat)
        await store.save(bench)
        await remote.failPushes(of: "Squat", with: rejection, rejection, rejection)

        let first = await engine.flush()
        let second = await engine.flush()
        let third = await engine.flush()

        let pushed = await remote.pushed.map(\.name)
        #expect(first == .retry(after: .seconds(4), pushed: 0, dropped: 0))
        #expect(second == .retry(after: .seconds(8), pushed: 0, dropped: 0))
        #expect(third == .synced(pushed: 1, dropped: 1))
        #expect(pushed == ["Bench"])
    }

    @Test
    func anEditSavedDuringThePushIsStillSent() async {
        let edited = squat.renamed("Front squat", at: Fixtures.date(5))
        await store.save(squat)
        await remote.onPush { exercise in
            guard exercise.name == "Squat" else { return }
            await store.save(edited)
        }

        let outcome = await engine.flush()

        let pending = await store.pendingOperations()
        #expect(outcome == .synced(pushed: 1, dropped: 0))
        #expect(pending.map(\.exercise) == [edited])
    }

    @Test(.timeLimit(.minutes(1)))
    func aSecondFlushDoesNotRunWhileTheFirstIsOnTheNetwork() async {
        let (pushStarted, pushStartedContinuation) = AsyncStream.makeStream(of: Void.self)
        let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
        await store.save(squat)
        await remote.onPush { _ in
            pushStartedContinuation.yield()
            for await _ in release { break }
        }

        async let first = engine.flush()
        for await _ in pushStarted { break }
        let second = await engine.flush()
        releaseContinuation.yield()

        let firstOutcome = await first
        let pushed = await remote.pushed.count
        #expect(second == .alreadyRunning)
        #expect(firstOutcome == .synced(pushed: 1, dropped: 0))
        #expect(pushed == 1)
    }

    @Test
    func pullAcceptsNewerServerChangesButNeverOverwritesAPendingEdit() async throws {
        let store = InMemoryLocalStore(seed: [squat, bench])
        let engine = SyncEngine(store: store, remote: remote)
        await store.save(bench.renamed("Bench press", at: Fixtures.date(4)))
        await remote.respond(with: RemoteChanges(
            exercises: [
                squat.renamed("Squat (iPad)", at: Fixtures.date(3)),
                bench.renamed("Bench (iPad)", at: Fixtures.date(9)),
            ],
            cursor: SyncCursor(position: 7)
        ))

        let applied = try await engine.pull()

        let names = await store.exercises().map(\.name)
        let cursor = await store.cursor()
        #expect(applied == 1)
        #expect(names == ["Bench press", "Squat (iPad)"])
        #expect(cursor == SyncCursor(position: 7))
    }
}
