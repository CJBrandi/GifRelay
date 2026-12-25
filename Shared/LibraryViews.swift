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
    var inMessages = false
    var select: ((GIFEntry) -> Void)? = nil

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108, maximum: 230), spacing: 9)], spacing: 9) {
            ForEach(entries) { entry in
                if let select {
                    Button { select(entry) } label: { tile(entry) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.title)
                        .accessibilityHint("Attaches the GIF")
                } else {
                    tile(entry).accessibilityLabel(entry.title)
                }
            }
        }
    }

    private func tile(_ entry: GIFEntry) -> some View {
        GIFThumbnail(url: library.url(for: entry), inMessages: inMessages)
            .frame(height: 104)
            .frame(maxWidth: .infinity)
            .background(RelayTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .bottomLeading) {
                if !inMessages {
                    Text("GIF").font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .help(entry.title)
    }
}

// Lazy grids retain cells beyond the viewport. Remove the playback subtree there
// so its task, decoded frame, and image source are released together.
struct VisibleThumbnail<Content: View>: View {
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Color.clear
            .overlay {
                if visible && phase != .background { content() }
            }
            .onGeometryChange(for: Bool.self) { proxy in
                guard let viewport = proxy.bounds(of: .scrollView) else { return true }
                return viewport.intersects(CGRect(origin: .zero, size: proxy.size))
            } action: { visible = $0 }
    }
}

struct GIFThumbnail: View {
    let url: URL
    var inMessages = false
    @State private var visible = false

    var body: some View {
        if inMessages {
            // Messages owns the extension lifecycle. Always draw a poster, even
            // if SwiftUI reports a background scene or visibility is delayed.
            if #available(iOS 18, macOS 15, *) {
                InlineImage(url: url, mode: .fill, playback: visible ? .messages : .poster)
                    .id(url)
                    .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
            } else {
                InlineImage(url: url, mode: .fill, playback: .messages).id(url)
            }
        } else {
            VisibleThumbnail {
                InlineImage(url: url, mode: .fill).id(url)
            }
        }
    }
}

struct InlineImage: View {
    let url: URL
    @Environment(\.scenePhase) private var phase
    let mode: ContentMode
    enum Playback { case standard, poster, messages }
    var playback: Playback = .standard
    @State private var frame: CGImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geometry in
            if let frame {
                Image(decorative: frame, scale: 1)
                    .resizable().aspectRatio(contentMode: mode)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Preview unavailable")
            } else {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onDisappear {
            if playback != .standard { frame = nil }
        }
        .task(id: playback == .standard ? phase : (playback == .messages ? .active : .inactive)) {
            if playback == .poster && frame != nil { return }
            #if os(macOS)
            if phase != .active && frame != nil { return }
            #endif
            do {
                var deferAnimation = playback == .messages
                if deferAnimation && frame != nil {
                    deferAnimation = false
                    try await Task.sleep(for: .milliseconds(180))
                }
                let decoder = FrameDecoder()
                let count = try await decoder.open(url)
                var index = 0
                while !Task.isCancelled {
                    let start = ContinuousClock.now
                    let (image, next, delay) = try await decoder.frame(at: index, count: count, compact: playback != .standard)
                    try Task.checkCancellation()
                    frame = image
                    guard count > 1, playback != .poster else { return }
                    if deferAnimation {
                        deferAnimation = false
                        try await Task.sleep(for: .milliseconds(180))
                    }
                    #if os(macOS)
                    guard phase == .active else { return }
                    #endif
                    index = next
                    try await Task.sleep(until: start + .seconds(delay), clock: .continuous)
                }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private actor FrameDecoder {
    private var source: CGImageSource?

    func open(_ url: URL) throws -> Int {
        try Task.checkCancellation()
        source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        guard let source, CGImageSourceGetCount(source) > 0 else { throw LibraryError.invalidGIF }
        return CGImageSourceGetCount(source)
    }

    func frame(at index: Int, count: Int, compact: Bool) throws -> (CGImage, Int, Double) {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: compact ? 200 : 280,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
        else { throw LibraryError.invalidGIF }
        guard count > 1 else { return (image, 0, 0) }
        // Combine short delays without decoding every intervening frame or skipping a whole loop.
        let interval = compact ? 0.125 : 0.08
        var duration = 0.0
        var next = index
        repeat {
            duration += delay(source, at: next)
            next += 1
        } while duration < interval && next < count && next - index < count - 1
        return (image, next % count, max(interval, duration))
    }

    private func delay(_ source: CGImageSource, at index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
        let timing = props?["{GIF}"] as? [String: Any] ?? props?["{WebP}"] as? [String: Any]
            ?? props?["{PNG}"] as? [String: Any]
        let delay = timing?["UnclampedDelayTime"] as? Double ?? timing?["DelayTime"] as? Double ?? 0.1
        return delay.isFinite && delay >= 0.011 ? min(60, delay) : 0.1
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
