import NPCore
import NPTokens
import SwiftUI

/// A document's cover: its own picture when there is one, else a jacket drawn
/// from the title (`Tokens.coverFor`), the same on every device. Give it a
/// width; it is always 2:3. Decorative: the title stands beside or under it.
public struct CoverView: View {
    @Environment(\.npTheme) private var theme
    private let title: String
    private let author: String?
    private let picture: UIImage?

    public init(title: String, author: String? = nil, picture: UIImage? = nil) {
        self.title = title
        self.author = author
        self.picture = picture
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Color.clear
            .aspectRatio(CGFloat(2.0 / 3.0), contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    GeometryReader { geo in Jacket(cover: Tokens.coverFor(title), title: title, author: author, width: geo.size.width) }
                }
            }
            .clipShape(shape)
            .overlay { if theme.isLight { shape.strokeBorder(theme.onSurface.opacity(0.14), lineWidth: 1) } }
            .accessibilityHidden(true)
    }

    private struct Jacket: View {
        @Environment(\.npTheme) private var theme
        let cover: Cover
        let title: String
        let author: String?
        let width: CGFloat

        /// `n` units of the 200 × 300 box the cover is worked out in.
        private func at(_ n: Double) -> CGFloat { width * CGFloat(n / Cover.width) }

        var body: some View {
            let ink = Color(token: cover.ink)
            ZStack(alignment: .top) {
                Color(token: cover.background)
                Canvas { gc, _ in
                    gc.scaleBy(x: at(1), y: at(1))
                    for c in cover.circles {
                        let box = CGRect(x: c.x - c.radius, y: c.y - c.radius, width: 2 * c.radius, height: 2 * c.radius)
                        gc.stroke(Path(ellipseIn: box), with: .color(ink), lineWidth: c.width)
                    }
                    for l in cover.lines {
                        var path = Path()
                        for i in stride(from: 0, to: l.points.count - 1, by: 2) {
                            let p = CGPoint(x: l.points[i], y: l.points[i + 1])
                            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        gc.stroke(path, with: .color(ink), lineWidth: l.width)
                    }
                }
                .frame(height: at(Cover.artHeight))
                .clipped()
                .opacity(Cover.artOpacity)
                VStack(alignment: .leading, spacing: 0) {
                    // Part of the picture, so it grows with the cover and not
                    // with the text size; the words themselves stand beside it.
                    Text(title)
                        .font(.custom(theme.fontName(.displaySemi), fixedSize: at(21)))
                        .lineLimit(4)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if let author, !author.isEmpty {
                        Text(author).font(.custom(theme.fontName(.body), fixedSize: at(14))).lineLimit(1)
                    }
                }
                .foregroundStyle(ink)
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: at(Cover.artHeight + 12), leading: at(14), bottom: at(12), trailing: at(12)))
                .frame(width: width, height: at(Cover.height), alignment: .topLeading)
            }
        }
    }
}

/// The picture the reader left beside reading.json: the cover of what is
/// being read, there without a connection.
public enum ReadingCover {
    /// nil when it is another document's, or that one has none.
    public static func saved(for documentID: String) -> UIImage? {
        guard ReadingSnapshot.load()?.documentID == documentID,
              let data = try? Data(contentsOf: SharedContainer.url(ReadingSnapshot.coverName)) else { return nil }
        return UIImage(data: data)
    }
}

#Preview("Covers") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 16) {
        ForEach(["Correlation plenoptic imaging with entangled photons", "Quantum Light, Gently", "Notes 1", "Lab notes", "Optica", "b"],
                id: \.self) { CoverView(title: $0, author: "F. Di Lena") }
    }
    .padding()
    .npTheme(.classic)
}
