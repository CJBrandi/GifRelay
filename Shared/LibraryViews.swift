import ImageIO
import SwiftUI

enum RelayTheme {
    static let canvas = Color(red: 0.075, green: 0.08, blue: 0.12)
    static let panel = Color(red: 0.12, green: 0.13, blue: 0.19)
    static let mint = Color(red: 0.64, green: 0.97, blue: 0.84)
    static let violet = Color(red: 0.67, green: 0.60, blue: 1)
}

struct RelayHeading: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 13) {
            Canvas { context, size in
                context.translateBy(x: 0.5, y: (size.height - 39) / 2)
                let ink = Color(red: 0.125, green: 0.118, blue: 0.157)
                let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                func card(x: CGFloat, y: CGFloat, color: Color) {
                    let rect = CGRect(x: x, y: y, width: 33, height: 28)
                    let path = Path(roundedRect: rect, cornerRadius: 8)
                    context.fill(path, with: .color(color))
                    context.stroke(path, with: .color(ink), style: stroke)
                }
                card(x: 2, y: 8, color: Color(red: 1, green: 0.714, blue: 0.824))
                card(x: 10, y: 3, color: Color(red: 0.6, green: 0.478, blue: 1))
                var arrow = Path()
                arrow.move(to: CGPoint(x: 19, y: 17))
                arrow.addLine(to: CGPoint(x: 34, y: 17))
                arrow.move(to: CGPoint(x: 28, y: 11))
                arrow.addLine(to: CGPoint(x: 34, y: 17))
                arrow.addLine(to: CGPoint(x: 28, y: 23))
                context.stroke(arrow, with: .color(ink), style: stroke)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.bold())
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
    }
}

struct GIFGrid: View {
    let entries: [GIFEntry]
    let library: GIFLibrary
    var select: ((GIFEntry) -> Void)? = nil

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108, maximum: 230), spacing: 9)], spacing: 9) {
            ForEach(entries) { entry in
                if let select {
                    Button { select(entry) } label: { tile(entry) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.title)
                        .accessibilityHint("Attaches the animated GIF")
                } else {
                    tile(entry).accessibilityLabel(entry.title)
                }
            }
        }
    }

    private func tile(_ entry: GIFEntry) -> some View {
        GIFThumbnail(url: library.url(for: entry))
            .frame(height: 104)
            .frame(maxWidth: .infinity)
            .background(RelayTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .bottomLeading) {
                Text("GIF").font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.white)
                    .padding(6)
                    .accessibilityHidden(true)
            }
            .help(entry.title)
    }
}

struct GIFThumbnail: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        GeometryReader { geometry in
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .task(id: url) {
            image = await Task.detached(priority: .utility) {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 320,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ]
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
        }
    }
}

struct RelayEmpty: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(RelayTheme.violet)
                .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 118)
    }
}
