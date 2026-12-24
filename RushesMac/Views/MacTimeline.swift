// RushesMac/Views/MacTimeline.swift
// Timeline Mac : règle cliquable pour se déplacer, pistes vidéo et musique, tête de lecture.
// Zoom au curseur de la barre, avec ⌘+ / ⌘− ou en pinçant le trackpad.

import SwiftUI

struct MacTimeline: View {
    @ObservedObject var model: MacEditorModel
    @Binding var pps: Double

    @State private var lastAnchor = -1
    @State private var pinchBase: Double?

    private let rulerHeight: CGFloat = 22
    private let trackHeight: CGFloat = 60
    private let audioHeight: CGFloat = 34
    private let anchorWidth: CGFloat = 400

    var body: some View {
        let layout = model.layout
        let contentWidth = max(CGFloat(layout.total * pps) + 240, 600)
        let anchors = Int(contentWidth / anchorWidth) + 1
        let lanesHeight = rulerHeight + trackHeight + audioHeight + 12

        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                ZStack(alignment: .topLeading) {
                    // Repères invisibles pour suivre la tête de lecture pendant la lecture.
                    HStack(spacing: 0) {
                        ForEach(0..<anchors, id: \.self) { k in
                            Color.clear.frame(width: anchorWidth, height: 1).id(k)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        MacRuler(duration: layout.total, pps: pps)
                            .frame(width: contentWidth, height: rulerHeight)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { g in
                                        model.pause()
                                        model.seek(to: Double(max(0, g.location.x)) / pps)
                                    }
                            )
                        videoLane(layout: layout, width: contentWidth)
                        audioLane(total: layout.total, width: contentWidth)
                    }

                    playhead(height: lanesHeight)
                        .offset(x: CGFloat(model.currentTime * pps) - 6)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .onChange(of: model.currentTime) { t in
                guard model.isPlaying else { return }
                let k = Int(CGFloat(t * pps) / anchorWidth)
                if k != lastAnchor {
                    lastAnchor = k
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(k, anchor: .leading)
                    }
                }
            }
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        if pinchBase == nil { pinchBase = pps }
                        pps = min(300, max(15, (pinchBase ?? pps) * Double(value)))
                    }
                    .onEnded { _ in pinchBase = nil }
            )
        }
    }

    // MARK: Pistes

    private func videoLane(layout: TimelineLayout, width: CGFloat) -> some View {
        let clips = model.project.clips
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.03))
                .frame(width: width, height: trackHeight)
                .gesture(
                    SpatialTapGesture().onEnded { value in
                        model.selection = nil
                        model.seek(to: Double(value.location.x) / pps)
                    }
                )

            if clips.isEmpty {
                Text("Glisse des vidéos ou des photos ici, ou clique sur « Importer »")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .frame(height: trackHeight)
                    .padding(.leading, 12)
                    .allowsHitTesting(false)
            }

            ForEach(Array(clips.enumerated()), id: \.element.id) { i, clip in
                let boxWidth = max(6, CGFloat((layout.boxEnd(i) - layout.starts[i]) * pps) - 2)
                MacClipBlock(clip: clip,
                             url: model.mediaURL(clip.fileName),
                             width: boxWidth,
                             height: trackHeight,
                             pps: pps,
                             selected: model.selectedClipID == clip.id)
                    .offset(x: CGFloat(layout.starts[i] * pps))
                    .onTapGesture { model.select(.clip(clip.id)) }
                    .contextMenu {
                        Button("Diviser à la tête de lecture") {
                            model.selection = .clip(clip.id)
                            model.splitAtPlayhead()
                        }
                        Button("Dupliquer") {
                            model.selection = .clip(clip.id)
                            model.duplicateSelection()
                        }
                        Divider()
                        Button("Supprimer") {
                            model.selection = .clip(clip.id)
                            model.deleteSelection()
                        }
                    }
            }

            ForEach(0..<max(0, clips.count - 1), id: \.self) { i in
                MacTransitionMarker(kind: clips[i].transitionOut.kind)
                    .offset(x: CGFloat(layout.starts[i + 1] * pps) - 12, y: trackHeight / 2 - 12)
                    .onTapGesture { model.selection = .clip(clips[i].id) }
                    .help("Transition : touche le clip de gauche pour la régler dans l'inspecteur")
            }
        }
        .frame(width: width, height: trackHeight, alignment: .topLeading)
    }

    private func audioLane(total: Double, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.03))
                .frame(width: width, height: audioHeight)

            if model.project.audio.isEmpty {
                Text("♪  Glisse une musique ici ou clique sur « Musique »")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textSecondary)
                    .frame(height: audioHeight)
                    .padding(.leading, 12)
                    .allowsHitTesting(false)
            }

            ForEach(model.project.audio) { a in
                let visible = max(0.1, min(a.length, total - a.startTime))
                MacAudioBlock(clip: a,
                              width: max(6, CGFloat(visible * pps)),
                              height: audioHeight,
                              selected: model.selectedAudioID == a.id)
                    .offset(x: CGFloat(a.startTime * pps))
                    .onTapGesture { model.select(.audio(a.id)) }
                    .contextMenu {
                        Button("Caler sur la tête de lecture") {
                            model.selection = .audio(a.id)
                            model.snapAudioToPlayhead()
                        }
                        Button("Diviser à la tête de lecture") {
                            model.selection = .audio(a.id)
                            model.splitAtPlayhead()
                        }
                        Divider()
                        Button("Supprimer") {
                            model.selection = .audio(a.id)
                            model.deleteSelection()
                        }
                    }
            }
        }
        .frame(width: width, height: audioHeight, alignment: .topLeading)
    }

    private func playhead(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 10))
                .foregroundColor(Theme.accent)
                .frame(width: 12, height: 10)
            Rectangle()
                .fill(Theme.accent)
                .frame(width: 2, height: height)
        }
        .frame(width: 12)
        .shadow(color: .black.opacity(0.5), radius: 2)
    }
}

// MARK: - Éléments

struct MacRuler: View {
    let duration: Double
    let pps: Double

    var body: some View {
        Canvas { ctx, size in
            let step: Double = pps >= 160 ? 0.5 : pps >= 70 ? 1 : pps >= 35 ? 2 : 5
            let end = max(duration, Double(size.width) / pps)
            var t = 0.0
            var k = 0
            while t <= end + 0.001 {
                let x = t * pps
                let major = k % 2 == 0
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height - (major ? 8 : 4)))
                path.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(path, with: .color(.white.opacity(t <= duration ? 0.4 : 0.15)), lineWidth: 1)
                if major {
                    ctx.draw(Text(formatTime(t)).font(.system(size: 9)).foregroundColor(.white.opacity(0.55)),
                             at: CGPoint(x: x + 3, y: 6),
                             anchor: .leading)
                }
                t += step
                k += 1
            }
        }
    }
}

struct MacClipBlock: View {
    let clip: VideoClip
    let url: URL
    let width: CGFloat
    let height: CGFloat
    let pps: Double
    let selected: Bool

    var body: some View {
        let tile = height * 16 / 9
        let count = max(1, Int(ceil(width / tile)))
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { k in
                let local = min((Double(k) + 0.5) * Double(tile) / pps, clip.duration)
                MacThumbTile(url: url, time: clip.trimStart + local * clip.speed, width: tile, height: height)
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .topLeading) { badges }
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.18), lineWidth: selected ? 2.5 : 1)
        }
    }

    private var badges: some View {
        HStack(spacing: 3) {
            Text(String(format: "%.1fs", clip.duration))
            if clip.speed != 1 { Text(String(format: "%g×", clip.speed)) }
            if !clip.isPhoto && clip.volume == 0 { Image(systemName: "speaker.slash.fill") }
            if clip.filter != .none || !clip.adjust.isNeutral { Image(systemName: "camera.filters") }
        }
        .font(.system(size: 9, weight: .bold))
        .foregroundColor(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.black.opacity(0.6)))
        .padding(4)
        .frame(maxWidth: width, alignment: .leading)
        .clipped()
    }
}

struct MacThumbTile: View {
    let url: URL
    let time: Double
    let width: CGFloat
    let height: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Theme.surface2
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .task(id: "\(url.lastPathComponent)@\((time * 2).rounded())") {
            image = await ThumbnailProvider.shared.thumbnail(url: url, time: time, maxSize: 200)
        }
    }
}

struct MacTransitionMarker: View {
    let kind: TransitionKind

    var body: some View {
        Image(systemName: kind == .none ? "plus" : kind.symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(kind == .none ? .black : .white)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(kind == .none ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.gradient))
            )
            .shadow(color: .black.opacity(0.5), radius: 3)
    }
}

struct MacAudioBlock: View {
    let clip: AudioClip
    let width: CGFloat
    let height: CGFloat
    let selected: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "music.note")
            Text(clip.displayName).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(.black.opacity(0.75))
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.audio))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(selected ? Color.white : .clear, lineWidth: 2)
        }
        .clipped()
    }
}
