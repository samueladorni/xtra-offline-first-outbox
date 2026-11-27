//
//  SimulatedServer.swift
//  LogbookData
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation
import LogbookDomain

/// A server that can be switched offline or made to reject every push, to see the outbox at work.
public actor SimulatedServer: SyncRemote {
    public enum Mode: String, CaseIterable, Sendable {
        case online
        case offline
        case rejecting
    }

    public private(set) var mode: Mode = .online
    private var rows: [UUID: Exercise]
    // Position in the log is the cursor: pulls return what changed after it.
    private var changeLog: [UUID]
    private let latency: Duration

    public init(seed: [Exercise] = [], latency: Duration = .milliseconds(300)) {
        self.rows = Dictionary(uniqueKeysWithValues: seed.map { ($0.id, $0) })
        self.changeLog = seed.map(\.id)
        self.latency = latency
    }

    public func setMode(_ mode: Mode) {
        self.mode = mode
    }

    public func push(_ exercise: Exercise) async throws(SyncError) {
        try await respond()
        if mode == .rejecting {
            throw .rejected(status: 422, reason: "\(exercise.name) is not a valid exercise")
        }
        rows[exercise.id] = exercise
        changeLog.append(exercise.id)
    }

    public func changes(since cursor: SyncCursor?) async throws(SyncError) -> RemoteChanges {
        try await respond()
        var seen = Set<UUID>()
        let changed = changeLog
            .dropFirst(cursor?.position ?? 0)
            .reversed()
            .filter { seen.insert($0).inserted }
            .compactMap { rows[$0] }
        return RemoteChanges(exercises: changed, cursor: SyncCursor(position: changeLog.count))
    }

    /// Renames a random exercise as if another device had edited it.
    @discardableResult
    public func editFromAnotherDevice(at date: Date = .now) -> Exercise? {
        guard let target = rows.values.filter({ !$0.isDeleted }).randomElement() else { return nil }
        let suffix = " (iPad)"
        let name = target.name.hasSuffix(suffix) ? String(target.name.dropLast(suffix.count)) : target.name + suffix
        let edited = target.renamed(name, at: date)
        rows[edited.id] = edited
        changeLog.append(edited.id)
        return edited
    }

    private func respond() async throws(SyncError) {
        try? await Task.sleep(for: latency)
        if mode == .offline {
            throw .offline
        }
    }
}

public enum SeedData {
    private static let synced = Date(timeIntervalSince1970: 1_790_000_000)

    public static let exercises: [Exercise] = [
        "Back squat", "Bench press", "Deadlift", "Overhead press", "Pull-up",
    ].map { Exercise(name: $0, modifiedAt: synced) }
}
