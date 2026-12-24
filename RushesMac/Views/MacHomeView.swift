// RushesMac/Views/MacHomeView.swift
// Accueil Mac : nouveau projet, grille des projets, glisser-déposer de fichiers pour démarrer.

import SwiftUI

struct MacHomeView: View {
    @EnvironmentObject private var store: MacProjectStore
    let onOpen: (UUID) -> Void

    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var dropTargeted = false
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @State private var deletingID: UUID?

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 18)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                newProjectCard
                Text("Mes projets").font(.system(size: 15, weight: .bold))
                if store.projects.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "film.stack").font(.system(size: 40))
                        Text("Aucun projet pour l'instant")
                    }
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(store.projects) { project in
                            MacProjectCard(project: project, mediaDir: store.mediaDirectory(for: project.id))
                                .onTapGesture(count: 1) { onOpen(project.id) }
                                .contextMenu {
                                    Button("Ouvrir") { onOpen(project.id) }
                                    Button("Renommer…") {
                                        renameText = project.name
                                        renamingID = project.id
                                    }
                                    Button("Dupliquer") { store.duplicate(project.id) }
                                    Divider()
                                    Button("Supprimer…") { deletingID = project.id }
                                }
                        }
                    }
                }
            }
            .padding(28)
        }
        .background(Theme.bg)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if isImporting {
                ZStack {
                    Color.black.opacity(0.55)
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("Préparation du projet…")
                    }
                    .padding(28)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await createProject(with: urls) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .sheet(isPresented: Binding(get: { renamingID != nil }, set: { if !$0 { renamingID = nil } })) {
            RenameSheet(text: $renameText) {
                if let id = renamingID { store.rename(id, to: renameText) }
            }
        }
        .confirmationDialog("Supprimer ce projet ?",
                            isPresented: Binding(get: { deletingID != nil }, set: { if !$0 { deletingID = nil } })) {
            Button("Supprimer", role: .destructive) {
                if let id = deletingID { store.delete(id) }
            }
        } message: {
            Text("Les fichiers d'origine ne sont pas touchés.")
        }
        .alert("Oups", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Rushes")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.gradient)
            Text("Monte tes vidéos en quelques gestes.")
                .foregroundColor(Theme.textSecondary)
        }
    }

    private var newProjectCard: some View {
        Button {
            let project = store.createProject()
            onOpen(project.id)
        } label: {
            HStack(spacing: 18) {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.white))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nouveau projet").font(.system(size: 20, weight: .bold))
                    Text("Ou glisse directement des vidéos sur cette fenêtre").opacity(0.8)
                }
                .foregroundColor(.black)
                Spacer()
            }
            .padding(22)
            .frame(maxWidth: 640)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.gradient))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("n", modifiers: .command)
    }

    private func createProject(with urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }
        var project = store.createProject()
        do {
            let result = try await MacMediaImporter.importFiles(urls,
                                                                into: store.mediaDirectory(for: project.id),
                                                                audioStart: 0)
            project.clips = result.clips
            project.audio = result.audio
            let total = project.totalDuration
            for i in project.audio.indices where total > 0 {
                project.audio[i].trimEnd = min(project.audio[i].sourceDuration, max(0.5, total))
            }
            project.updatedAt = Date()
            store.save(project)
            onOpen(project.id)
        } catch {
            store.save(project)
            errorMessage = error.localizedDescription
        }
    }
}

struct MacProjectCard: View {
    let project: Project
    let mediaDir: URL
    @State private var cover: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.surface2
                if let cover {
                    Image(nsImage: cover).resizable().scaledToFill()
                } else {
                    Image(systemName: "film").font(.system(size: 30)).foregroundColor(Theme.textSecondary)
                }
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(hovering ? Theme.accent : Theme.stroke, lineWidth: hovering ? 2 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                Text(formatTime(project.totalDuration))
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .padding(8)
            }
            Text(project.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(project.updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "fr_FR"))))
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task(id: project.clips.first?.fileName) {
            guard let first = project.clips.first else {
                cover = nil
                return
            }
            cover = await ThumbnailProvider.shared.thumbnail(url: mediaDir.appendingPathComponent(first.fileName),
                                                             time: first.trimStart + min(0.5, first.sourceRange / 2),
                                                             maxSize: 480)
        }
    }
}
