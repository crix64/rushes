// RushesMac/Engine/MacMediaImporter.swift
// Import des fichiers (Finder, glisser-déposer) et de Photos dans le dossier du projet.
// Une image est convertie en courte vidéo fixe pour être traitée comme un clip normal.

import Foundation
import AVFoundation
import CoreImage
import UniformTypeIdentifiers
import PhotosUI
import SwiftUI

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
    case unsupported(String)
    case imageConversion

    var errorDescription: String? {
        switch self {
        case .unsupported(let name): "« \(name) » n'est pas un fichier vidéo, photo ou audio pris en charge."
        case .imageConversion: "Impossible de convertir l'image."
        }
    }
}

/// Résultat d'un import : des clips vidéo et/ou des musiques.
struct ImportResult {
    var clips: [VideoClip] = []
    var audio: [AudioClip] = []
}

enum MacMediaImporter {
    static let photoSeconds = 30
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    // MARK: Fichiers (Finder, glisser-déposer)

    static func importFiles(_ urls: [URL], into dir: URL, audioStart: Double) async throws -> ImportResult {
        var result = ImportResult()
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
                ?? UTType(filenameExtension: url.pathExtension)
            guard let type else { throw ImportError.unsupported(url.lastPathComponent) }

            if type.conforms(to: .movie) || type.conforms(to: .video) {
                result.clips.append(try await importVideo(at: url, into: dir, move: false))
            } else if type.conforms(to: .image) {
                guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
                    throw ImportError.imageConversion
                }
                result.clips.append(try await importImage(image, into: dir))
            } else if type.conforms(to: .audio) {
                result.audio.append(try await importAudio(from: url, into: dir, startTime: audioStart))
            } else {
                throw ImportError.unsupported(url.lastPathComponent)
            }
        }
        return result
    }

    // MARK: Photos

    static func importPhotosItems(_ items: [PhotosPickerItem], into dir: URL) async throws -> [VideoClip] {
        var clips: [VideoClip] = []
        for item in items {
            let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
            if isVideo {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { continue }
                clips.append(try await importVideo(at: movie.url, into: dir, move: true))
            } else if let data = try await item.loadTransferable(type: Data.self),
                      let image = CIImage(data: data, options: [.applyOrientationProperty: true]) {
                clips.append(try await importImage(image, into: dir))
            }
        }
        return clips
    }

    // MARK: Types de médias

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
            throw ImportError.unsupported(url.lastPathComponent)
        }
        return VideoClip(fileName: name, isPhoto: false, sourceDuration: duration)
    }

    static func importImage(_ image: CIImage, into dir: URL) async throws -> VideoClip {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".mp4"
        let dest = dir.appendingPathComponent(name)
        try await makeStillVideo(from: image, to: dest, seconds: photoSeconds)
        let duration = try await AVURLAsset(url: dest).load(.duration).seconds
        return VideoClip(fileName: name, isPhoto: true, sourceDuration: duration)
    }

    static func importAudio(from url: URL, into dir: URL, startTime: Double) async throws -> AudioClip {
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
            throw ImportError.unsupported(url.lastPathComponent)
        }
        return AudioClip(fileName: name,
                         displayName: url.deletingPathExtension().lastPathComponent,
                         sourceDuration: duration,
                         startTime: startTime)
    }

    // MARK: Image → vidéo fixe

    static func makeStillVideo(from source: CIImage, to url: URL, seconds: Int) async throws {
        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite else { throw ImportError.imageConversion }
        let scale = min(1, 1920 / max(extent.width, extent.height))
        let width = max(2, Int((extent.width * scale / 2).rounded()) * 2)
        let height = max(2, Int((extent.height * scale / 2).rounded()) * 2)

        let sx = CGFloat(width) / extent.width
        let sy = CGFloat(height) / extent.height
        let image = source
            .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))

        var buffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
        guard let pixelBuffer = buffer else { throw ImportError.imageConversion }
        ciContext.render(image, to: pixelBuffer)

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

        for s in 0...seconds {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            _ = adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(s), timescale: 1))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ImportError.imageConversion }
    }
}
