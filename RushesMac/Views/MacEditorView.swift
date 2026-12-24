// RushesMac/Views/MacEditorView.swift
// Écran de montage Mac : barre du haut, aperçu + transport, inspecteur à droite, timeline en bas.
// Glisser-déposer des fichiers n'importe où dans la fenêtre pour les importer.

import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers

struct MacPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

struct MacEditorView: View {
    @StateObject private var model: MacEditorModel
    let onClose: () -> Void

    @State private var pps: Double = 80
    @State private var showFileImporter = false
    @State private var showMusicImporter = false
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showExport = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var dropTargeted = false

    init(project: Project, store: MacProjectStore, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: MacEditorModel(project: project, store: store))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    preview
                    transport
                }
                Divider()
                MacInspector(model: model)
                    .frame(width: 320)
            }
            Divider()
            timelineBar
            MacTimeline(model: model, pps: $pps)
                .frame(height: 170)
                .background(Theme.surface)
        }
        .background(Theme.bg)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if model.isImporting {
                ZStack {
                    Color.black.opacity(0.55)
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("Import en cours…")
                    }
                    .padding(28)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.importFiles(urls) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.movie, .video, .image, .audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await model.importFiles(urls) }
            }
        }
        .fileImporter(isPresented: $showMusicImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await model.importFiles(urls) }
            }
        }
        .photosPicker(isPresented: $showPhotos,
                      selection: $photoItems,
                      selectionBehavior: .ordered,
                      matching: .any(of: [.videos, .images]),
                      preferredItemEncoding: .current)
        .onChange(of: photoItems) { items in
            guard !items.isEmpty else { return }
            Task {
                await model.importPhotos(items)
                photoItems = []
            }
        }
        .sheet(isPresented: $showExport) {
            ExportPanel(model: model)
        }
        .sheet(isPresented: $showRename) {
            RenameSheet(text: $renameText) { model.rename(renameText) }
        }
        .alert("Oups", isPresented: Binding(get: { model.errorMessage != nil },
                                            set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onDisappear { model.teardown() }
    }

    // MARK: Barre du haut

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                model.teardown()
                onClose()
            } label: {
                Label("Projets", systemImage: "chevron.left")
            }
            .buttonStyle(.plain)
            .foregroundColor(Theme.textSecondary)

            Button {
                renameText = model.project.name
                showRename = true
            } label: {
                HStack(spacing: 6) {
                    Text(model.project.name).font(.system(size: 14, weight: .semibold))
                    Image(systemName: "pencil").font(.system(size: 11)).foregroundColor(Theme.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .help("Renommer le projet")

            Spacer()

            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)
                .help("Annuler (⌘Z)")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
                .help("Rétablir (⇧⌘Z)")

            AccentButton(title: "Exporter", icon: "square.and.arrow.up") {
                model.pause()
                showExport = true
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(model.project.clips.isEmpty)
            .opacity(model.project.clips.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(Theme.surface)
    }

    // MARK: Aperçu

    private var preview: some View {
        ZStack {
            Color.black
            if model.project.clips.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 40))
                    Text("Glisse des vidéos, photos ou musiques ici")
                    HStack {
                        Button("Importer des fichiers…") { showFileImporter = true }
                        Button("Depuis Photos…") { showPhotos = true }
                    }
                }
                .foregroundColor(Theme.textSecondary)
            } else {
                MacPlayerView(player: model.player)
                    .onTapGesture { model.togglePlay() }
            }
        }
        .aspectRatio(model.project.aspect.ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    private var transport: some View {
        HStack(spacing: 16) {
            Text("\(formatTime(model.currentTime, tenths: true)) / \(formatTime(model.duration, tenths: true))")
                .font(.system(size: 12).monospacedDigit())
                .foregroundColor(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button { model.seek(to: 0) } label: { Image(systemName: "backward.end.fill") }
                .help("Début")
            Button { model.step(frames: -1) } label: { Image(systemName: "chevron.left") }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .help("Image précédente (←)")
            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .frame(width: 34, height: 34)
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(model.project.clips.isEmpty)
            .help("Lecture / pause (Espace)")
            Button { model.step(frames: 1) } label: { Image(systemName: "chevron.right") }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .help("Image suivante (→)")
            Button { model.seek(to: model.duration) } label: { Image(systemName: "forward.end.fill") }
                .help("Fin")

            Spacer().frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    // MARK: Barre de la timeline

    private var timelineBar: some View {
        HStack(spacing: 2) {
            BarButton(icon: "plus.rectangle.on.rectangle", title: "Importer") { showFileImporter = true }
                .keyboardShortcut("i", modifiers: .command)
            BarButton(icon: "photo.on.rectangle", title: "Photos") { showPhotos = true }
            BarButton(icon: "music.note", title: "Musique") { showMusicImporter = true }

            Divider().frame(height: 30).padding(.horizontal, 6)

            BarButton(icon: "scissors", title: "Diviser") { model.splitAtPlayhead() }
                .keyboardShortcut("b", modifiers: .command)
            BarButton(icon: "plus.square.on.square", title: "Dupliquer") { model.duplicateSelection() }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(model.selection == nil)
            BarButton(icon: "arrow.left", title: "Avant") { model.moveSelectedClip(by: -1) }
                .disabled(model.selectedClipID == nil)
            BarButton(icon: "arrow.right", title: "Après") { model.moveSelectedClip(by: 1) }
                .disabled(model.selectedClipID == nil)
            BarButton(icon: "trash", title: "Supprimer", tint: Theme.accent) { model.deleteSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(model.selection == nil)

            Spacer()

            Button { pps = max(15, pps / 1.4) } label: { Image(systemName: "minus.magnifyingglass") }
                .buttonStyle(.plain)
                .keyboardShortcut("-", modifiers: .command)
            Slider(value: $pps, in: 15...300)
                .frame(width: 140)
                .controlSize(.small)
                .tint(Theme.accent)
            Button { pps = min(300, pps * 1.4) } label: { Image(systemName: "plus.magnifyingglass") }
                .buttonStyle(.plain)
                .keyboardShortcut("+", modifiers: .command)
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(Theme.bg)
    }
}

// MARK: - Renommer

struct RenameSheet: View {
    @Binding var text: String
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Renommer le projet").font(.headline)
            TextField("Nom du projet", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .onSubmit {
                    onConfirm()
                    dismiss()
                }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("OK") {
                    onConfirm()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

// MARK: - Export

struct ExportPanel: View {
    @ObservedObject var model: MacEditorModel
    @Environment(\.dismiss) private var dismiss

    @State private var resolution: ExportResolution = .p1080
    @State private var fps = 30
    @State private var hevc = false
    @State private var state: ExportState = .idle

    enum ExportState: Equatable {
        case idle
        case exporting(Double)
        case done(URL)
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Exporter la vidéo").font(.title3.weight(.bold))

            switch state {
            case .idle, .failed:
                settings
            case .exporting(let p):
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView(value: p).tint(Theme.accent)
                    Text("Export en cours… \(Int(p * 100)) %").font(.system(size: 12).monospacedDigit())
                }
                .frame(width: 380)
            case .done(let url):
                VStack(alignment: .leading, spacing: 12) {
                    Label("Vidéo exportée", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundColor(Theme.accent)
                    Text(url.path).font(.system(size: 11)).foregroundColor(Theme.textSecondary).lineLimit(2)
                    HStack {
                        Button("Afficher dans le Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        Button("Lire") { NSWorkspace.shared.open(url) }
                        Spacer()
                        Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction)
                    }
                }
                .frame(width: 380)
            }
        }
        .padding(24)
        .interactiveDismissDisabled(isExporting)
    }

    private var isExporting: Bool {
        if case .exporting = state { return true }
        return false
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .failed(let message) = state {
                Text(message).font(.system(size: 12)).foregroundColor(Theme.accent)
            }
            Picker("Résolution", selection: $resolution) {
                ForEach(ExportResolution.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Images/s", selection: $fps) {
                Text("30").tag(30)
                Text("60").tag(60)
            }
            .pickerStyle(.segmented)
            Toggle("HEVC (fichier plus léger)", isOn: $hevc)
            let size = model.project.aspect.renderSize(shortSide: CGFloat(resolution.rawValue))
            Text("\(Int(size.width)) × \(Int(size.height)) · \(formatTime(model.duration)) · MP4")
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(Theme.textSecondary)
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Exporter…") { chooseDestinationAndExport() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 380)
    }

    private func chooseDestinationAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = model.project.name + ".mp4"
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }

        state = .exporting(0)
        let project = model.project
        let dir = model.mediaDir
        Task { @MainActor in
            do {
                try await MacExporter.export(project: project,
                                             mediaDirectory: dir,
                                             to: url,
                                             resolution: resolution,
                                             fps: fps,
                                             hevc: hevc) { p in
                    if case .exporting = state { state = .exporting(p) }
                }
                state = .done(url)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
