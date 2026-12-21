// Rushes/Engine/CompositionBuilder.swift
// Transforme un Project en composition AVFoundation (vidéo + audio + instructions de rendu).
// Les clips alternent entre deux pistes vidéo (A/B) pour pouvoir se chevaucher pendant les transitions.

import AVFoundation
import CoreGraphics

struct BuiltComposition {
    let composition: AVMutableComposition
    let videoComposition: AVMutableVideoComposition
    let audioMix: AVMutableAudioMix
    let duration: CMTime
}

enum BuildError: LocalizedError {
    case missingVideoTrack(String)
    case emptyRange(String)
    case trackCreation

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack(let f): "Le fichier « \(f) » ne contient pas de vidéo lisible."
        case .emptyRange(let f): "Le passage choisi dans « \(f) » est vide."
        case .trackCreation: "Impossible de préparer la composition vidéo."
        }
    }
}

enum CompositionBuilder {
    static let timescale: CMTimeScale = 600

    static func cm(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: timescale)
    }

    static func build(project: Project,
                      mediaDirectory: URL,
                      renderSize: CGSize,
                      fps: Int) async throws -> BuiltComposition? {
        let clips = project.clips
        guard !clips.isEmpty else { return nil }

        let composition = AVMutableComposition()
        guard let vA = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let vB = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let aA = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let aB = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw BuildError.trackCreation }
        let videoTracks = [vA, vB]
        let audioTracks = [aA, aB]

        // Positions exactes en CMTime (mêmes règles que TimelineLayout).
        let layout = TimelineLayout(clips: clips)
        var starts: [CMTime] = []
        var durations: [CMTime] = []
        var transitions: [CMTime] = []
        var cursor = CMTime.zero
        for i in clips.indices {
            starts.append(cursor)
            let d = cm(clips[i].duration)
            let td = cm(layout.transitions[i])
            durations.append(d)
            transitions.append(td)
            cursor = cursor + d - td
        }
        let total = cursor

        // Insertion des médias.
        var layers: [LayerInfo] = []
        for (i, clip) in clips.enumerated() {
            let url = mediaDirectory.appendingPathComponent(clip.fileName)
            let asset = AVURLAsset(url: url)
            guard let srcVideo = try await asset.loadTracks(withMediaType: .video).first else {
                throw BuildError.missingVideoTrack(clip.fileName)
            }
            let (transform, trackRange) = try await srcVideo.load(.preferredTransform, .timeRange)
            let wanted = CMTimeRange(start: cm(clip.trimStart), duration: cm(clip.sourceRange))
            let range = wanted.intersection(trackRange)
            guard range.duration > .zero else { throw BuildError.emptyRange(clip.fileName) }

            let target = videoTracks[i % 2]
            try insert(range, of: srcVideo, into: target, at: starts[i], scaledTo: durations[i])

            if !clip.isPhoto, let srcAudio = try await asset.loadTracks(withMediaType: .audio).first {
                let audioTrackRange = try await srcAudio.load(.timeRange)
                let audioRange = range.intersection(audioTrackRange)
                if audioRange.duration > .zero {
                    let scaled = CMTimeCompare(audioRange.duration, range.duration) == 0
                        ? durations[i]
                        : CMTimeMultiplyByFloat64(audioRange.duration, multiplier: 1.0 / clip.speed)
                    try insert(audioRange, of: srcAudio, into: audioTracks[i % 2], at: starts[i], scaledTo: scaled)
                }
            }

            layers.append(LayerInfo(trackID: target.trackID,
                                    orientation: FrameRenderer.orientation(for: transform),
                                    filter: clip.filter,
                                    adjust: clip.adjust,
                                    fit: clip.fit))
        }

        // Instructions de rendu : clip seul, puis transition, puis clip seul…
        var instructions: [RushesInstruction] = []
        for i in clips.indices {
            let tin = i > 0 ? transitions[i - 1] : .zero
            let singleStart = starts[i] + tin
            let singleEnd = starts[i] + durations[i] - transitions[i]
            if singleEnd > singleStart {
                instructions.append(RushesInstruction(timeRange: CMTimeRange(start: singleStart, end: singleEnd),
                                                      primary: layers[i],
                                                      secondary: nil,
                                                      transition: .none,
                                                      background: project.background))
            }
            if i < clips.count - 1, transitions[i] > .zero {
                instructions.append(RushesInstruction(timeRange: CMTimeRange(start: starts[i + 1], duration: transitions[i]),
                                                      primary: layers[i],
                                                      secondary: layers[i + 1],
                                                      transition: clips[i].transitionOut.kind,
                                                      background: project.background))
            }
        }

        // Volume du son des clips, avec fondu croisé pendant les transitions.
        let pA = AVMutableAudioMixInputParameters(track: aA)
        let pB = AVMutableAudioMixInputParameters(track: aB)
        let clipParams = [pA, pB]
        for (i, clip) in clips.enumerated() {
            let p = clipParams[i % 2]
            let v = clip.isPhoto ? 0 : clip.volume
            let s = starts[i]
            let e = starts[i] + durations[i]
            let tin = i > 0 ? transitions[i - 1] : .zero
            let tout = transitions[i]
            if tin > .zero {
                p.setVolumeRamp(fromStartVolume: 0, toEndVolume: v, timeRange: CMTimeRange(start: s, duration: tin))
            } else {
                p.setVolume(v, at: s)
            }
            if tout > .zero {
                p.setVolumeRamp(fromStartVolume: v, toEndVolume: 0, timeRange: CMTimeRange(start: e - tout, duration: tout))
            }
        }
        var params: [AVMutableAudioMixInputParameters] = [pA, pB]

        // Musiques (chacune sur sa piste, coupée à la fin de la vidéo).
        for music in project.audio {
            let at = cm(music.startTime)
            guard at < total else { continue }
            let url = mediaDirectory.appendingPathComponent(music.fileName)
            let asset = AVURLAsset(url: url)
            guard let src = try await asset.loadTracks(withMediaType: .audio).first else { continue }
            let srcRange = try await src.load(.timeRange)
            let length = CMTimeMinimum(cm(music.length), total - at)
            let range = CMTimeRange(start: cm(music.trimStart), duration: length).intersection(srcRange)
            guard range.duration.seconds > 0.05,
                  let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { continue }
            if at > .zero {
                track.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: at))
            }
            try track.insertTimeRange(range, of: src, at: at)

            let p = AVMutableAudioMixInputParameters(track: track)
            let end = at + range.duration
            let half = range.duration.seconds / 2
            let fadeIn = min(music.fadeIn, half)
            let fadeOut = min(music.fadeOut, half)
            if fadeIn > 0.01 {
                p.setVolumeRamp(fromStartVolume: 0, toEndVolume: music.volume, timeRange: CMTimeRange(start: at, duration: cm(fadeIn)))
            } else {
                p.setVolume(music.volume, at: at)
            }
            if fadeOut > 0.01 {
                let d = cm(fadeOut)
                p.setVolumeRamp(fromStartVolume: music.volume, toEndVolume: 0, timeRange: CMTimeRange(start: end - d, duration: d))
            }
            params.append(p)
        }

        // Pistes vides retirées (un seul clip, clips sans son…).
        for track in composition.tracks where track.segments.isEmpty {
            composition.removeTrack(track)
        }
        let remaining = Set(composition.tracks.map(\.trackID))

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = params.filter { remaining.contains($0.trackID) }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.customVideoCompositorClass = RushesCompositor.self
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        videoComposition.instructions = instructions

        return BuiltComposition(composition: composition,
                                videoComposition: videoComposition,
                                audioMix: audioMix,
                                duration: total)
    }

    /// Insère `range` à `time`, en ajoutant un blanc si besoin, puis ajuste la durée (vitesse).
    private static func insert(_ range: CMTimeRange,
                               of track: AVAssetTrack,
                               into target: AVMutableCompositionTrack,
                               at time: CMTime,
                               scaledTo duration: CMTime) throws {
        let end = target.segments.isEmpty ? CMTime.zero : target.timeRange.end
        if time > end {
            target.insertEmptyTimeRange(CMTimeRange(start: end, end: time))
        }
        try target.insertTimeRange(range, of: track, at: time)
        if CMTimeCompare(range.duration, duration) != 0 {
            target.scaleTimeRange(CMTimeRange(start: time, duration: range.duration), toDuration: duration)
        }
    }
}
