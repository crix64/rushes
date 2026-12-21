// Rushes/Editor/ClipSheets.swift
// Feuilles d'outils d'un clip vidéo : vitesse, volume, filtres, réglages, cadrage, rognage.
// Chaque feuille crée un point d'annulation à l'ouverture, puis modifie le clip en direct.

import SwiftUI
import CoreImage

// MARK: - Vitesse

struct SpeedSheet: View {
    let vm: EditorViewModel
    let clipID: UUID
    private let presets: [Double] = [0.25, 0.5, 1, 1.5, 2, 3, 4]

    var body: some View {
        SheetContainer(title: "Vitesse") {
            if let clip = vm.clip(clipID) {
                HStack {
                    Text(String(format: "%.2f×", clip.speed)).font(.title2.weight(.bold).monospacedDigit())
                    Spacer()
                    Text("Durée : \(formatTime(clip.duration, tenths: true))")
                        .foregroundStyle(Theme.textSecondary)
                }
                Slider(value: Binding(
                    get: { log2(clip.speed) },
                    set: { v in
                        let s = (pow(2, v) * 20).rounded() / 20
                        vm.updateClip(clipID) { $0.speed = min(4, max(0.25, s)) }
                    }
                ), in: -2...2)
                .tint(Theme.accent)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { s in
                            ChoiceChip(title: s == 1 ? "Normal" : String(format: "%g×", s),
                                       selected: abs(clip.speed - s) < 0.01) {
                                vm.updateClip(clipID) { $0.speed = s }
                            }
                        }
                    }
                }
                Text("Le son garde sa hauteur naturelle.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .onAppear { vm.checkpoint() }
    }
}

// MARK: - Volume

struct VolumeSheet: View {
    let vm: EditorViewModel
    let clipID: UUID

    var body: some View {
        SheetContainer(title: "Volume du clip") {
            if let clip = vm.clip(clipID) {
                HStack {
                    Text("\(Int(clip.volume * 100)) %").font(.title2.weight(.bold).monospacedDigit())
                    Spacer()
                    ChoiceChip(title: clip.volume == 0 ? "Remettre le son" : "Couper le son",
                               selected: clip.volume == 0) {
                        vm.updateClip(clipID) { $0.volume = $0.volume == 0 ? 1 : 0 }
                    }
                }
                Slider(value: Binding(
                    get: { Double(clip.volume) },
                    set: { v in vm.updateClip(clipID) { $0.volume = Float(v) } }
                ), in: 0...1)
                .tint(Theme.accent)
                Button("Appliquer à tous les clips") {
                    let v = clip.volume
                    vm.applyToAllClips { $0.volume = v }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .onAppear { vm.checkpoint() }
    }
}

// MARK: - Filtres

struct FilterSheet: View {
    let vm: EditorViewModel
    let clipID: UUID
    @State private var previews: [FilterPreset: UIImage] = [:]

    var body: some View {
        SheetContainer(title: "Filtres") {
            if let clip = vm.clip(clipID) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(FilterPreset.allCases) { preset in
                            Button {
                                vm.updateClip(clipID) { $0.filter = preset }
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Theme.surface2
                                        if let img = previews[preset] {
                                            Image(uiImage: img).resizable().scaledToFill()
                                        }
                                    }
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10)
                                            .strokeBorder(clip.filter == preset ? Theme.accent : .clear, lineWidth: 2.5)
                                    }
                                    Text(preset.label)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(clip.filter == preset ? Theme.accent : .white)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Button("Appliquer à tous les clips") {
                    let f = clip.filter
                    vm.applyToAllClips { $0.filter = f }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .onAppear { vm.checkpoint() }
        .task { await loadPreviews() }
    }

    private func loadPreviews() async {
        guard let clip = vm.clip(clipID),
              let base = await ThumbnailProvider.shared.thumbnail(url: vm.mediaURL(clip.fileName),
                                                                  time: clip.trimStart + min(0.5, clip.sourceRange / 2),
                                                                  maxSize: 160),
              let ci = CIImage(image: base) else { return }
        var result: [FilterPreset: UIImage] = [:]
        for preset in FilterPreset.allCases {
            let out = FrameRenderer.applyLook(ci, filter: preset, adjust: Adjustments())
            if let cg = FrameRenderer.thumbContext.createCGImage(out, from: out.extent) {
                result[preset] = UIImage(cgImage: cg)
            }
        }
        previews = result
    }
}

// MARK: - Réglages

struct AdjustSheet: View {
    let vm: EditorViewModel
    let clipID: UUID

    var body: some View {
        SheetContainer(title: "Réglages") {
            if let clip = vm.clip(clipID) {
                adjustRow("Luminosité", "sun.max", value: clip.adjust.brightness, range: -0.5...0.5) { v in
                    vm.updateClip(clipID) { $0.adjust.brightness = v }
                }
                adjustRow("Contraste", "circle.righthalf.filled", value: clip.adjust.contrast, range: 0.5...1.5) { v in
                    vm.updateClip(clipID) { $0.adjust.contrast = v }
                }
                adjustRow("Saturation", "drop", value: clip.adjust.saturation, range: 0...2) { v in
                    vm.updateClip(clipID) { $0.adjust.saturation = v }
                }
                adjustRow("Température", "thermometer.medium", value: clip.adjust.warmth, range: -1...1) { v in
                    vm.updateClip(clipID) { $0.adjust.warmth = v }
                }
                HStack {
                    Button("Réinitialiser") {
                        vm.updateClip(clipID) { $0.adjust = Adjustments() }
                    }
                    .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Appliquer à tous les clips") {
                        let a = clip.adjust
                        vm.applyToAllClips { $0.adjust = a }
                    }
                    .foregroundStyle(Theme.accent)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .onAppear { vm.checkpoint() }
    }

    private func adjustRow(_ title: String,
                           _ icon: String,
                           value: Double,
                           range: ClosedRange<Double>,
                           set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22)
            Text(title).font(.subheadline).frame(width: 96, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: range)
                .tint(Theme.accent)
        }
    }
}

// MARK: - Cadrage

struct FramingSheet: View {
    let vm: EditorViewModel
    let clipID: UUID

    var body: some View {
        SheetContainer(title: "Cadrage") {
            if let clip = vm.clip(clipID) {
                HStack(spacing: 12) {
                    ForEach(FitMode.allCases) { mode in
                        Button {
                            vm.updateClip(clipID) { $0.fit = mode }
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: mode.symbol).font(.title)
                                Text(mode.label).font(.subheadline.weight(.semibold))
                                Text(mode == .fit ? "Toute l'image visible" : "Remplit le cadre, bords coupés")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface2))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(clip.fit == mode ? Theme.accent : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Appliquer à tous les clips") {
                    let f = clip.fit
                    vm.applyToAllClips { $0.fit = f }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .onAppear { vm.checkpoint() }
    }
}

// MARK: - Rognage / durée

struct TrimSheet: View {
    let vm: EditorViewModel
    let clipID: UUID

    var body: some View {
        SheetContainer(title: (vm.clip(clipID)?.isPhoto ?? false) ? "Durée de la photo" : "Rogner") {
            if let clip = vm.clip(clipID) {
                if clip.isPhoto {
                    Text("\(String(format: "%.1f", clip.sourceRange)) s")
                        .font(.title2.weight(.bold).monospacedDigit())
                    Slider(value: Binding(
                        get: { clip.sourceRange },
                        set: { v in vm.updateClip(clipID) { $0.trimEnd = $0.trimStart + (v * 10).rounded() / 10 } }
                    ), in: 0.5...max(0.6, clip.sourceDuration - clip.trimStart))
                    .tint(Theme.accent)
                } else {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Début").font(.caption).foregroundStyle(Theme.textSecondary)
                            Text(formatTime(clip.trimStart, tenths: true)).font(.headline.monospacedDigit())
                        }
                        Spacer()
                        VStack {
                            Text("Durée").font(.caption).foregroundStyle(Theme.textSecondary)
                            Text(formatTime(clip.sourceRange, tenths: true)).font(.headline.monospacedDigit())
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("Fin").font(.caption).foregroundStyle(Theme.textSecondary)
                            Text(formatTime(clip.trimEnd, tenths: true)).font(.headline.monospacedDigit())
                        }
                    }
                    RangeSlider(
                        lower: Binding(get: { clip.trimStart },
                                       set: { v in vm.updateClip(clipID) { $0.trimStart = v } }),
                        upper: Binding(get: { clip.trimEnd },
                                       set: { v in vm.updateClip(clipID) { $0.trimEnd = v } }),
                        bounds: 0...clip.sourceDuration,
                        minGap: 0.2,
                        onEditingChanged: { isLower in previewEdge(isLower) }
                    )
                    Text("Glisse les poignées pour garder seulement le passage voulu.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .onAppear {
            vm.checkpoint()
            vm.pause()
        }
    }

    /// Place la tête de lecture sur le bord modifié pour voir l'image exacte.
    private func previewEdge(_ isLower: Bool) {
        guard let i = vm.clipIndex(clipID) else { return }
        let lay = vm.layout
        let t = isLower ? lay.starts[i] : lay.starts[i] + lay.durations[i] - 0.05
        vm.seek(to: t)
    }
}
