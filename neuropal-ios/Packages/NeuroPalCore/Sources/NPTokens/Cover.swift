import Foundation

// Covers for documents that have none, ported from packages/tokens/src/cover.js:
// the title on a coloured jacket under an interference pattern, all of it
// worked out from the title, so a document looks the same on every device.
// Fixtures/covers.json pins every number.

/// What to draw: circles and lines in the ink colour at 0.55, clipped to the
/// upper part of a 200 × 300 box; the title and the author go below them.
public struct Cover: Hashable, Sendable {
    public struct Circle: Hashable, Sendable {
        public let x: Double
        public let y: Double
        public let radius: Double
        public let width: Double
    }

    public struct Line: Hashable, Sendable {
        public let width: Double
        /// x, y, x, y, …
        public let points: [Double]
    }

    public static let width = 200.0
    public static let height = 300.0
    public static let artHeight = 158.0
    /// How strong the pattern is drawn.
    public static let artOpacity = 0.55

    /// Background and ink of each jacket; every pair reads at 7:1 or better.
    public static let jackets: [(name: String, background: String, ink: String)] = [
        ("Ink blue", "#17263F", "#F3E9D2"),
        ("Brick", "#752B20", "#FBEBDD"),
        ("Bottle green", "#1E3B32", "#EAF3E4"),
        ("Ochre", "#E0B04A", "#2A1E07"),
        ("Bone", "#EFE7D6", "#3A2A1A"),
        ("Plum", "#45243F", "#F8E4EE"),
        ("Slate", "#38444E", "#F1F4F5"),
        ("Sky", "#BFD5E2", "#13283A"),
    ]

    public let jacket: Int
    public let background: String
    public let ink: String
    public let circles: [Circle]
    public let lines: [Line]
}

public extension Tokens {
    /// FNV-1a over the UTF-16 units of the title, lower case, spaces made single.
    static func titleHash(_ title: String) -> UInt32 {
        var spaced: [UInt16] = []
        var gap = false
        for u in title.utf16 {
            if JS.isSpace(u) {
                gap = true
            } else {
                if gap && !spaced.isEmpty { spaced.append(0x20) }
                gap = false
                spaced.append(u)
            }
        }
        var h: UInt32 = 0x811C_9DC5
        for u in String(decoding: spaced, as: UTF16.self).lowercased().utf16 { h = (h ^ UInt32(u)) &* 0x0100_0193 }
        return h
    }

    static func coverFor(_ title: String) -> Cover {
        let h = titleHash(title)
        // Three numbers from 0 to 1.
        let a = Double((h >> 5) & 255) / 255
        let b = Double((h >> 13) & 255) / 255
        let c = Double((h >> 21) & 255) / 255
        let w = Cover.width
        let height = Cover.artHeight
        func r1(_ n: Double) -> Double { JS.round(n * 10) / 10 }
        var circles: [Cover.Circle] = []
        var lines: [Cover.Line] = []
        switch (h >> 3) % 4 {
        case 0: // two sources, side by side
            let step = 8 + 5 * a
            let y = height * (0.25 + 0.5 * b)
            let apart = 26 + 60 * c
            for x in [w / 2 - apart / 2, w / 2 + apart / 2] {
                var r = step
                while r < 190 {
                    circles.append(Cover.Circle(x: r1(x), y: r1(y), radius: r1(r), width: 1.4))
                    r += step
                }
            }
        case 1: // two slits: fringes under the envelope of one slit
            let n = 9 + 2 * Int(5 * a)
            let gap = w / Double(n)
            for i in 0..<n {
                let u = ((Double(i) + 0.5) / Double(n) - 0.5) * (2.2 + 1.6 * b) * .pi
                let envelope = abs(u) < 1e-9 ? 1 : pow(sin(u) / u, 2)
                let x = r1((Double(i) + 0.5) * gap)
                lines.append(Cover.Line(width: r1(max(0.6, gap * 0.78 * envelope.squareRoot())), points: [x, 0, x, height]))
            }
        case 2: // standing waves
            let rows = 7 + Int(5 * a)
            let nodes = Double(2 + Int(4 * b))
            for k in 0..<rows {
                let y0 = (Double(k) + 0.5) * height / Double(rows)
                let swing = height / Double(rows) * (0.3 + 0.6 * c) * cos(Double(k) / Double(max(1, rows - 1)) * .pi)
                var points: [Double] = []
                for i in 0...40 {
                    points.append(r1(Double(i) * w / 40))
                    points.append(r1(y0 + swing * sin(Double(i) / 40 * nodes * .pi)))
                }
                lines.append(Cover.Line(width: 1.6, points: points))
            }
        default: // two gratings, turned against each other
            let step = 7 + 5 * a
            let angle = 0.05 + 0.16 * b
            for turn in [angle, -angle] {
                let dx = tan(turn) * height
                var x = -40.0
                while x < w + 40 {
                    lines.append(Cover.Line(width: 1.3, points: [r1(x - dx / 2), 0, r1(x + dx / 2), height]))
                    x += step
                }
            }
        }
        let jacket = Int(h % UInt32(Cover.jackets.count))
        return Cover(jacket: jacket, background: Cover.jackets[jacket].background, ink: Cover.jackets[jacket].ink,
                     circles: circles, lines: lines)
    }
}
