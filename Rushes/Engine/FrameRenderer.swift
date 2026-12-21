// Rushes/Engine/FrameRenderer.swift
// Rendu Core Image d'une image : orientation, filtre, réglages, cadrage, fond et transitions.

import CoreImage
import CoreGraphics
import ImageIO

enum FrameRenderer {
    /// Contexte partagé pour les vignettes (l'aperçu et l'export ont le leur dans le compositeur).
    static let thumbContext = CIContext(options: [.cacheIntermediates: false])

    // MARK: Orientation

    /// Convertit la transformation de piste (vidéo tournée au portrait, etc.) en orientation Core Image.
    static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        let a = Int(t.a.rounded()), b = Int(t.b.rounded())
        let c = Int(t.c.rounded()), d = Int(t.d.rounded())
        switch (a, b, c, d) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        case (-1, 0, 0, 1): return .upMirrored
        case (1, 0, 0, -1): return .downMirrored
        default: return .up
        }
    }

    // MARK: Image d'un calque

    static func layerImage(_ source: CIImage,
                           orientation: CGImagePropertyOrientation,
                           filter: FilterPreset,
                           adjust: Adjustments,
                           fit: FitMode,
                           background: CanvasBackground,
                           renderSize: CGSize) -> CIImage {
        var img = source.oriented(orientation)
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x,
                                                    y: -img.extent.origin.y))
        img = applyLook(img, filter: filter, adjust: adjust)

        let rect = CGRect(origin: .zero, size: renderSize)
        let placed = place(img, in: rect, mode: fit)
        let bg = backgroundImage(background, source: img, rect: rect)
        return placed.composited(over: bg).cropped(to: rect)
    }

    /// Met l'image à l'échelle (ajustée ou remplie) et la centre dans `rect`.
    static func place(_ img: CIImage, in rect: CGRect, mode: FitMode) -> CIImage {
        let e = img.extent
        guard e.width > 0, e.height > 0 else { return img }
        let sx = rect.width / e.width
        let sy = rect.height / e.height
        let s = mode == .fit ? min(sx, sy) : max(sx, sy)
        let w = e.width * s
        let h = e.height * s
        let t = CGAffineTransform(scaleX: s, y: s)
            .concatenating(CGAffineTransform(translationX: rect.midX - w / 2 - e.origin.x * s,
                                             y: rect.midY - h / 2 - e.origin.y * s))
        return img.transformed(by: t)
    }

    static func backgroundImage(_ bg: CanvasBackground, source: CIImage, rect: CGRect) -> CIImage {
        switch bg {
        case .black:
            return CIImage(color: .black).cropped(to: rect)
        case .white:
            return CIImage(color: .white).cropped(to: rect)
        case .blur:
            let filled = place(source, in: rect, mode: .fill)
            return filled
                .clampedToExtent()
                .applyingGaussianBlur(sigma: Double(max(rect.width, rect.height)) * 0.03)
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.08])
                .cropped(to: rect)
        }
    }

    // MARK: Filtres

    static func applyLook(_ img: CIImage, filter: FilterPreset, adjust: Adjustments) -> CIImage {
        let extent = img.extent
        var out = img
        switch filter {
        case .none:
            break
        case .vivid:
            out = out.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.8])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.12,
                                                                kCIInputContrastKey: 1.06])
        case .warm:
            out = gains(out, r: 1.10, g: 1.02, b: 0.88)
        case .cool:
            out = gains(out, r: 0.90, g: 1.0, b: 1.12)
        case .cinema:
            out = out.applyingFilter("CIPhotoEffectProcess")
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.08])
        case .pastel:
            out = out.applyingFilter("CIPhotoEffectFade")
        case .retro:
            out = out.applyingFilter("CIPhotoEffectInstant")
        case .chrome:
            out = out.applyingFilter("CIPhotoEffectChrome")
        case .mono:
            out = out.applyingFilter("CIPhotoEffectMono")
        case .noir:
            out = out.applyingFilter("CIPhotoEffectNoir")
        case .sepia:
            out = out.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.8])
        }

        if !adjust.isNeutral {
            out = out.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: adjust.brightness,
                kCIInputContrastKey: adjust.contrast,
                kCIInputSaturationKey: adjust.saturation
            ])
            if abs(adjust.warmth) > 0.001 {
                let w = adjust.warmth * 0.15
                out = gains(out, r: 1 + w, g: 1, b: 1 - w)
            }
        }
        return out.cropped(to: extent)
    }

    /// Multiplie chaque canal (sert aussi à assombrir vers le noir).
    static func gains(_ img: CIImage, r: Double, g: Double, b: Double) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
        ])
    }

    // MARK: Transitions

    static func transition(_ kind: TransitionKind,
                           from a: CIImage,
                           to b: CIImage,
                           progress: Double,
                           rect: CGRect) -> CIImage {
        let p = max(0, min(1, progress))
        let t = p * p * (3 - 2 * p) // adoucissement
        let black = CIImage(color: .black).cropped(to: rect)

        switch kind {
        case .none, .dissolve:
            return a.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: b,
                kCIInputTimeKey: t
            ]).cropped(to: rect)

        case .fadeBlack:
            if t < 0.5 {
                let k = 1 - t * 2
                return gains(a, r: k, g: k, b: k).composited(over: black).cropped(to: rect)
            } else {
                let k = t * 2 - 1
                return gains(b, r: k, g: k, b: k).composited(over: black).cropped(to: rect)
            }

        case .slideLeft:
            let w = rect.width
            let outA = a.transformed(by: CGAffineTransform(translationX: -t * w, y: 0))
            let inB = b.transformed(by: CGAffineTransform(translationX: (1 - t) * w, y: 0))
            return inB.composited(over: outA).composited(over: black).cropped(to: rect)

        case .slideUp:
            let h = rect.height
            // En Core Image l'axe Y monte : la nouvelle image arrive du bas.
            let outA = a.transformed(by: CGAffineTransform(translationX: 0, y: t * h))
            let inB = b.transformed(by: CGAffineTransform(translationX: 0, y: -(1 - t) * h))
            return inB.composited(over: outA).composited(over: black).cropped(to: rect)

        case .zoom:
            let s = 1 + 0.35 * t
            let zoomT = CGAffineTransform(translationX: -rect.midX, y: -rect.midY)
                .concatenating(CGAffineTransform(scaleX: s, y: s))
                .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
            let zoomed = a.transformed(by: zoomT).cropped(to: rect)
            return zoomed.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: b,
                kCIInputTimeKey: t
            ]).cropped(to: rect)
        }
    }
}
