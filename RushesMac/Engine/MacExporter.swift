// RushesMac/Engine/MacExporter.swift
// Export MP4 du projet (720p / 1080p / 4K, 30 ou 60 i/s, H.264 ou HEVC) vers le fichier choisi.

import AVFoundation

enum ExportResolution: Int, CaseIterable, Identifiable {
    case p720 = 720
    case p1080 = 1080
    case p2160 = 2160

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .p720: "720p"
        case .p1080: "1080p"
        case .p2160: "4K"
        }
    }
}

enum ExportError: LocalizedError {
    case empty
    case sessionUnavailable
    case failed

    var errorDescription: String? {
        switch self {
        case .empty: "Le projet est vide."
        case .sessionUnavailable: "L'export n'est pas disponible avec ces réglages."
        case .failed: "L'export a échoué."
        }
    }
}

enum MacExporter {
    @MainActor
    static func export(project: Project,
                       mediaDirectory: URL,
                       to url: URL,
                       resolution: ExportResolution,
                       fps: Int,
                       hevc: Bool,
                       progress: @escaping (Double) -> Void) async throws {
        let size = project.aspect.renderSize(shortSide: CGFloat(resolution.rawValue))
        guard let built = try await CompositionBuilder.build(project: project,
                                                             mediaDirectory: mediaDirectory,
                                                             renderSize: size,
                                                             fps: fps) else {
            throw ExportError.empty
        }
        let preset = hevc ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: built.composition, presetName: preset) else {
            throw ExportError.sessionUnavailable
        }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = .mp4
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        session.audioTimePitchAlgorithm = .spectral
        session.shouldOptimizeForNetworkUse = true

        // Suivi de la progression (l'API asynchrone moderne n'existe qu'à partir de macOS 15).
        let poll = Task { @MainActor in
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                continuation.resume()
            }
        }
        poll.cancel()

        guard session.status == .completed else {
            throw session.error ?? ExportError.failed
        }
        progress(1)
    }
}
