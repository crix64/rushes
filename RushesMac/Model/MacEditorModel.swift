// RushesMac/Model/MacEditorModel.swift
// État de l'éditeur Mac : projet, lecteur, sélection, annuler/rétablir et opérations de montage.

import SwiftUI
import AVFoundation
import PhotosUI
import Combine

enum EditorSelection: Equatable {
    case clip(UUID)
    case audio(UUID)
}

@MainActor
final class MacEditorModel: ObservableObject {
    @Published var project: Project
    @Published var currentTime: Double = 0
    @Published var isPlaying = false
    @Published var selection: EditorSelection?
    @Published var isImporting = false
    @Published var errorMessage: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    let store: MacProjectStore
    let player = AVPlayer()

    private var undoStack: [Project] = []
    private var redoStack: [Project] = []
    private var rebuildTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var tornDown = false

    init(project: Project, store: MacProjectStore) {
        self.project = project
        self.store = store
        setupPlayer()
        scheduleRebuild(delay: 0)
    }

    // MARK: Dérivés

    var layout: TimelineLayout { TimelineLayout(clips: project.clips) }
    var duration: Double { layout.total }
    var mediaDir: URL { store.mediaDirectory(for: project.id) }

    func mediaURL(_ fileName: String) -> URL { mediaDir.appendingPathComponent(fileName) }
    func clip(_ id: UUID) -> VideoClip? { project.clips.first { $0.id == id } }
    func clipIndex(_ id: UUID) -> Int? { project.clips.firstIndex { $0.id == id } }
    func audio(_ id: UUID) -> AudioClip? { project.audio.first { $0.id == id } }

    var selectedClipID: UUID? {
        if case .clip(let id) = selection { return id }
        return nil
    }

    var selectedAudioID: UUID? {
        if case .audio(let id) = selection { return id }
        return nil
    }

    // MARK: Lecteur

    private func setupPlayer() {
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                let t = time.seconds
                self.currentTime = t
                if t >= self.duration - 0.03 {
                    self.pause()
                    self.currentTime = self.duration
                }
            }
        }
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard player.currentItem != nil else { return }
        if currentTime >= duration - 0.05 { seek(to: 0) }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(to time: Double) {
        let t = max(0, min(time, duration))
        currentTime = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func step(frames: Int) {
        pause()
        seek(to: currentTime + Double(frames) / 30.0)
    }

    func teardown() {
        guard !tornDown else { return }
        tornDown = true
        pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        rebuildTask?.cancel()
        saveTask?.cancel()
        store.save(project)
        player.replaceCurrentItem(with: nil)
    }

    // MARK: Composition

    private func scheduleRebuild(delay: Double = 0.12) {
        rebuildTask?.cancel()
        let snapshot = project
        let dir = mediaDir
        rebuildTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            do {
                let built = try await CompositionBuilder.build(project: snapshot,
                                                               mediaDirectory: dir,
                                                               renderSize: snapshot.aspect.renderSize(shortSide: 720),
                                                               fps: 30)
                guard !Task.isCancelled, let self else { return }
                self.install(built)
            } catch {
                guard !Task.isCancelled else { return }
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    private func install(_ built: BuiltComposition?) {
        let wasPlaying = isPlaying
        guard let built else {
            pause()
            player.replaceCurrentItem(with: nil)
            currentTime = 0
            return
        }
        let item = AVPlayerItem(asset: built.composition)
        item.videoComposition = built.videoComposition
        item.audioMix = built.audioMix
        item.audioTimePitchAlgorithm = .spectral
        player.replaceCurrentItem(with: item)
        seek(to: min(currentTime, duration))
        if wasPlaying { player.play() }
    }

    // MARK: Annuler / rétablir

    func checkpoint() {
        if undoStack.last != project {
            undoStack.append(project)
            if undoStack.count > 80 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        refreshUndoFlags()
    }

    func undo() {
        while let previous = undoStack.popLast() {
            if previous != project {
                redoStack.append(project)
                project = previous
                validateSelection()
                didChange()
                break
            }
        }
        refreshUndoFlags()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        project = next
        validateSelection()
        didChange()
        refreshUndoFlags()
    }

    private func refreshUndoFlags() {
        canUndo = undoStack.contains { $0 != project }
        canRedo = !redoStack.isEmpty
    }

    func perform(_ change: (inout Project) -> Void) {
        checkpoint()
        change(&project)
        didChange()
    }

    func update(_ change: (inout Project) -> Void) {
        change(&project)
        didChange()
    }

    func updateClip(_ id: UUID, _ change: (inout VideoClip) -> Void) {
        guard let i = clipIndex(id) else { return }
        update { change(&$0.clips[i]) }
    }

    func updateAudio(_ id: UUID, _ change: (inout AudioClip) -> Void) {
        guard let i = project.audio.firstIndex(where: { $0.id == id }) else { return }
        update { change(&$0.audio[i]) }
    }

    func applyToAllClips(_ change: (inout VideoClip) -> Void) {
        perform { p in
            for i in p.clips.indices { change(&p.clips[i]) }
        }
    }

    private func didChange() {
        project.updatedAt = Date()
        scheduleRebuild()
        scheduleSave()
        refreshUndoFlags()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, let self else { return }
            self.store.save(self.project)
        }
    }

    private func validateSelection() {
        switch selection {
        case .clip(let id): if clip(id) == nil { selection = nil }
        case .audio(let id): if audio(id) == nil { selection = nil }
        case nil: break
        }
    }

    // MARK: Import

    func importFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        pause()
        isImporting = true
        defer { isImporting = false }
        do {
            let start = currentTime >= duration - 0.2 ? 0 : currentTime
            let result = try await MacMediaImporter.importFiles(urls, into: mediaDir, audioStart: start)
            insert(result)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        pause()
        isImporting = true
        defer { isImporting = false }
        do {
            let clips = try await MacMediaImporter.importPhotosItems(items, into: mediaDir)
            insert(ImportResult(clips: clips, audio: []))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func insert(_ result: ImportResult) {
        guard !result.clips.isEmpty || !result.audio.isEmpty else { return }
        let insertAt: Int
        if let id = selectedClipID, let i = clipIndex(id) {
            insertAt = i + 1
        } else {
            insertAt = project.clips.count
        }
        perform { p in
            p.clips.insert(contentsOf: result.clips, at: insertAt)
        }
        // La musique est coupée à la longueur de la vidéo (calculée après l'ajout des clips).
        if !result.audio.isEmpty {
            let total = duration
            update { p in
                for var a in result.audio {
                    if total > 0 {
                        a.trimEnd = min(a.sourceDuration, max(0.5, total - a.startTime))
                    }
                    p.audio.append(a)
                }
            }
        }
        if let first = result.clips.first {
            selection = .clip(first.id)
        } else if let a = result.audio.first {
            selection = .audio(a.id)
        }
    }

    // MARK: Montage

    func select(_ s: EditorSelection?) {
        selection = (selection == s) ? nil : s
    }

    func splitAtPlayhead() {
        let t = currentTime
        if let id = selectedAudioID, let i = project.audio.firstIndex(where: { $0.id == id }) {
            let a = project.audio[i]
            let local = t - a.startTime
            guard local > 0.1, local < a.length - 0.1 else { return }
            var first = a
            var second = a
            second.id = UUID()
            first.trimEnd = a.trimStart + local
            first.fadeOut = 0
            second.trimStart = a.trimStart + local
            second.startTime = t
            second.fadeIn = 0
            perform { p in
                p.audio[i] = first
                p.audio.insert(second, at: i + 1)
            }
            selection = .audio(second.id)
            return
        }

        let lay = layout
        guard let i = lay.clipIndex(at: t) else { return }
        let c = project.clips[i]
        let local = t - lay.starts[i]
        guard local > 0.1, local < c.duration - 0.1 else { return }
        let splitSource = c.trimStart + local * c.speed
        var first = c
        var second = c
        second.id = UUID()
        first.trimEnd = splitSource
        first.transitionOut = Transition()
        second.trimStart = splitSource
        perform { p in
            p.clips[i] = first
            p.clips.insert(second, at: i + 1)
        }
        selection = .clip(second.id)
    }

    func deleteSelection() {
        switch selection {
        case .clip(let id): perform { $0.clips.removeAll { $0.id == id } }
        case .audio(let id): perform { $0.audio.removeAll { $0.id == id } }
        case nil: return
        }
        selection = nil
        if currentTime > duration { seek(to: duration) }
    }

    func duplicateSelection() {
        switch selection {
        case .clip(let id):
            guard let i = clipIndex(id) else { return }
            var copy = project.clips[i]
            copy.id = UUID()
            perform { $0.clips.insert(copy, at: i + 1) }
            selection = .clip(copy.id)
        case .audio(let id):
            guard let i = project.audio.firstIndex(where: { $0.id == id }) else { return }
            var copy = project.audio[i]
            copy.id = UUID()
            copy.startTime = project.audio[i].startTime + project.audio[i].length
            perform { $0.audio.insert(copy, at: i + 1) }
            selection = .audio(copy.id)
        case nil:
            return
        }
    }

    func moveSelectedClip(by offset: Int) {
        guard let id = selectedClipID, let i = clipIndex(id) else { return }
        let j = i + offset
        guard project.clips.indices.contains(j) else { return }
        perform { $0.clips.swapAt(i, j) }
        seek(to: layout.starts[j])
    }

    func setTransition(at index: Int, _ change: (inout Transition) -> Void) {
        guard project.clips.indices.contains(index) else { return }
        update { change(&$0.clips[index].transitionOut) }
    }

    func applyTransitionToAll(_ transition: Transition) {
        perform { p in
            for i in p.clips.indices where i < p.clips.count - 1 {
                p.clips[i].transitionOut = transition
            }
        }
    }

    func previewTransition(at index: Int) {
        let lay = layout
        guard index + 1 < lay.starts.count else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self else { return }
            self.seek(to: max(0, lay.starts[index + 1] - 0.6))
            self.play()
        }
    }

    func snapAudioToPlayhead() {
        guard let id = selectedAudioID, let i = project.audio.firstIndex(where: { $0.id == id }) else { return }
        let t = currentTime
        perform { $0.audio[i].startTime = t }
    }

    func setAspect(_ aspect: AspectRatio) {
        guard aspect != project.aspect else { return }
        perform { $0.aspect = aspect }
    }

    func setBackground(_ bg: CanvasBackground) {
        guard bg != project.background else { return }
        perform { $0.background = bg }
    }

    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != project.name else { return }
        perform { $0.name = trimmed }
    }
}
