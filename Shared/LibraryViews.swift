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
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(RelayTheme.mint)
                .frame(width: 46, height: 46)
                .background(RelayTheme.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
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
