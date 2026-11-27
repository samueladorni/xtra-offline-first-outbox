//
//  InMemoryLocalStore.swift
//  LogbookData
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation
import LogbookDomain

/// The same contract the SwiftData store fulfils in the app, without the persistence.
public actor InMemoryLocalStore: LocalStore {
    private var rows: [UUID: Exercise]
    private var outbox: [PendingOperation] = []
    private var storedCursor: SyncCursor?

    public init(seed: [Exercise] = []) {
        rows = Dictionary(uniqueKeysWithValues: seed.map { ($0.id, $0) })
    }

    public func exercises() -> [Exercise] {
        rows.values
            .filter { !$0.isDeleted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func exercise(id: UUID) -> Exercise? {
        rows[id]
    }

    public func save(_ exercise: Exercise) {
        rows[exercise.id] = exercise
        if let index = outbox.firstIndex(where: { $0.id == exercise.id }) {
            // Collapsed: the latest state replaces the queued one and keeps its place in line.
            outbox[index] = PendingOperation(exercise: exercise)
        } else {
            outbox.append(PendingOperation(exercise: exercise))
        }
    }

    public func pendingOperations() -> [PendingOperation] {
        outbox
    }

    public func hasPendingOperation(for id: UUID) -> Bool {
        outbox.contains { $0.id == id }
    }

    public func remove(_ operation: PendingOperation) {
        outbox.removeAll { $0.exercise == operation.exercise }
    }

    public func recordFailure(of operation: PendingOperation, message: String) {
        guard let index = outbox.firstIndex(where: { $0.exercise == operation.exercise }) else { return }
        outbox[index].attempts += 1
        outbox[index].lastError = message
    }

    public func merge(_ remote: Exercise) -> Bool {
        let resolution = MergePolicy.resolve(
            local: rows[remote.id],
            remote: remote,
            hasPendingLocalChange: hasPendingOperation(for: remote.id)
        )
        guard resolution == .acceptRemote, rows[remote.id] != remote else { return false }
        rows[remote.id] = remote
        return true
    }

    public func cursor() -> SyncCursor? {
        storedCursor
    }

    public func setCursor(_ cursor: SyncCursor) {
        storedCursor = cursor
    }
}
