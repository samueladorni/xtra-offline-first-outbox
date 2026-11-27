//
//  LogbookViewModelTests.swift
//  LogbookTests
//
//  Created by Samuel Adorni on 27/11/2026.
//

import Testing
import LogbookData
import LogbookDomain
@testable import LogbookPresentation

@MainActor
struct LogbookViewModelTests {
    private let store = InMemoryLocalStore()
    private let remote = ScriptedRemote()

    private func makeViewModel(
        clock: any Clock<Duration> = ImmediateClock(),
        debounce: Duration = .milliseconds(600)
    ) -> LogbookViewModel {
        LogbookViewModel(
            store: store,
            engine: SyncEngine(store: store, remote: remote),
            clock: clock,
            debounce: debounce
        )
    }

    @Test
    func anAddedExerciseIsQueuedThenSyncedAfterTheDebounce() async {
        let viewModel = makeViewModel()
        viewModel.draftName = "  Deadlift "

        await viewModel.addExercise()

        #expect(viewModel.exercises.map(\.name) == ["Deadlift"])
        #expect(viewModel.pendingCount == 1)
        #expect(viewModel.draftName.isEmpty)

        await viewModel.scheduledSync?.value

        let pushed = await remote.pushed.map(\.name)
        #expect(pushed == ["Deadlift"])
        #expect(viewModel.pendingCount == 0)
        #expect(viewModel.status.isSynced)
    }

    @Test
    func aFailedPushIsRetriedOnItsOwn() async throws {
        let viewModel = makeViewModel()
        await remote.failPushes(of: "Deadlift", with: .offline)
        viewModel.draftName = "Deadlift"
        await viewModel.addExercise()
        let deadlift = try #require(viewModel.exercises.first)

        await viewModel.scheduledSync?.value
        #expect(viewModel.status == .waitingToRetry(after: .seconds(4)))
        #expect(viewModel.pendingOperation(for: deadlift)?.attempts == 1)

        await viewModel.scheduledSync?.value
        #expect(viewModel.status.isSynced)
        #expect(viewModel.pendingCount == 0)
    }

    @Test(arguments: ["", "   ", "\n"])
    func blankNamesAreIgnored(name: String) async {
        let viewModel = makeViewModel()
        viewModel.draftName = name

        await viewModel.addExercise()

        #expect(viewModel.exercises.isEmpty)
        #expect(viewModel.scheduledSync == nil)
    }

    @Test
    func deletingHidesTheExerciseAndQueuesTheDeletion() async throws {
        // A real clock and a long debounce: no sync may run and empty the queue mid-test.
        let viewModel = makeViewModel(clock: ContinuousClock(), debounce: .seconds(60))
        viewModel.draftName = "Deadlift"
        await viewModel.addExercise()
        let deadlift = try #require(viewModel.exercises.first)

        await viewModel.delete(deadlift)

        #expect(viewModel.exercises.isEmpty)
        #expect(viewModel.pendingOperation(for: deadlift)?.exercise.isDeleted == true)
    }
}

private extension LogbookViewModel.SyncStatus {
    var isSynced: Bool {
        if case .synced = self { true } else { false }
    }
}
