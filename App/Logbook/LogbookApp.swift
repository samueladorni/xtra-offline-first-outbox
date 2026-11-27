//
//  LogbookApp.swift
//  Logbook
//
//  Created by Samuel Adorni on 27/11/2026.
//

import SwiftUI
import LogbookData
import LogbookDomain
import LogbookPresentation

@main
struct LogbookApp: App {
    private let server = SimulatedServer(seed: SeedData.exercises)
    @State private var viewModel: LogbookViewModel

    init() {
        let store = InMemoryLocalStore(seed: SeedData.exercises)
        let engine = SyncEngine(store: store, remote: server)
        _viewModel = State(initialValue: LogbookViewModel(store: store, engine: engine))
    }

    var body: some Scene {
        WindowGroup {
            LogbookScreen(viewModel: viewModel, server: server)
        }
    }
}
