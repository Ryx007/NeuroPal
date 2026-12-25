import NPCore
import SwiftUI

// Small drawing pieces shared by Home, Pal's sheet and the widgets (NPDay is
// the module all three link; see PalFigure.swift).

/// The shape cue next to every state, so a state never relies on colour
/// alone: okay = circle, a bit off = triangle, overwhelmed = square
/// (StateGlyph.jsx, 12×12 view box).
public struct StateGlyphShape: Shape {
    public let shape: StateShape
    public init(_ shape: StateShape) { self.shape = shape }

    public func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 12
        let o = CGPoint(x: rect.midX - 6 * k, y: rect.midY - 6 * k)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * k, y: o.y + y * k) }
        var path = Path()
        switch shape {
        case .circle:
            path.addEllipse(in: CGRect(origin: p(1, 1), size: CGSize(width: 10 * k, height: 10 * k)))
        case .triangle:
            path.move(to: p(6, 1))
            path.addLine(to: p(11.5, 11))
            path.addLine(to: p(0.5, 11))
            path.closeSubpath()
        case .square:
            path.addRect(CGRect(origin: p(1, 1), size: CGSize(width: 10 * k, height: 10 * k)))
        }
        return path
    }
}

/// A state's glyph, filled.
public struct StateGlyph: View {
    public let shape: StateShape
    public let color: Color
    public var size: CGFloat

    public init(_ state: NervousState, color: Color, size: CGFloat = 12) {
        self.shape = state.shape
        self.color = color
        self.size = size
    }

    public var body: some View {
        StateGlyphShape(shape).fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}
