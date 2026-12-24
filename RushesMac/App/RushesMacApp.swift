// RushesMac/App/RushesMacApp.swift
// Point d'entrée de Rushes pour Mac (macOS 13 et plus, Intel et Apple Silicon).

import SwiftUI

@main
struct RushesMacApp: App {
    @StateObject private var store = MacProjectStore()

    var body: some Scene {
        WindowGroup("Rushes") {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: MacProjectStore
    @State private var openID: UUID?

    var body: some View {
        Group {
            if let id = openID, let project = store.project(id) {
                MacEditorView(project: project, store: store) { openID = nil }
                    .id(id)
            } else {
                MacHomeView { openID = $0 }
            }
        }
        .frame(minWidth: 1100, minHeight: 700)
        .background(Theme.bg)
        .foregroundColor(.white)
    }
}
