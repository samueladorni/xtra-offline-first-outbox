//
//  PolicyTests.swift
//  LogbookTests
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Foundation
import Testing
import LogbookDomain

@Suite(.tags(.policy))
struct MergePolicyTests {
    struct Scenario: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let local: Exercise?
        let remote: Exercise
        let hasPendingLocalChange: Bool
        let expected: MergePolicy.Resolution
    }

    static let scenarios: [Scenario] = [
        Scenario(
            testDescription: "unknown locally",
            local: nil,
            remote: Fixtures.exercise("Squat", at: 1),
            hasPendingLocalChange: false,
            expected: .acceptRemote
        ),
        Scenario(
            testDescription: "server is newer",
            local: Fixtures.exercise("Squat", at: 1),
            remote: Fixtures.exercise("Squat", at: 2),
            hasPendingLocalChange: false,
            expected: .acceptRemote
        ),
        Scenario(
            testDescription: "same timestamp",
            local: Fixtures.exercise("Squat", at: 2),
            remote: Fixtures.exercise("Squat", at: 2),
            hasPendingLocalChange: false,
            expected: .acceptRemote
        ),
        Scenario(
            testDescription: "server is older",
            local: Fixtures.exercise("Squat", at: 5),
            remote: Fixtures.exercise("Squat", at: 2),
            hasPendingLocalChange: false,
            expected: .keepLocal
        ),
        Scenario(
            testDescription: "older deletion still propagates",
            local: Fixtures.exercise("Squat", at: 5),
            remote: Fixtures.exercise("Squat", at: 2, deleted: true),
            hasPendingLocalChange: false,
            expected: .acceptRemote
        ),
        Scenario(
            testDescription: "pending local edit beats a newer server edit",
            local: Fixtures.exercise("Squat", at: 1),
            remote: Fixtures.exercise("Squat", at: 9),
            hasPendingLocalChange: true,
            expected: .keepLocal
        ),
        Scenario(
            testDescription: "pending local edit beats a server deletion",
            local: Fixtures.exercise("Squat", at: 1),
            remote: Fixtures.exercise("Squat", at: 9, deleted: true),
            hasPendingLocalChange: true,
            expected: .keepLocal
        ),
    ]

    @Test(arguments: MergePolicyTests.scenarios)
    func resolves(_ scenario: Scenario) {
        let resolution = MergePolicy.resolve(
            local: scenario.local,
            remote: scenario.remote,
            hasPendingLocalChange: scenario.hasPendingLocalChange
        )

        #expect(resolution == scenario.expected)
    }
}

@Suite(.tags(.policy))
struct BackoffPolicyTests {
    @Test(arguments: zip(
        [Int.min, 0, 1, 2, 3, 7, 8, 62, 64, Int.max],
        [4, 4, 4, 8, 16, 256, 300, 300, 300, 300]
    ))
    func doublesUpToTheCap(attempts: Int, seconds: Int) {
        #expect(BackoffPolicy().delay(afterAttempts: attempts) == .seconds(seconds))
    }

    @Test
    func anOversizedExponentIsStillClamped() {
        let policy = BackoffPolicy(base: .milliseconds(1), cap: .seconds(10_000_000), maxExponent: 200)

        #expect(policy.delay(afterAttempts: 1_000) == .milliseconds(1) * (1 << 30))
    }

    #if os(macOS) || os(Linux)
    // The first version computed 2^attempts as a Double and converted it to an Int.
    // Past 62 failed attempts the result no longer fits and the process traps.
    @Test(.tags(.regression))
    func theUnclampedFormulaCrashesOnceTheExponentOverflows() async {
        await #expect(processExitsWith: .failure) {
            _ = UnclampedBackoff.seconds(afterAttempts: 64)
        }
    }
    #endif
}

enum UnclampedBackoff {
    static func seconds(afterAttempts attempts: Int) -> Int {
        min(300, Int(pow(2, Double(attempts))) * 2)
    }
}
