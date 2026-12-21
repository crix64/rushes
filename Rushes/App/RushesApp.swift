// Rushes/App/RushesApp.swift
// Point d'entrée de l'appli.

import SwiftUI

@main
struct RushesApp: App {
    @State private var store = ProjectStore()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
