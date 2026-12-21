// Rushes/Design/Theme.swift
// Couleurs, dégradés et petits utilitaires d'affichage communs à toute l'appli.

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

/// Bouton d'outil de la barre du bas (icône + libellé).
struct ToolButton: View {
    let icon: String
    let title: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .regular))
                    .frame(height: 24)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(width: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Conteneur commun des feuilles d'outils : titre + bouton de validation.
struct SheetContainer<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
            content
            Spacer(minLength: 0)
        }
        .padding(20)
        .foregroundStyle(.white)
    }
}

/// Puce de choix rapide (vitesses, formats…).
struct ChoiceChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .foregroundStyle(selected ? .black : .white)
                .background(Capsule().fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.surface2)))
        }
        .buttonStyle(.plain)
    }
}

/// Curseur à deux poignées (début / fin) pour rogner un clip.
struct RangeSlider: View {
    @Binding var lower: Double
    @Binding var upper: Double
    let bounds: ClosedRange<Double>
    let minGap: Double
    var onEditingChanged: (_ isLower: Bool) -> Void = { _ in }

    private let thumb: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - thumb)
            let span = max(0.0001, bounds.upperBound - bounds.lowerBound)
            let xLower = CGFloat((lower - bounds.lowerBound) / span) * usable
            let xUpper = CGFloat((upper - bounds.lowerBound) / span) * usable

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.surface2)
                    .frame(height: 6)
                    .padding(.horizontal, thumb / 2)
                Rectangle()
                    .fill(Theme.gradient)
                    .frame(width: max(0, xUpper - xLower), height: 6)
                    .offset(x: thumb / 2 + xLower)
                handle
                    .offset(x: xLower)
                    .gesture(
                        DragGesture(coordinateSpace: .named("range"))
                            .onChanged { g in
                                let v = bounds.lowerBound + Double((g.location.x - thumb / 2) / usable) * span
                                lower = min(max(bounds.lowerBound, v), upper - minGap)
                                onEditingChanged(true)
                            }
                    )
                handle
                    .offset(x: xUpper)
                    .gesture(
                        DragGesture(coordinateSpace: .named("range"))
                            .onChanged { g in
                                let v = bounds.lowerBound + Double((g.location.x - thumb / 2) / usable) * span
                                upper = max(min(bounds.upperBound, v), lower + minGap)
                                onEditingChanged(false)
                            }
                    )
            }
            .frame(height: thumb)
            .coordinateSpace(.named("range"))
        }
        .frame(height: 28)
    }

    private var handle: some View {
        Circle()
            .fill(.white)
            .frame(width: thumb, height: thumb)
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
    }
}
