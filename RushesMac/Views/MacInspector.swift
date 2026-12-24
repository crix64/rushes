// RushesMac/Views/MacInspector.swift
// Panneau de droite : réglages du clip, de la musique ou du projet selon la sélection.
// Chaque geste (début d'un curseur, clic) crée un point d'annulation.

import SwiftUI

struct MacInspector: View {
    @ObservedObject var model: MacEditorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let id = model.selectedClipID, let clip = model.clip(id) {
                    ClipInspector(model: model, clip: clip)
                } else if let id = model.selectedAudioID, let audio = model.audio(id) {
                    AudioInspector(model: model, audio: audio)
                } else {
                    ProjectInspector(model: model)
                }
            }
            .padding(12)
        }
        .background(Theme.surface)
    }
}

// MARK: - Clip

private struct ClipInspector: View {
    @ObservedObject var model: MacEditorModel
    let clip: VideoClip

    private let speeds: [Double] = [0.25, 0.5, 1, 1.5, 2, 3, 4]

    var body: some View {
        HStack {
            Image(systemName: clip.isPhoto ? "photo" : "film")
            Text(clip.isPhoto ? "Photo" : "Clip vidéo").font(.system(size: 14, weight: .bold))
            Spacer()
            Text(formatTime(clip.duration, tenths: true))
                .font(.system(size: 12).monospacedDigit())
                .foregroundColor(Theme.textSecondary)
        }

        // Rognage / durée
        InspectorSection(title: clip.isPhoto ? "Durée" : "Rognage") {
            if clip.isPhoto {
                SliderRow(title: "Durée",
                          value: Binding(get: { clip.sourceRange },
                                         set: { v in model.updateClip(clip.id) { $0.trimEnd = $0.trimStart + (v * 10).rounded() / 10 } }),
                          range: 0.5...max(0.6, clip.sourceDuration - clip.trimStart),
                          label: String(format: "%.1f s", clip.sourceRange),
                          onBegin: model.checkpoint)
            } else {
                HStack {
                    Text("Début \(formatTime(clip.trimStart, tenths: true))")
                    Spacer()
                    Text("Fin \(formatTime(clip.trimEnd, tenths: true))")
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(Theme.textSecondary)
                RangeSlider(
                    lower: Binding(get: { clip.trimStart }, set: { v in model.updateClip(clip.id) { $0.trimStart = v } }),
                    upper: Binding(get: { clip.trimEnd }, set: { v in model.updateClip(clip.id) { $0.trimEnd = v } }),
                    bounds: 0...clip.sourceDuration,
                    minGap: 0.2,
                    onBegin: {
                        model.checkpoint()
                        model.pause()
                    },
                    onChange: { isLower in previewEdge(isLower) }
                )
            }
        }

        if !clip.isPhoto {
            InspectorSection(title: "Vitesse") {
                SliderRow(title: "Vitesse",
                          value: Binding(get: { log2(clip.speed) },
                                         set: { v in
                                             let s = (pow(2, v) * 20).rounded() / 20
                                             model.updateClip(clip.id) { $0.speed = min(4, max(0.25, s)) }
                                         }),
                          range: -2...2,
                          label: String(format: "%.2f×", clip.speed),
                          onBegin: model.checkpoint)
                HStack(spacing: 4) {
                    ForEach(speeds, id: \.self) { s in
                        ChoiceChip(title: String(format: "%g×", s), selected: abs(clip.speed - s) < 0.01) {
                            model.checkpoint()
                            model.updateClip(clip.id) { $0.speed = s }
                        }
                    }
                }
            }

            InspectorSection(title: "Son") {
                SliderRow(title: "Volume",
                          value: Binding(get: { Double(clip.volume) },
                                         set: { v in model.updateClip(clip.id) { $0.volume = Float(v) } }),
                          range: 0...1,
                          label: "\(Int(clip.volume * 100)) %",
                          onBegin: model.checkpoint)
                HStack {
                    Button(clip.volume == 0 ? "Remettre le son" : "Couper le son") {
                        model.checkpoint()
                        model.updateClip(clip.id) { $0.volume = $0.volume == 0 ? 1 : 0 }
                    }
                    Spacer()
                    Button("À tous les clips") {
                        let v = clip.volume
                        model.applyToAllClips { $0.volume = v }
                    }
                }
                .controlSize(.small)
            }
        }

        InspectorSection(title: "Filtre") {
            FilterGrid(model: model, clip: clip)
            Button("Appliquer à tous les clips") {
                let f = clip.filter
                model.applyToAllClips { $0.filter = f }
            }
            .controlSize(.small)
        }

        InspectorSection(title: "Réglages") {
            adjustRow("Luminosité", value: clip.adjust.brightness, range: -0.5...0.5) { v in
                model.updateClip(clip.id) { $0.adjust.brightness = v }
            }
            adjustRow("Contraste", value: clip.adjust.contrast, range: 0.5...1.5) { v in
                model.updateClip(clip.id) { $0.adjust.contrast = v }
            }
            adjustRow("Saturation", value: clip.adjust.saturation, range: 0...2) { v in
                model.updateClip(clip.id) { $0.adjust.saturation = v }
            }
            adjustRow("Température", value: clip.adjust.warmth, range: -1...1) { v in
                model.updateClip(clip.id) { $0.adjust.warmth = v }
            }
            HStack {
                Button("Réinitialiser") {
                    model.checkpoint()
                    model.updateClip(clip.id) { $0.adjust = Adjustments() }
                }
                Spacer()
                Button("À tous les clips") {
                    let a = clip.adjust
                    model.applyToAllClips { $0.adjust = a }
                }
            }
            .controlSize(.small)
        }

        InspectorSection(title: "Cadrage") {
            Picker("Cadrage", selection: Binding(get: { clip.fit },
                                                 set: { f in
                                                     model.checkpoint()
                                                     model.updateClip(clip.id) { $0.fit = f }
                                                 })) {
                ForEach(FitMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }

        if let index = model.clipIndex(clip.id), index < model.project.clips.count - 1 {
            TransitionSection(model: model, index: index)
        }

        HStack {
            Button { model.duplicateSelection() } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
            Spacer()
            Button(role: .destructive) { model.deleteSelection() } label: { Label("Supprimer", systemImage: "trash") }
        }
        .controlSize(.small)
    }

    private func adjustRow(_ title: String,
                           value: Double,
                           range: ClosedRange<Double>,
                           set: @escaping (Double) -> Void) -> some View {
        SliderRow(title: title,
                  value: Binding(get: { value }, set: set),
                  range: range,
                  label: String(format: "%.2f", value),
                  onBegin: model.checkpoint)
    }

    private func previewEdge(_ isLower: Bool) {
        guard let i = model.clipIndex(clip.id) else { return }
        let lay = model.layout
        let t = isLower ? lay.starts[i] : lay.starts[i] + lay.durations[i] - 0.05
        model.seek(to: t)
    }
}

private struct FilterGrid: View {
    @ObservedObject var model: MacEditorModel
    let clip: VideoClip
    @State private var previews: [FilterPreset: NSImage] = [:]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(FilterPreset.allCases) { preset in
                Button {
                    model.checkpoint()
                    model.updateClip(clip.id) { $0.filter = preset }
                } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            Theme.surface
                            if let img = previews[preset] {
                                Image(nsImage: img).resizable().scaledToFill()
                            }
                        }
                        .frame(height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(clip.filter == preset ? Theme.accent : .clear, lineWidth: 2)
                        }
                        Text(preset.label)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(clip.filter == preset ? Theme.accent : .white)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: clip.fileName) {
            guard let cg = await ThumbnailProvider.shared.cgThumbnail(url: model.mediaURL(clip.fileName),
                                                                       time: clip.trimStart + min(0.5, clip.sourceRange / 2),
                                                                       maxSize: 140) else { return }
            var result: [FilterPreset: NSImage] = [:]
            for preset in FilterPreset.allCases {
                result[preset] = ThumbnailProvider.shared.filtered(cg, preset: preset)
            }
            previews = result
        }
    }
}

private struct TransitionSection: View {
    @ObservedObject var model: MacEditorModel
    let index: Int

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        let t = model.project.clips[index].transitionOut
        InspectorSection(title: "Transition vers le clip suivant") {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(TransitionKind.allCases) { kind in
                    Button {
                        model.checkpoint()
                        model.setTransition(at: index) { $0.kind = kind }
                        if kind != .none { model.previewTransition(at: index) }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: kind.symbol).font(.system(size: 13))
                            Text(kind.label).font(.system(size: 10, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(t.kind == kind ? Theme.accent : .clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            SliderRow(title: "Durée",
                      value: Binding(get: { t.duration },
                                     set: { v in model.setTransition(at: index) { $0.duration = (v * 10).rounded() / 10 } }),
                      range: 0.2...1.5,
                      label: String(format: "%.1f s", t.duration),
                      onBegin: model.checkpoint)
                .disabled(t.kind == .none)
                .opacity(t.kind == .none ? 0.4 : 1)
            Button("Appliquer à toutes les jonctions") {
                model.applyTransitionToAll(t)
            }
            .controlSize(.small)
        }
    }
}

// MARK: - Musique

private struct AudioInspector: View {
    @ObservedObject var model: MacEditorModel
    let audio: AudioClip

    var body: some View {
        HStack {
            Image(systemName: "music.note")
            Text(audio.displayName).font(.system(size: 14, weight: .bold)).lineLimit(1)
            Spacer()
        }

        InspectorSection(title: "Volume et fondus") {
            SliderRow(title: "Volume",
                      value: Binding(get: { Double(audio.volume) },
                                     set: { v in model.updateAudio(audio.id) { $0.volume = Float(v) } }),
                      range: 0...1,
                      label: "\(Int(audio.volume * 100)) %",
                      tint: Theme.audio,
                      onBegin: model.checkpoint)
            SliderRow(title: "Fondu d'entrée",
                      value: Binding(get: { audio.fadeIn },
                                     set: { v in model.updateAudio(audio.id) { $0.fadeIn = (v * 10).rounded() / 10 } }),
                      range: 0...5,
                      label: String(format: "%.1f s", audio.fadeIn),
                      tint: Theme.audio,
                      onBegin: model.checkpoint)
            SliderRow(title: "Fondu de sortie",
                      value: Binding(get: { audio.fadeOut },
                                     set: { v in model.updateAudio(audio.id) { $0.fadeOut = (v * 10).rounded() / 10 } }),
                      range: 0...5,
                      label: String(format: "%.1f s", audio.fadeOut),
                      tint: Theme.audio,
                      onBegin: model.checkpoint)
        }

        InspectorSection(title: "Passage utilisé") {
            HStack {
                Text("\(formatTime(audio.trimStart, tenths: true)) → \(formatTime(audio.trimEnd, tenths: true))")
                Spacer()
                Text(formatTime(audio.length, tenths: true))
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundColor(Theme.textSecondary)
            RangeSlider(
                lower: Binding(get: { audio.trimStart }, set: { v in model.updateAudio(audio.id) { $0.trimStart = v } }),
                upper: Binding(get: { audio.trimEnd }, set: { v in model.updateAudio(audio.id) { $0.trimEnd = v } }),
                bounds: 0...audio.sourceDuration,
                minGap: 0.5,
                tint: Theme.audio,
                onBegin: model.checkpoint
            )
        }

        InspectorSection(title: "Position dans la vidéo") {
            SliderRow(title: "Commence à",
                      value: Binding(get: { audio.startTime },
                                     set: { v in model.updateAudio(audio.id) { $0.startTime = (v * 10).rounded() / 10 } }),
                      range: 0...max(0.1, model.duration - 0.1),
                      label: formatTime(audio.startTime, tenths: true),
                      tint: Theme.audio,
                      onBegin: model.checkpoint)
            Button("Caler sur la tête de lecture") { model.snapAudioToPlayhead() }
                .controlSize(.small)
        }

        HStack {
            Button { model.duplicateSelection() } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
            Spacer()
            Button(role: .destructive) { model.deleteSelection() } label: { Label("Supprimer", systemImage: "trash") }
        }
        .controlSize(.small)
    }
}

// MARK: - Projet

private struct ProjectInspector: View {
    @ObservedObject var model: MacEditorModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        HStack {
            Image(systemName: "film.stack")
            Text("Projet").font(.system(size: 14, weight: .bold))
            Spacer()
            Text("\(model.project.clips.count) clip(s) · \(formatTime(model.duration))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(Theme.textSecondary)
        }

        InspectorSection(title: "Format") {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(AspectRatio.allCases) { aspect in
                    Button {
                        model.setAspect(aspect)
                    } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(Color.white, lineWidth: 1.5)
                                .aspectRatio(aspect.ratio, contentMode: .fit)
                                .frame(width: 26, height: 26)
                            Text(aspect.label).font(.system(size: 11, weight: .bold))
                            Text(aspect.usage)
                                .font(.system(size: 8))
                                .foregroundColor(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(model.project.aspect == aspect ? Theme.accent : .clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        InspectorSection(title: "Fond") {
            Picker("Fond", selection: Binding(get: { model.project.background },
                                              set: { model.setBackground($0) })) {
                ForEach(CanvasBackground.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("Visible quand un clip en mode « Ajuster » ne remplit pas le cadre.")
                .font(.system(size: 10))
                .foregroundColor(Theme.textSecondary)
        }

        InspectorSection(title: "Raccourcis") {
            VStack(alignment: .leading, spacing: 4) {
                shortcut("Espace", "Lecture / pause")
                shortcut("← →", "Image précédente / suivante")
                shortcut("⌘B", "Diviser à la tête de lecture")
                shortcut("⌘D", "Dupliquer")
                shortcut("⌘⌫", "Supprimer la sélection")
                shortcut("⌘Z / ⇧⌘Z", "Annuler / rétablir")
                shortcut("⌘I", "Importer des fichiers")
                shortcut("⌘E", "Exporter")
                shortcut("⌘+ / ⌘−", "Zoom de la timeline")
            }
            .font(.system(size: 11))
        }
    }

    private func shortcut(_ keys: String, _ action: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11, weight: .semibold).monospaced())
                .frame(width: 84, alignment: .leading)
            Text(action).foregroundColor(Theme.textSecondary)
        }
    }
}
