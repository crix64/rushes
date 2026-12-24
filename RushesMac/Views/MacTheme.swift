// RushesMac/Views/MacTheme.swift
// Couleurs, petits composants et utilitaires communs de la version Mac.

import SwiftUI

enum Theme {
    static let bg = Color(red: 0.050, green: 0.055, blue: 0.067)
    static let surface = Color(red: 0.090, green: 0.098, blue: 0.118)
    static let surface2 = Color(red: 0.135, green: 0.145, blue: 0.172)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(red: 1.0, green: 0.478, blue: 0.270)
    static let accent2 = Color(red: 1.0, green: 0.760, blue: 0.290)
    static let audio = Color(red: 0.240, green: 0.780, blue: 0.620)
    static let textSecondary = Color.white.opacity(0.6)

    static let gradient = LinearGradient(
        colors: [accent, accent2],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Formate une durée en « m:ss » ou « m:ss.d ».
func formatTime(_ value: Double, tenths: Bool = false) -> String {
    let t = max(0, value.isFinite ? value : 0)
    let minutes = Int(t) / 60
    let seconds = Int(t) % 60
    if tenths {
        let d = Int((t * 10).rounded(.down)) % 10
        return String(format: "%d:%02d.%d", minutes, seconds, d)
    }
    return String(format: "%d:%02d", minutes, seconds)
}

/// Bouton de barre d'outils (icône + libellé sous l'icône).
struct BarButton: View {
    let icon: String
    let title: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 15))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(tint)
            .frame(minWidth: 56)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Bouton principal en dégradé.
struct AccentButton: View {
    let title: String
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.gradient))
        }
        .buttonStyle(.plain)
    }
}

/// Puce de choix rapide.
struct ChoiceChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .foregroundColor(selected ? .black : .white)
                .background(Capsule().fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.surface2)))
        }
        .buttonStyle(.plain)
    }
}

/// Titre de section de l'inspecteur.
struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Theme.textSecondary)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface2.opacity(0.6)))
    }
}

/// Ligne « libellé + curseur + valeur ».
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    var tint: Color = Theme.accent
    var onBegin: @MainActor () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(label)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(Theme.textSecondary)
            }
            Slider(value: $value, in: range) { editing in
                if editing { onBegin() }
            }
            .tint(tint)
            .controlSize(.small)
        }
    }
}

/// Curseur à deux poignées (début / fin). Un seul geste sur toute la piste :
/// la poignée la plus proche du clic est déplacée.
struct RangeSlider: View {
    @Binding var lower: Double
    @Binding var upper: Double
    let bounds: ClosedRange<Double>
    let minGap: Double
    var tint: Color = Theme.accent
    var onBegin: @MainActor () -> Void = {}
    var onChange: @MainActor (_ isLower: Bool) -> Void = { _ in }

    @State private var activeLower: Bool?
    private let thumb: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - thumb)
            let span = max(0.0001, bounds.upperBound - bounds.lowerBound)
            let xLower = CGFloat((lower - bounds.lowerBound) / span) * usable
            let xUpper = CGFloat((upper - bounds.lowerBound) / span) * usable

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.surface)
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                Rectangle()
                    .fill(tint)
                    .frame(width: max(0, xUpper - xLower), height: 4)
                    .offset(x: thumb / 2 + xLower)
                handle.offset(x: xLower)
                handle.offset(x: xUpper)
            }
            .frame(width: geo.size.width, height: thumb)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if activeLower == nil {
                            let dLower = abs(g.startLocation.x - (xLower + thumb / 2))
                            let dUpper = abs(g.startLocation.x - (xUpper + thumb / 2))
                            activeLower = dLower <= dUpper
                            onBegin()
                        }
                        let v = bounds.lowerBound + Double((g.location.x - thumb / 2) / usable) * span
                        if activeLower == true {
                            lower = min(max(bounds.lowerBound, v), upper - minGap)
                            onChange(true)
                        } else {
                            upper = max(min(bounds.upperBound, v), lower + minGap)
                            onChange(false)
                        }
                    }
                    .onEnded { _ in activeLower = nil }
            )
        }
        .frame(height: 16)
    }

    private var handle: some View {
        Circle()
            .fill(Color.white)
            .frame(width: thumb, height: thumb)
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }
}
