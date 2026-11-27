//
//  Repositories.swift
//  LogbookDomain
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation

public protocol LocalStore: Sendable {
    /// Exercises that are not deleted, sorted by name.
    func exercises() async -> [Exercise]
    func exercise(id: UUID) async -> Exercise?

    /// Writes the exercise and queues it for the server in the same step.
    func save(_ exercise: Exercise) async

    func pendingOperations() async -> [PendingOperation]
    func hasPendingOperation(for id: UUID) async -> Bool
    /// Removes the operation unless a newer edit of the same exercise replaced it in the meantime.
    func remove(_ operation: PendingOperation) async
    func recordFailure(of operation: PendingOperation, message: String) async

    /// Applies a server change if `MergePolicy` accepts it. Returns whether anything changed.
    ///
    /// The decision and the write happen in one step: a local edit saved between them
    /// would otherwise be overwritten by an older server state.
    func merge(_ remote: Exercise) async -> Bool

    func cursor() async -> SyncCursor?
    func setCursor(_ cursor: SyncCursor) async
}

public protocol SyncRemote: Sendable {
    func push(_ exercise: Exercise) async throws(SyncError)
    func changes(since cursor: SyncCursor?) async throws(SyncError) -> RemoteChanges
}
