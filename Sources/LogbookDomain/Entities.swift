//
//  Entities.swift
//  LogbookDomain
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation

public struct Exercise: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var modifiedAt: Date
    /// Deletions are soft, so they can be synced like any other change.
    public var isDeleted: Bool

    public init(id: UUID = UUID(), name: String, modifiedAt: Date, isDeleted: Bool = false) {
        self.id = id
        self.name = name
        self.modifiedAt = modifiedAt
        self.isDeleted = isDeleted
    }

    public func renamed(_ name: String, at date: Date) -> Exercise {
        var copy = self
        copy.name = name
        copy.modifiedAt = date
        return copy
    }

    public func deleted(at date: Date) -> Exercise {
        var copy = self
        copy.isDeleted = true
        copy.modifiedAt = date
        return copy
    }
}

/// A local change waiting to reach the server. There is at most one per exercise.
public struct PendingOperation: Identifiable, Equatable, Sendable {
    public var exercise: Exercise
    public var attempts: Int
    public var lastError: String?

    public var id: UUID { exercise.id }

    public init(exercise: Exercise, attempts: Int = 0, lastError: String? = nil) {
        self.exercise = exercise
        self.attempts = attempts
        self.lastError = lastError
    }
}

public struct SyncCursor: Equatable, Codable, Sendable {
    public let position: Int

    public init(position: Int) {
        self.position = position
    }
}

public struct RemoteChanges: Equatable, Sendable {
    public let exercises: [Exercise]
    public let cursor: SyncCursor

    public init(exercises: [Exercise], cursor: SyncCursor) {
        self.exercises = exercises
        self.cursor = cursor
    }
}

public enum SyncError: Error, Equatable, Sendable {
    case offline
    /// The server refused the change itself (400, 403, 409, 422…): sending it again won't help.
    case rejected(status: Int, reason: String)
    case server(status: Int)

    public var isRejection: Bool {
        if case .rejected = self { true } else { false }
    }
}

extension SyncError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .offline: "The server can't be reached."
        case let .rejected(status, reason): "Rejected (\(status)): \(reason)"
        case let .server(status): "Server error (\(status))."
        }
    }
}
