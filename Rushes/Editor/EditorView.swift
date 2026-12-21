// Rushes/Editor/EditorView.swift
// Écran de montage : barre du haut, aperçu, transport, timeline et barre d'outils contextuelle.

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

enum EditorSheet: Identifiable {
    case speed(UUID), volume(UUID), filters(UUID), adjust(UUID), framing(UUID), trim(UUID)
    case transition(Int)
    case format, background, export
    case audioVolume(UUID), audioTrim(UUID)

    var id: String { String(describing: self) }
}

struct EditorView: View {
    @State private var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var activeSheet: EditorSheet?
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showAudioImporter = false
    @State private var showRename = false
    @State private var renameText = ""

    init(project: Project, store: ProjectStore) {
        _vm = State(initialValue: EditorViewModel(project: project, store: store))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            preview
            transport
            EditTimelineView(vm: vm,
                         onTransitionTap: { activeSheet = .transition($0) },
                         onAddMedia: { showPicker = true },
                         onAddAudio: { showAudioImporter = true })
                .frame(height: 150)
            toolBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundStyle(.white)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
                .presentationDetents(detents(for: sheet))
                .presentationBackground(Theme.surface)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(320)))
        }
        .photosPicker(isPresented: $showPicker,
                      selection: $pickerItems,
                      selectionBehavior: .ordered,
                      matching: .any(of: [.videos, .images]),
                      preferredItemEncoding: .current)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await vm.addMedia(items)
                pickerItems = []
            }
        }
        .fileImporter(isPresented: $showAudioImporter, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result {
                Task { await vm.addAudio(from: url) }
            }
        }
        .overlay {
            if vm.isImporting {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Import en cours…").font(.subheadline)
                    }
                    .padding(24)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
                }
            }
        }
        .alert("Oups", isPresented: Binding(get: { vm.errorMessage != nil },
                                            set: { if !$0 { vm.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert("Renommer le projet", isPresented: $showRename) {
            TextField("Nom", text: $renameText)
            Button("Annuler", role: .cancel) {}
            Button("OK") { vm.rename(renameText) }
        }
        .onDisappear { vm.teardown() }
    }

    // MARK: Haut

    private var topBar: some View {
        HStack(spacing: 18) {
            Button {
                vm.teardown()
                dismiss()
            } label: {
                Image(systemName: "xmark").font(.title3.weight(.semibold))
            }
            Button {
                renameText = vm.project.name
                showRename = true
            } label: {
                Text(vm.project.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
            Button { vm.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!vm.canUndo)
                .opacity(vm.canUndo ? 1 : 0.3)
            Button { vm.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!vm.canRedo)
                .opacity(vm.canRedo ? 1 : 0.3)
            Button {
                vm.pause()
                activeSheet = .export
            } label: {
                Text("Exporter")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.gradient))
            }
            .disabled(vm.project.clips.isEmpty)
            .opacity(vm.project.clips.isEmpty ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .frame(height: 50)
    }

    // MARK: Aperçu

    private var preview: some View {
        ZStack {
            Color.black
            if vm.project.clips.isEmpty {
                Button {
                    showPicker = true
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "plus.rectangle.on.rectangle").font(.largeTitle)
                        Text("Ajouter des vidéos ou des photos").font(.subheadline)
                    }
                    .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            } else {
                PlayerView(player: vm.player)
                    .onTapGesture { vm.togglePlay() }
            }
        }
        .aspectRatio(vm.project.aspect.ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var transport: some View {
        HStack {
            Text("\(formatTime(vm.currentTime, tenths: true)) / \(formatTime(vm.duration, tenths: true))")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { vm.togglePlay() } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(vm.project.clips.isEmpty)
            HStack(spacing: 16) {
                Button { vm.seek(to: 0) } label: { Image(systemName: "backward.end.fill") }
                Button { vm.seek(to: vm.duration) } label: { Image(systemName: "forward.end.fill") }
            }
            .font(.footnote)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    // MARK: Barre d'outils

    private var toolBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                if let id = vm.selectedClipID, let clip = vm.clip(id) {
                    clipTools(clip)
                } else if let id = vm.selectedAudioID {
                    audioTools(id)
                } else {
                    mainTools
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 74)
        .background(Theme.surface)
    }

    @ViewBuilder
    private var mainTools: some View {
        ToolButton(icon: "plus.rectangle.on.rectangle", title: "Médias") { showPicker = true }
        ToolButton(icon: "music.note", title: "Audio") { showAudioImporter = true }
        ToolButton(icon: "scissors", title: "Diviser") { vm.splitAtPlayhead() }
        ToolButton(icon: "aspectratio", title: "Format") { activeSheet = .format }
        ToolButton(icon: "square.on.square.dashed", title: "Fond") { activeSheet = .background }
    }

    @ViewBuilder
    private func clipTools(_ clip: VideoClip) -> some View {
        ToolButton(icon: "chevron.down", title: "Fermer", tint: Theme.textSecondary) { vm.selection = nil }
        ToolButton(icon: "scissors", title: "Diviser") { vm.splitAtPlayhead() }
        ToolButton(icon: clip.isPhoto ? "timer" : "arrow.left.and.right.square", title: clip.isPhoto ? "Durée" : "Rogner") {
            activeSheet = .trim(clip.id)
        }
        if !clip.isPhoto {
            ToolButton(icon: "speedometer", title: "Vitesse") { activeSheet = .speed(clip.id) }
            ToolButton(icon: clip.volume == 0 ? "speaker.slash" : "speaker.wave.2", title: "Volume") {
                activeSheet = .volume(clip.id)
            }
        }
        ToolButton(icon: "camera.filters", title: "Filtres") { activeSheet = .filters(clip.id) }
        ToolButton(icon: "slider.horizontal.3", title: "Réglages") { activeSheet = .adjust(clip.id) }
        ToolButton(icon: "crop", title: "Cadrage") { activeSheet = .framing(clip.id) }
        ToolButton(icon: "plus.square.on.square", title: "Dupliquer") { vm.duplicateSelection() }
        ToolButton(icon: "arrow.left", title: "Avant") { vm.moveSelectedClip(by: -1) }
        ToolButton(icon: "arrow.right", title: "Après") { vm.moveSelectedClip(by: 1) }
        ToolButton(icon: "trash", title: "Supprimer", tint: Theme.accent) { vm.deleteSelection() }
    }

    @ViewBuilder
    private func audioTools(_ id: UUID) -> some View {
        ToolButton(icon: "chevron.down", title: "Fermer", tint: Theme.textSecondary) { vm.selection = nil }
        ToolButton(icon: "speaker.wave.2", title: "Volume") { activeSheet = .audioVolume(id) }
        ToolButton(icon: "arrow.left.and.right.square", title: "Rogner") { activeSheet = .audioTrim(id) }
        ToolButton(icon: "arrow.right.to.line", title: "Caler ici") { vm.snapAudioToPlayhead() }
        ToolButton(icon: "scissors", title: "Diviser") { vm.splitAtPlayhead() }
        ToolButton(icon: "plus.square.on.square", title: "Dupliquer") { vm.duplicateSelection() }
        ToolButton(icon: "trash", title: "Supprimer", tint: Theme.accent) { vm.deleteSelection() }
    }

    // MARK: Feuilles

    private func detents(for sheet: EditorSheet) -> Set<PresentationDetent> {
        switch sheet {
        case .export: [.medium]
        case .adjust: [.height(380)]
        default: [.height(300)]
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: EditorSheet) -> some View {
        switch sheet {
        case .speed(let id): SpeedSheet(vm: vm, clipID: id)
        case .volume(let id): VolumeSheet(vm: vm, clipID: id)
        case .filters(let id): FilterSheet(vm: vm, clipID: id)
        case .adjust(let id): AdjustSheet(vm: vm, clipID: id)
        case .framing(let id): FramingSheet(vm: vm, clipID: id)
        case .trim(let id): TrimSheet(vm: vm, clipID: id)
        case .transition(let index): TransitionSheet(vm: vm, index: index)
        case .format: FormatSheet(vm: vm)
        case .background: BackgroundSheet(vm: vm)
        case .export: ExportSheet(vm: vm)
        case .audioVolume(let id): AudioVolumeSheet(vm: vm, audioID: id)
        case .audioTrim(let id): AudioTrimSheet(vm: vm, audioID: id)
        }
    }
}
