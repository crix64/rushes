// Rushes/Home/HomeView.swift
// Accueil : nouveau projet (ouvre Photos directement) et grille des projets existants.

import SwiftUI
import PhotosUI

struct HomeView: View {
    @Environment(ProjectStore.self) private var store

    @State private var path: [UUID] = []
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var errorMessage: String?

    @State private var renaming: Project?
    @State private var renameText = ""
    @State private var deleting: Project?

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    newProjectCard
                    projectsSection
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationDestination(for: UUID.self) { id in
                if let project = store.project(id) {
                    EditorView(project: project, store: store)
                }
            }
        }
        .photosPicker(isPresented: $showPicker,
                      selection: $pickerItems,
                      selectionBehavior: .ordered,
                      matching: .any(of: [.videos, .images]),
                      preferredItemEncoding: .current)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await createProject(with: items) }
        }
        .overlay {
            if isImporting {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Préparation du projet…").font(.subheadline)
                    }
                    .padding(24)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
                }
            }
        }
        .alert("Renommer", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nom du projet", text: $renameText)
            Button("Annuler", role: .cancel) {}
            Button("OK") {
                if let p = renaming { store.rename(p.id, to: renameText) }
            }
        }
        .confirmationDialog("Supprimer ce projet ?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let p = deleting { store.delete(p.id) }
            }
        } message: {
            Text("Les vidéos d'origine restent dans Photos.")
        }
        .alert("Oups", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Rushes")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.gradient)
            Text("Monte tes vidéos en quelques gestes.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.top, 12)
    }

    private var newProjectCard: some View {
        Button {
            showPicker = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "plus")
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(.white))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nouveau projet")
                        .font(.title3.weight(.bold))
                    Text("Choisis tes vidéos et photos")
                        .font(.subheadline)
                        .opacity(0.8)
                }
                .foregroundStyle(.black)
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.gradient))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var projectsSection: some View {
        Text("Mes projets")
            .font(.headline)
            .foregroundStyle(.white)
        if store.projects.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "film.stack")
                    .font(.system(size: 40))
                Text("Aucun projet pour l'instant")
                    .font(.subheadline)
            }
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(store.projects) { project in
                    ProjectCard(project: project, mediaDir: store.mediaDirectory(for: project.id))
                        .onTapGesture { path.append(project.id) }
                        .contextMenu {
                            Button {
                                renameText = project.name
                                renaming = project
                            } label: { Label("Renommer", systemImage: "pencil") }
                            Button {
                                store.duplicate(project.id)
                            } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) {
                                deleting = project
                            } label: { Label("Supprimer", systemImage: "trash") }
                        }
                }
            }
        }
    }

    // MARK: Création

    private func createProject(with items: [PhotosPickerItem]) async {
        isImporting = true
        defer {
            isImporting = false
            pickerItems = []
        }
        var project = store.createProject()
        do {
            project.clips = try await MediaImporter.importItems(items, into: store.mediaDirectory(for: project.id))
            project.updatedAt = Date()
            store.save(project)
            path.append(project.id)
        } catch {
            errorMessage = error.localizedDescription
            store.save(project)
        }
    }
}

struct ProjectCard: View {
    let project: Project
    let mediaDir: URL
    @State private var cover: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.surface2
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    Image(systemName: "film").font(.title).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .bottomTrailing) {
                Text(formatTime(project.totalDuration))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .padding(8)
            }
            Text(project.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(project.updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "fr_FR"))))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .task(id: project.clips.first?.fileName) {
            guard let first = project.clips.first else {
                cover = nil
                return
            }
            cover = await ThumbnailProvider.shared.thumbnail(url: mediaDir.appendingPathComponent(first.fileName),
                                                             time: first.trimStart + min(0.5, first.sourceRange / 2),
                                                             maxSize: 400)
        }
    }
}
