// Rushes/Models/Project.swift
// Modèle de données d'un projet de montage (sérialisé en JSON).

import Foundation
import CoreGraphics

// MARK: - Format d'image

enum AspectRatio: String, Codable, CaseIterable, Identifiable {
    case portrait9x16, landscape16x9, square1x1, portrait4x5, portrait3x4

    var id: String { rawValue }

    var label: String {
        switch self {
        case .portrait9x16: "9:16"
        case .landscape16x9: "16:9"
        case .square1x1: "1:1"
        case .portrait4x5: "4:5"
        case .portrait3x4: "3:4"
        }
    }

    var usage: String {
        switch self {
        case .portrait9x16: "Reels, TikTok, Shorts"
        case .landscape16x9: "YouTube, TV"
        case .square1x1: "Carré"
        case .portrait4x5: "Fil Instagram"
        case .portrait3x4: "Photo portrait"
        }
    }

    /// Largeur / hauteur.
    var ratio: CGFloat {
        switch self {
        case .portrait9x16: 9.0 / 16.0
        case .landscape16x9: 16.0 / 9.0
        case .square1x1: 1
        case .portrait4x5: 4.0 / 5.0
        case .portrait3x4: 3.0 / 4.0
        }
    }

    /// Taille de rendu dont le petit côté vaut `shortSide` (dimensions paires pour l'encodeur).
    func renderSize(shortSide: CGFloat) -> CGSize {
        func even(_ v: CGFloat) -> CGFloat { CGFloat(Int((v / 2).rounded()) * 2) }
        if ratio < 1 {
            return CGSize(width: even(shortSide), height: even(shortSide / ratio))
        } else {
            return CGSize(width: even(shortSide * ratio), height: even(shortSide))
        }
    }
}

// MARK: - Fond et cadrage

enum CanvasBackground: String, Codable, CaseIterable, Identifiable {
    case black, white, blur
    var id: String { rawValue }
    var label: String {
        switch self {
        case .black: "Noir"
        case .white: "Blanc"
        case .blur: "Flou"
        }
    }
}

enum FitMode: String, Codable, CaseIterable, Identifiable {
    case fit, fill
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fit: "Ajuster"
        case .fill: "Remplir"
        }
    }
    var symbol: String {
        switch self {
        case .fit: "rectangle.portrait.arrowtriangle.2.inward"
        case .fill: "rectangle.portrait.arrowtriangle.2.outward"
        }
    }
}

// MARK: - Filtres et réglages

enum FilterPreset: String, Codable, CaseIterable, Identifiable {
    case none, vivid, warm, cool, cinema, pastel, retro, chrome, mono, noir, sepia
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: "Original"
        case .vivid: "Éclat"
        case .warm: "Chaud"
        case .cool: "Froid"
        case .cinema: "Cinéma"
        case .pastel: "Pastel"
        case .retro: "Rétro"
        case .chrome: "Chrome"
        case .mono: "Mono"
        case .noir: "Noir"
        case .sepia: "Sépia"
        }
    }
}

struct Adjustments: Codable, Equatable {
    /// -0.5 … 0.5
    var brightness: Double = 0
    /// 0.5 … 1.5
    var contrast: Double = 1
    /// 0 … 2
    var saturation: Double = 1
    /// -1 (froid) … 1 (chaud)
    var warmth: Double = 0

    var isNeutral: Bool { self == Adjustments() }
}

// MARK: - Transitions

enum TransitionKind: String, Codable, CaseIterable, Identifiable {
    case none, dissolve, fadeBlack, slideLeft, slideUp, zoom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: "Aucune"
        case .dissolve: "Fondu"
        case .fadeBlack: "Noir"
        case .slideLeft: "Glisser"
        case .slideUp: "Monter"
        case .zoom: "Zoom"
        }
    }
    var symbol: String {
        switch self {
        case .none: "nosign"
        case .dissolve: "circle.lefthalf.filled"
        case .fadeBlack: "moon.fill"
        case .slideLeft: "arrow.left.square"
        case .slideUp: "arrow.up.square"
        case .zoom: "plus.magnifyingglass"
        }
    }
}

struct Transition: Codable, Equatable {
    var kind: TransitionKind = .none
    var duration: Double = 0.5
}

// MARK: - Clips

struct VideoClip: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Nom du fichier dans le dossier `media` du projet.
    var fileName: String
    /// Vrai si le clip vient d'une photo (convertie en vidéo fixe à l'import).
    var isPhoto: Bool
    var sourceDuration: Double
    var trimStart: Double
    var trimEnd: Double
    var speed: Double = 1
    /// 0 … 1
    var volume: Float = 1
    var filter: FilterPreset = .none
    var adjust = Adjustments()
    var fit: FitMode = .fit
    /// Transition vers le clip suivant.
    var transitionOut = Transition()

    init(fileName: String, isPhoto: Bool, sourceDuration: Double) {
        self.fileName = fileName
        self.isPhoto = isPhoto
        self.sourceDuration = sourceDuration
        self.trimStart = 0
        self.trimEnd = isPhoto ? min(3, sourceDuration) : sourceDuration
    }

    /// Longueur prise dans la source.
    var sourceRange: Double { max(0.1, trimEnd - trimStart) }
    /// Durée sur la timeline (après vitesse).
    var duration: Double { sourceRange / speed }
}

struct AudioClip: Codable, Identifiable, Equatable {
    var id = UUID()
    var fileName: String
    var displayName: String
    var sourceDuration: Double
    var trimStart: Double = 0
    var trimEnd: Double
    /// Position sur la timeline (secondes).
    var startTime: Double = 0
    var volume: Float = 0.8
    var fadeIn: Double = 0
    var fadeOut: Double = 0

    init(fileName: String, displayName: String, sourceDuration: Double, startTime: Double) {
        self.fileName = fileName
        self.displayName = displayName
        self.sourceDuration = sourceDuration
        self.trimEnd = sourceDuration
        self.startTime = startTime
    }

    var length: Double { max(0.1, trimEnd - trimStart) }
}

// MARK: - Projet

struct Project: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var createdAt = Date()
    var updatedAt = Date()
    var aspect: AspectRatio = .portrait9x16
    var background: CanvasBackground = .blur
    var clips: [VideoClip] = []
    var audio: [AudioClip] = []

    init(name: String) {
        self.name = name
    }

    var totalDuration: Double { TimelineLayout(clips: clips).total }
}

// MARK: - Placement des clips sur la timeline

/// Calcule la position de chaque clip. Une transition fait chevaucher deux clips :
/// le clip suivant commence `transition` secondes avant la fin du précédent.
struct TimelineLayout {
    let starts: [Double]
    let durations: [Double]
    /// Durée effective de la transition entre le clip i et i+1 (0 pour le dernier).
    let transitions: [Double]
    let total: Double

    init(clips: [VideoClip]) {
        var starts: [Double] = []
        var transitions: [Double] = []
        var cursor = 0.0
        for (i, clip) in clips.enumerated() {
            starts.append(cursor)
            let td = i < clips.count - 1 ? TimelineLayout.effectiveTransition(clip, clips[i + 1]) : 0
            transitions.append(td)
            cursor += clip.duration - td
        }
        self.starts = starts
        self.durations = clips.map(\.duration)
        self.transitions = transitions
        self.total = clips.isEmpty ? 0 : cursor
    }

    /// Une transition ne peut pas dépasser la moitié d'un des deux clips.
    static func effectiveTransition(_ a: VideoClip, _ b: VideoClip) -> Double {
        guard a.transitionOut.kind != .none else { return 0 }
        return max(0, min(a.transitionOut.duration, a.duration / 2, b.duration / 2))
    }

    /// Zone affichée du clip i sur la timeline (sans chevauchement visuel).
    func boxStart(_ i: Int) -> Double { starts[i] }
    func boxEnd(_ i: Int) -> Double { i + 1 < starts.count ? starts[i + 1] : total }

    func clipIndex(at time: Double) -> Int? {
        guard !starts.isEmpty else { return nil }
        for i in starts.indices where time < boxEnd(i) {
            return i
        }
        return starts.count - 1
    }
}
