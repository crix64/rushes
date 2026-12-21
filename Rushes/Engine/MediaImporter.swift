// Rushes/Engine/MediaImporter.swift
// Import des vidéos et photos (Photos) et des musiques (Fichiers) dans le dossier du projet.
// Une photo est convertie en courte vidéo fixe pour être traitée comme un clip normal.

import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers
import CoreImage

/// Vidéo reçue du sélecteur Photos, copiée dans un fichier temporaire.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

enum ImportError: LocalizedError {
    case unsupported
    case imageConversion

    var errorDescription: String? {
        switch self {
        case .unsupported: "Ce fichier n'est pas pris en charge."
        case .imageConversion: "Impossible de convertir la photo."
        }
    }
}

enum MediaImporter {
    /// Longueur de la vidéo fixe générée pour une photo (la durée du clip se règle ensuite).
    static let photoSeconds = 30

    static func importItems(_ items: [PhotosPickerItem], into dir: URL) async throws -> [VideoClip] {
        var clips: [VideoClip] = []
        for item in items {
            let isVideo = item.supportedContentTypes.contains {
                $0.conforms(to: .movie) || $0.conforms(to: .video)
            }
            if isVideo {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { continue }
                clips.append(try await importVideo(at: movie.url, into: dir, move: true))
            } else if let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) {
                clips.append(try await importImage(image, into: dir))
            }
        }
        return clips
    }

    static func importVideo(at url: URL, into dir: URL, move: Bool) async throws -> VideoClip {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        let dest = dir.appendingPathComponent(name)
        if move {
            try fm.moveItem(at: url, to: dest)
        } else {
            try fm.copyItem(at: url, to: dest)
        }
        let asset = AVURLAsset(url: dest)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty, duration > 0 else {
            try? fm.removeItem(at: dest)
            throw ImportError.unsupported
        }
        return VideoClip(fileName: name, isPhoto: false, sourceDuration: duration)
    }

    static func importImage(_ image: UIImage, into dir: URL) async throws -> VideoClip {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".mp4"
        let dest = dir.appendingPathComponent(name)
        try await makeStillVideo(from: image, to: dest, seconds: photoSeconds)
        let duration = try await AVURLAsset(url: dest).load(.duration).seconds
        return VideoClip(fileName: name, isPhoto: true, sourceDuration: duration)
    }

    static func importAudio(from url: URL, into dir: URL, startTime: Double) async throws -> AudioClip {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        let dest = dir.appendingPathComponent(name)
        try fm.copyItem(at: url, to: dest)
        let asset = AVURLAsset(url: dest)
        let duration = try await asset.load(.duration).seconds
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty, duration > 0 else {
            try? fm.removeItem(at: dest)
            throw ImportError.unsupported
        }
        return AudioClip(fileName: name,
                         displayName: url.deletingPathExtension().lastPathComponent,
                         sourceDuration: duration,
                         startTime: startTime)
    }

    // MARK: Photo → vidéo fixe

    static func makeStillVideo(from image: UIImage, to url: URL, seconds: Int) async throws {
        // Taille : grand côté limité à 1920 px, dimensions paires.
        let src = image.size
        let scale = min(1, 1920 / max(src.width, src.height))
        let width = max(2, Int((src.width * scale / 2).rounded()) * 2)
        let height = max(2, Int((src.height * scale / 2).rounded()) * 2)

        // Redessine la photo à l'endroit (gère l'orientation EXIF).
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let cg = rendered.cgImage else { throw ImportError.imageConversion }

        var buffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
        guard let pixelBuffer = buffer else { throw ImportError.imageConversion }
        FrameRenderer.thumbContext.render(CIImage(cgImage: cg), to: pixelBuffer)

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(input) else { throw ImportError.imageConversion }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ImportError.imageConversion }
        writer.startSession(atSourceTime: .zero)

        // Une image par seconde suffit pour une vidéo fixe.
        for s in 0...seconds {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            _ = adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(s), timescale: 1))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ImportError.imageConversion }
    }
}
