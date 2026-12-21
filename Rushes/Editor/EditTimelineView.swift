// Rushes/Editor/EditTimelineView.swift
// Timeline à tête de lecture centrale : on fait défiler les clips sous la ligne blanche.
// Pincer pour zoomer, toucher un clip pour le sélectionner, toucher la jonction pour la transition.

import SwiftUI

struct EditTimelineView: View {
    @Bindable var vm: EditorViewModel
    var onTransitionTap: (Int) -> Void
    var onAddMedia: () -> Void
    var onAddAudio: () -> Void

    @State private var pps: Double = 60          // points par seconde
    @State private var basePps: Double = 60
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    @State private var phase: ScrollPhase = .idle

    private let trackHeight: CGFloat = 52
    private let audioHeight: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            let half = geo.size.width / 2
            let layout = vm.layout
            let contentWidth = max(CGFloat(layout.total * pps), 1)

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    RulerView(duration: layout.total, pps: pps)
                        .frame(width: contentWidth, height: 16)
                    videoLane(layout: layout, width: contentWidth)
                    audioLane(total: layout.total, width: contentWidth)
                }
                .padding(.horizontal, half)
                .padding(.vertical, 6)
            }
            .scrollPosition($scrollPosition)
            .onScrollPhaseChange { _, newPhase in
                phase = newPhase
                if newPhase == .interacting { vm.pause() }
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x
            } action: { _, x in
                guard phase == .interacting || phase == .decelerating else { return }
                vm.seek(to: max(0, min(Double(x) / pps, layout.total)))
            }
            .onChange(of: vm.currentTime) { _, t in
                if phase == .idle {
                    scrollPosition.scrollTo(x: CGFloat(t * pps))
                }
            }
            .onAppear {
                scrollPosition.scrollTo(x: CGFloat(vm.currentTime * pps))
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        pps = min(300, max(15, basePps * value.magnification))
                        scrollPosition.scrollTo(x: CGFloat(vm.currentTime * pps))
                    }
                    .onEnded { _ in basePps = pps }
            )
            .overlay {
                // Tête de lecture
                Rectangle()
                    .fill(.white)
                    .frame(width: 2)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .trailing) {
                Button(action: onAddMedia) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.white))
                        .shadow(color: .black.opacity(0.5), radius: 6)
                }
                .padding(.trailing, 12)
                .offset(y: -6)
            }
        }
    }

    // MARK: Pistes

    private func videoLane(layout: TimelineLayout, width: CGFloat) -> some View {
        let clips = vm.project.clips
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: trackHeight)
                .contentShape(Rectangle())
                .onTapGesture { vm.selection = nil }

            ForEach(Array(clips.enumerated()), id: \.element.id) { i, clip in
                let boxWidth = max(6, CGFloat((layout.boxEnd(i) - layout.starts[i]) * pps) - 2)
                ClipBlock(clip: clip,
                          url: vm.mediaURL(clip.fileName),
                          width: boxWidth,
                          height: trackHeight,
                          pps: pps,
                          selected: vm.selectedClipID == clip.id)
                    .offset(x: CGFloat(layout.starts[i] * pps))
                    .onTapGesture { vm.select(.clip(clip.id)) }
            }

            ForEach(0..<max(0, clips.count - 1), id: \.self) { i in
                TransitionMarker(kind: clips[i].transitionOut.kind)
                    .offset(x: CGFloat(layout.starts[i + 1] * pps) - 13,
                            y: trackHeight / 2 - 13)
                    .onTapGesture { onTransitionTap(i) }
            }
        }
        .frame(width: width, height: trackHeight, alignment: .topLeading)
    }

    private func audioLane(total: Double, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: audioHeight)

            if vm.project.audio.isEmpty {
                Button(action: onAddAudio) {
                    Label("Ajouter une musique", systemImage: "music.note")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(Theme.surface2))
                        .fixedSize()
                }
                .buttonStyle(.plain)
            }

            ForEach(vm.project.audio) { a in
                let visible = max(0.1, min(a.length, total - a.startTime))
                AudioBlock(clip: a,
                           width: max(6, CGFloat(visible * pps)),
                           height: audioHeight,
                           selected: vm.selectedAudioID == a.id)
                    .offset(x: CGFloat(a.startTime * pps))
                    .onTapGesture { vm.select(.audio(a.id)) }
            }
        }
        .frame(width: width, height: audioHeight, alignment: .topLeading)
    }
}

// MARK: - Éléments

struct RulerView: View {
    let duration: Double
    let pps: Double

    var body: some View {
        Canvas { ctx, size in
            let step: Double = pps >= 120 ? 0.5 : pps >= 60 ? 1 : pps >= 30 ? 2 : 5
            var t = 0.0
            var k = 0
            while t <= duration + 0.001 {
                let x = t * pps
                let major = k % 2 == 0
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height - (major ? 6 : 3)))
                path.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 1)
                if major {
                    ctx.draw(Text(formatTime(t)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.5)),
                             at: CGPoint(x: x + 3, y: 5),
                             anchor: .leading)
                }
                t += step
                k += 1
            }
        }
    }
}

struct ClipBlock: View {
    let clip: VideoClip
    let url: URL
    let width: CGFloat
    let height: CGFloat
    let pps: Double
    let selected: Bool

    var body: some View {
        let tile = height
        let count = max(1, Int(ceil(width / tile)))
        LazyHStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { k in
                let local = min((Double(k) + 0.5) * Double(tile) / pps, clip.duration)
                ThumbTile(url: url, time: clip.trimStart + local * clip.speed, size: tile)
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .topLeading) { badges }
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.15), lineWidth: selected ? 2.5 : 1)
        }
    }

    private var badges: some View {
        HStack(spacing: 3) {
            Text(String(format: "%.1fs", clip.duration))
            if clip.speed != 1 {
                Image(systemName: "speedometer")
            }
            if !clip.isPhoto && clip.volume == 0 {
                Image(systemName: "speaker.slash.fill")
            }
            if clip.filter != .none || !clip.adjust.isNeutral {
                Image(systemName: "camera.filters")
            }
        }
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule().fill(.black.opacity(0.55)))
        .padding(3)
        .frame(maxWidth: width, alignment: .leading)
        .clipped()
    }
}

struct ThumbTile: View {
    let url: URL
    let time: Double
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.surface2
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .task(id: "\(url.lastPathComponent)@\((time * 2).rounded())") {
            image = await ThumbnailProvider.shared.thumbnail(url: url, time: time, maxSize: 120)
        }
    }
}

struct TransitionMarker: View {
    let kind: TransitionKind

    var body: some View {
        Image(systemName: kind == .none ? "plus" : kind.symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(kind == .none ? .black : .white)
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(kind == .none ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.gradient))
            )
            .shadow(color: .black.opacity(0.5), radius: 3)
            .contentShape(Rectangle().inset(by: -8))
    }
}

struct AudioBlock: View {
    let clip: AudioClip
    let width: CGFloat
    let height: CGFloat
    let selected: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "music.note")
            Text(clip.displayName).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.black.opacity(0.75))
        .padding(.horizontal, 6)
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.audio))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(selected ? Color.white : .clear, lineWidth: 2)
        }
        .clipped()
    }
}
