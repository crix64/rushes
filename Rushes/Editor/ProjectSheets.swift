// Rushes/Editor/ProjectSheets.swift
// Feuilles liées au projet ou à l'audio : transition, format, fond, musique, export.

import SwiftUI

// MARK: - Transition

struct TransitionSheet: View {
    let vm: EditorViewModel
    let index: Int
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        SheetContainer(title: "Transition") {
            if vm.project.clips.indices.contains(index) {
                let t = vm.project.clips[index].transitionOut
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(TransitionKind.allCases) { kind in
                        Button {
                            vm.setTransition(at: index) { $0.kind = kind }
                            if kind != .none { vm.previewTransition(at: index) }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: kind.symbol).font(.title3)
                                Text(kind.label).font(.caption.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface2))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(t.kind == kind ? Theme.accent : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Text("Durée").font(.subheadline)
                    Slider(value: Binding(
                        get: { t.duration },
                        set: { v in vm.setTransition(at: index) { $0.duration = (v * 10).rounded() / 10 } }
                    ), in: 0.2...1.5)
                    .tint(Theme.accent)
                    .disabled(t.kind == .none)
                    Text(String(format: "%.1f s", t.duration))
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 44)
                }
                .opacity(t.kind == .none ? 0.4 : 1)
                Button("Appliquer à toutes les jonctions") {
                    vm.applyTransitionToAll(t)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .onAppear {
            vm.checkpoint()
            vm.selection = nil
        }
    }
}

// MARK: - Format

struct FormatSheet: View {
    let vm: EditorViewModel

    var body: some View {
        SheetContainer(title: "Format") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AspectRatio.allCases) { aspect in
                        Button {
                            vm.setAspect(aspect)
                        } label: {
                            VStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(.white, lineWidth: 2)
                                    .aspectRatio(aspect.ratio, contentMode: .fit)
                                    .frame(width: 44, height: 44)
                                Text(aspect.label).font(.subheadline.weight(.bold))
                                Text(aspect.usage)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 92, height: 128)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface2))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(vm.project.aspect == aspect ? Theme.accent : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Fond

struct BackgroundSheet: View {
    let vm: EditorViewModel

    var body: some View {
        SheetContainer(title: "Fond") {
            HStack(spacing: 12) {
                ForEach(CanvasBackground.allCases) { bg in
                    Button {
                        vm.setBackground(bg)
                    } label: {
                        VStack(spacing: 8) {
                            swatch(bg)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            Text(bg.label).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface2))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(vm.project.background == bg ? Theme.accent : .clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Visible quand un clip est en mode « Ajuster » et ne remplit pas le cadre.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder
    private func swatch(_ bg: CanvasBackground) -> some View {
        switch bg {
        case .black: Color.black.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
        case .white: Color.white
        case .blur: Theme.gradient.blur(radius: 6)
        }
    }
}

// MARK: - Musique : volume et fondus

struct AudioVolumeSheet: View {
    let vm: EditorViewModel
    let audioID: UUID

    var body: some View {
        SheetContainer(title: "Volume de la musique") {
            if let a = vm.audio(audioID) {
                row("Volume", value: Double(a.volume), range: 0...1, label: "\(Int(a.volume * 100)) %") { v in
                    vm.updateAudio(audioID) { $0.volume = Float(v) }
                }
                row("Fondu d'entrée", value: a.fadeIn, range: 0...5, label: String(format: "%.1f s", a.fadeIn)) { v in
                    vm.updateAudio(audioID) { $0.fadeIn = (v * 10).rounded() / 10 }
                }
                row("Fondu de sortie", value: a.fadeOut, range: 0...5, label: String(format: "%.1f s", a.fadeOut)) { v in
                    vm.updateAudio(audioID) { $0.fadeOut = (v * 10).rounded() / 10 }
                }
            }
        }
        .onAppear { vm.checkpoint() }
    }

    private func row(_ title: String,
                     value: Double,
                     range: ClosedRange<Double>,
                     label: String,
                     set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(label).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textSecondary)
            }
            Slider(value: Binding(get: { value }, set: set), in: range).tint(Theme.audio)
        }
    }
}

// MARK: - Musique : rognage et position

struct AudioTrimSheet: View {
    let vm: EditorViewModel
    let audioID: UUID

    var body: some View {
        SheetContainer(title: "Rogner la musique") {
            if let a = vm.audio(audioID) {
                HStack {
                    Text("Passage : \(formatTime(a.trimStart, tenths: true)) → \(formatTime(a.trimEnd, tenths: true))")
                    Spacer()
                    Text(formatTime(a.length, tenths: true)).foregroundStyle(Theme.textSecondary)
                }
                .font(.subheadline.monospacedDigit())
                RangeSlider(
                    lower: Binding(get: { a.trimStart }, set: { v in vm.updateAudio(audioID) { $0.trimStart = v } }),
                    upper: Binding(get: { a.trimEnd }, set: { v in vm.updateAudio(audioID) { $0.trimEnd = v } }),
                    bounds: 0...a.sourceDuration,
                    minGap: 0.5
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text("Commence à \(formatTime(a.startTime, tenths: true)) dans la vidéo")
                        .font(.subheadline.monospacedDigit())
                    Slider(value: Binding(
                        get: { a.startTime },
                        set: { v in vm.updateAudio(audioID) { $0.startTime = (v * 10).rounded() / 10 } }
                    ), in: 0...max(0.1, vm.duration - 0.1))
                    .tint(Theme.audio)
                }
            }
        }
        .onAppear {
            vm.checkpoint()
            vm.pause()
        }
    }
}

// MARK: - Export

struct ExportSheet: View {
    let vm: EditorViewModel

    @State private var resolution: ExportResolution = .p1080
    @State private var fps = 30
    @State private var hevc = false
    @State private var state: ExportState = .idle

    enum ExportState: Equatable {
        case idle
        case exporting(Double)
        case done(URL, saved: Bool)
        case failed(String)
    }

    private var isExporting: Bool {
        if case .exporting = state { return true }
        return false
    }

    var body: some View {
        SheetContainer(title: "Exporter") {
            switch state {
            case .idle, .failed:
                settings
            case .exporting(let p):
                VStack(spacing: 14) {
                    ProgressView(value: p).tint(Theme.accent)
                    Text("Export en cours… \(Int(p * 100)) %")
                        .font(.subheadline.monospacedDigit())
                    Text("Garde Rushes ouvert jusqu'à la fin.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.top, 20)
            case .done(let url, let saved):
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.accent)
                    Text(saved ? "Vidéo enregistrée dans Photos" : "Vidéo prête (non enregistrée dans Photos)")
                        .font(.headline)
                    ShareLink(item: url) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Theme.gradient))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            }
        }
        .interactiveDismissDisabled(isExporting)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            if case .failed(let message) = state {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.accent)
            }
            Text("Résolution").font(.subheadline.weight(.semibold))
            Picker("Résolution", selection: $resolution) {
                ForEach(ExportResolution.allCases) { r in Text(r.label).tag(r) }
            }
            .pickerStyle(.segmented)

            Text("Images par seconde").font(.subheadline.weight(.semibold))
            Picker("Images par seconde", selection: $fps) {
                Text("30").tag(30)
                Text("60").tag(60)
            }
            .pickerStyle(.segmented)

            Toggle("HEVC (fichier plus léger)", isOn: $hevc)
                .tint(Theme.accent)
                .font(.subheadline)

            let size = vm.project.aspect.renderSize(shortSide: CGFloat(resolution.rawValue))
            Text("\(Int(size.width)) × \(Int(size.height)) · \(formatTime(vm.duration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)

            Button(action: start) {
                Text("Exporter la vidéo")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Capsule().fill(Theme.gradient))
            }
            .buttonStyle(.plain)
        }
    }

    private func start() {
        vm.pause()
        state = .exporting(0)
        let project = vm.project
        let dir = vm.mediaDir
        let res = resolution
        let rate = fps
        let useHEVC = hevc
        Task { @MainActor in
            do {
                let url = try await Exporter.export(project: project,
                                                    mediaDirectory: dir,
                                                    resolution: res,
                                                    fps: rate,
                                                    hevc: useHEVC) { p in
                    Task { @MainActor in
                        if case .exporting = state { state = .exporting(p) }
                    }
                }
                var saved = false
                do {
                    try await Exporter.saveToPhotos(url)
                    saved = true
                } catch {
                    saved = false
                }
                state = .done(url, saved: saved)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
