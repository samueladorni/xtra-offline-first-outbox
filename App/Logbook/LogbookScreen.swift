//
//  LogbookScreen.swift
//  Logbook
//
//  Created by Samuel Adorni on 27/11/2026.
//

import SwiftUI
import LogbookData
import LogbookDomain
import LogbookPresentation

struct LogbookScreen: View {
    @Bindable var viewModel: LogbookViewModel
    let server: SimulatedServer

    @State private var serverMode: SimulatedServer.Mode = .online
    @State private var renaming: Exercise?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                serverSection
                addSection
                exercisesSection
            }
            .navigationTitle("Logbook")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await viewModel.syncNow() }
                    }
                }
            }
            .refreshable { await viewModel.syncNow() }
            .task {
                await viewModel.load()
                await viewModel.syncNow()
            }
            .onChange(of: serverMode) { _, mode in
                Task {
                    await server.setMode(mode)
                    await viewModel.syncNow()
                }
            }
            .alert("Rename exercise", isPresented: isRenaming, presenting: renaming) { exercise in
                TextField("Name", text: $renameText)
                Button("Save") {
                    Task { await viewModel.rename(exercise, to: renameText) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )
    }

    private var serverSection: some View {
        Section {
            Picker("Server", selection: $serverMode) {
                ForEach(SimulatedServer.Mode.allCases, id: \.self) { mode in
                    Text(mode.rawValue.capitalized).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Button("Edit from another device") {
                Task {
                    await server.editFromAnotherDevice()
                    await viewModel.syncNow()
                }
            }
            SyncStatusRow(status: viewModel.status, pendingCount: viewModel.pendingCount, droppedCount: viewModel.droppedCount)
        } header: {
            Text("Simulated server")
        } footer: {
            Text("Changes are saved locally first and queued. Go offline, edit, then come back online: the queue is sent in order. A change the server rejects three times is dropped.")
        }
    }

    private var addSection: some View {
        Section {
            HStack {
                TextField("New exercise", text: $viewModel.draftName)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(viewModel.draftName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var exercisesSection: some View {
        Section("Exercises") {
            ForEach(viewModel.exercises) { exercise in
                Button {
                    renameText = exercise.name
                    renaming = exercise
                } label: {
                    ExerciseRow(exercise: exercise, pending: viewModel.pendingOperation(for: exercise))
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Task { await viewModel.delete(exercise) }
                    }
                }
            }
        }
    }

    private func add() {
        Task { await viewModel.addExercise() }
    }
}

private struct ExerciseRow: View {
    let exercise: Exercise
    let pending: PendingOperation?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                if let error = pending?.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer()
            if let pending {
                Label("\(pending.attempts)", systemImage: "icloud.and.arrow.up")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(pending.attempts > 0 ? Color.orange : Color.secondary)
            }
        }
    }
}

private struct SyncStatusRow: View {
    let status: LogbookViewModel.SyncStatus
    let pendingCount: Int
    let droppedCount: Int

    var body: some View {
        LabeledContent("Status") {
            Text(description)
                .multilineTextAlignment(.trailing)
        }
        LabeledContent("Waiting to be sent", value: pendingCount.formatted())
        if droppedCount > 0 {
            LabeledContent("Dropped after rejections", value: droppedCount.formatted())
        }
    }

    private var description: String {
        switch status {
        case .idle:
            "Not synced yet"
        case .syncing:
            "Syncing…"
        case let .synced(date):
            "Synced at \(date.formatted(date: .omitted, time: .standard))"
        case let .waitingToRetry(delay):
            "Retrying in \(delay.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))"
        case let .failed(message):
            message
        }
    }
}
