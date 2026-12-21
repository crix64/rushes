// Rushes/Engine/RushesCompositor.swift
// Compositeur vidéo personnalisé : dessine chaque image (filtres, fond, transitions) avec Core Image.
// Utilisé à la fois par l'aperçu (AVPlayer) et par l'export (AVAssetExportSession).

import AVFoundation
import CoreImage

/// Ce qu'il faut savoir pour dessiner un clip.
final class LayerInfo: @unchecked Sendable {
    let trackID: CMPersistentTrackID
    let orientation: CGImagePropertyOrientation
    let filter: FilterPreset
    let adjust: Adjustments
    let fit: FitMode

    init(trackID: CMPersistentTrackID,
         orientation: CGImagePropertyOrientation,
         filter: FilterPreset,
         adjust: Adjustments,
         fit: FitMode) {
        self.trackID = trackID
        self.orientation = orientation
        self.filter = filter
        self.adjust = adjust
        self.fit = fit
    }
}

/// Instruction couvrant un intervalle : un seul clip, ou une transition entre deux clips.
final class RushesInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing: Bool = false
    let containsTweening: Bool = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    let primary: LayerInfo
    let secondary: LayerInfo?
    let transition: TransitionKind
    let background: CanvasBackground

    init(timeRange: CMTimeRange,
         primary: LayerInfo,
         secondary: LayerInfo?,
         transition: TransitionKind,
         background: CanvasBackground) {
        var ids: [NSValue] = [NSNumber(value: primary.trackID)]
        if let secondary, secondary.trackID != primary.trackID {
            ids.append(NSNumber(value: secondary.trackID))
        }
        self.timeRange = timeRange
        self.requiredSourceTrackIDs = ids
        self.primary = primary
        self.secondary = secondary
        self.transition = transition
        self.background = background
        super.init()
    }
}

enum CompositorError: Error {
    case noInstruction
    case noOutputBuffer
}

final class RushesCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let renderQueue = DispatchQueue(label: "fr.crix.rushes.render")
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var shouldCancel = false

    let sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String: true
    ]

    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String: true
    ]

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        renderQueue.async { [weak self] in
            guard let self else { return }
            if self.shouldCancel {
                request.finishCancelledRequest()
                return
            }
            autoreleasepool {
                do {
                    let frame = try self.render(request)
                    request.finish(withComposedVideoFrame: frame)
                } catch {
                    request.finish(with: error)
                }
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {
        shouldCancel = true
        renderQueue.async { [weak self] in
            self?.shouldCancel = false
        }
    }

    private func render(_ request: AVAsynchronousVideoCompositionRequest) throws -> CVPixelBuffer {
        guard let instruction = request.videoCompositionInstruction as? RushesInstruction else {
            throw CompositorError.noInstruction
        }
        guard let output = request.renderContext.newPixelBuffer() else {
            throw CompositorError.noOutputBuffer
        }
        let size = request.renderContext.size
        let rect = CGRect(origin: .zero, size: size)
        let black = CIImage(color: .black).cropped(to: rect)

        func frame(_ layer: LayerInfo) -> CIImage? {
            guard let px = request.sourceFrame(byTrackID: layer.trackID) else { return nil }
            return FrameRenderer.layerImage(CIImage(cvPixelBuffer: px),
                                            orientation: layer.orientation,
                                            filter: layer.filter,
                                            adjust: layer.adjust,
                                            fit: layer.fit,
                                            background: instruction.background,
                                            renderSize: size)
        }

        let image: CIImage
        if let secondary = instruction.secondary {
            let elapsed = CMTimeSubtract(request.compositionTime, instruction.timeRange.start).seconds
            let total = instruction.timeRange.duration.seconds
            let progress = total > 0 ? elapsed / total : 1
            let a = frame(instruction.primary) ?? black
            let b = frame(secondary) ?? black
            image = FrameRenderer.transition(instruction.transition, from: a, to: b, progress: progress, rect: rect)
        } else {
            image = frame(instruction.primary) ?? black
        }

        ciContext.render(image.cropped(to: rect), to: output, bounds: rect, colorSpace: colorSpace)
        return output
    }
}
