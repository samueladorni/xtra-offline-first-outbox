//
//  Policies.swift
//  LogbookDomain
//
//  Created by Samuel Adorni on 27/11/2026.
//

public enum MergePolicy {
    public enum Resolution: Equatable, Sendable {
        case keepLocal
        case acceptRemote
    }

    /// Last write wins on `modifiedAt`, with two exceptions:
    /// a local change still waiting to be sent always wins (it will overwrite the server on the
    /// next push), and deletions coming from the server always propagate.
    public static func resolve(local: Exercise?, remote: Exercise, hasPendingLocalChange: Bool) -> Resolution {
        if hasPendingLocalChange { return .keepLocal }
        guard let local else { return .acceptRemote }
        if remote.isDeleted { return .acceptRemote }
        return remote.modifiedAt >= local.modifiedAt ? .acceptRemote : .keepLocal
    }
}

public struct BackoffPolicy: Equatable, Sendable {
    public var base: Duration
    public var cap: Duration
    public var maxExponent: Int

    public init(base: Duration = .seconds(2), cap: Duration = .seconds(300), maxExponent: Int = 8) {
        self.base = base
        self.cap = cap
        self.maxExponent = maxExponent
    }

    /// 4 s, 8 s, 16 s… up to `cap`.
    ///
    /// The exponent is clamped before anything is computed: a device that stays offline long
    /// enough reaches attempt counts where 2^attempts no longer fits in an Int.
    public func delay(afterAttempts attempts: Int) -> Duration {
        let exponent = min(max(attempts, 1), maxExponent, 30)
        return min(cap, base * (1 << exponent))
    }
}
