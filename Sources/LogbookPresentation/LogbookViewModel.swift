//
//  LogbookViewModel.swift
//  LogbookPresentation
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation
import Observation
import LogbookDomain

@Observable
public final class LogbookViewModel {
    nonisolated public enum SyncStatus: Equatable, Sendable {
        case idle
        case syncing
        case synced(at: Date)
        case waitingToRetry(after: Duration)
        case failed(String)
    }

    public private(set) var exercises: [Exercise] = []
    public private(set) var pending: [UUID: PendingOperation] = [:]
    public private(set) var status: SyncStatus = .idle
    public private(set) var droppedCount = 0
    public var draftName = ""

    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private(set) var scheduledSync: Task<Void, Never>?

    public init(
        store: any LocalStore,
        engine: SyncEngine,
        clock: any Clock<Duration> = ContinuousClock(),
        debounce: Duration = .milliseconds(600)
    ) {
        self.store = store
        self.engine = engine
        self.clock = clock
        self.debounce = debounce
    }

    public var pendingCount: Int { pending.count }

    public func pendingOperation(for exercise: Exercise) -> PendingOperation? {
        pending[exercise.id]
    }

    public func load() async {
        await reload()
    }

    public func addExercise() async {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        draftName = ""
        await store.save(Exercise(name: name, modifiedAt: .now))
        await localChangeSaved()
    }

    public func rename(_ exercise: Exercise, to newName: String) async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != exercise.name else { return }
        await store.save(exercise.renamed(name, at: .now))
        await localChangeSaved()
    }

    public func delete(_ exercise: Exercise) async {
        await store.save(exercise.deleted(at: .now))
        await localChangeSaved()
    }

    /// Pushes the outbox, then pulls what changed on the server.
    public func syncNow() async {
        scheduledSync?.cancel()
        scheduledSync = nil
        await sync()
    }

    // MARK: Private

    private func localChangeSaved() async {
        await reload()
        // Edits in quick succession collapse into one operation and one push.
        schedule(after: debounce)
    }

    private func sync() async {
        status = .syncing
        var retryDelay: Duration?
        switch await engine.flush() {
        case .alreadyRunning:
            return
        case let .synced(_, dropped):
            droppedCount += dropped
            do {
                try await engine.pull()
                status = .synced(at: .now)
            } catch {
                status = .failed(error.localizedDescription)
            }
        case let .retry(delay, _, dropped):
            droppedCount += dropped
            status = .waitingToRetry(after: delay)
            retryDelay = delay
        }
        await reload()
        if let retryDelay {
            schedule(after: retryDelay)
        }
    }

    private func schedule(after delay: Duration) {
        scheduledSync?.cancel()
        scheduledSync = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: delay)
            } catch {
                return
            }
            await self?.sync()
        }
    }

    private func reload() async {
        exercises = await store.exercises()
        let operations = await store.pendingOperations()
        pending = Dictionary(uniqueKeysWithValues: operations.map { ($0.id, $0) })
    }
}
