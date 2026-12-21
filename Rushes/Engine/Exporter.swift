// Rushes/Engine/Exporter.swift
// Export MP4 du projet (720p / 1080p / 4K, 30 ou 60 i/s, H.264 ou HEVC) et enregistrement dans Photos.

import AVFoundation
import Photos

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
    case photosDenied

    var errorDescription: String? {
        switch self {
        case .empty: "Le projet est vide."
        case .sessionUnavailable: "L'export n'est pas disponible avec ces réglages."
        case .photosDenied: "Rushes n'a pas l'autorisation d'enregistrer dans Photos."
        }
    }
}

enum Exporter {
    static func export(project: Project,
                       mediaDirectory: URL,
                       resolution: ExportResolution,
                       fps: Int,
                       hevc: Bool,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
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
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        session.audioTimePitchAlgorithm = .spectral
        session.shouldOptimizeForNetworkUse = true

        let safeName = project.name
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted)
            .joined()
            .trimmingCharacters(in: .whitespaces)
        let fileName = (safeName.isEmpty ? "Rushes" : safeName) + ".mp4"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)

        let monitor = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case .exporting(let p) = state {
                    progress(p.fractionCompleted)
                }
            }
        }
        defer { monitor.cancel() }

        try await session.export(to: url, as: .mp4)
        progress(1)
        return url
    }

    static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: nil)
        }
    }
}
