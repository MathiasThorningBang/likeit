import AppKit
import ImageIO

/// The pictures on Home's board cards: each board's first page, made by a `FrameSnapshotter`
/// of Home's own, so a board that was never opened has one too. One at a time, in the
/// board's `.design/snapshots` like the board's own pictures, named by the page file's
/// modification date: a changed page gets a new one the next time Home asks.
@MainActor
final class HomeCovers: ObservableObject {
    static let shared = HomeCovers()

    struct Cover {
        /// The top of the page, 640 pixels wide at most.
        let image: NSImage
        /// Taller than the card's sheet holds whole: it runs off the bottom.
        let isLong: Bool
    }

    /// A page of this height to its width, or less, lies whole on the card (1440 × 1024 does).
    nonisolated static let wholeRatio = 0.72

    @Published private(set) var covers: [BoardMap.Page: Cover] = [:]
    /// Pages no picture came of (a page that never settles, a file that's gone): their card
    /// shows the minimap. Asked again when the file changes.
    @Published private(set) var failed: Set<BoardMap.Page> = []

    private let snapshotter = FrameSnapshotter()
    private var waiting: [BoardMap.Page] = []
    private var current: (page: BoardMap.Page, stamp: String)?
    /// The state of the file each page was last pictured (or given up) in.
    private var stamps: [BoardMap.Page: String] = [:]
    /// Counts pictures asked for, so a late answer to an abandoned one is ignored.
    private var attempt = 0

    private init() {
        // Pages are light on the board, whatever the app's theme (CanvasController).
        snapshotter.appearance = NSAppearance(named: .aqua)
        snapshotter.prunes = false
        snapshotter.onSnapshots = { [weak self] found in self?.made(found) }
        snapshotter.onFailure = { [weak self] job in
            guard let self, let (page, stamp) = current, job.path == page.file.path else { return }
            done(page, stamp, nil)
        }
    }

    /// The pages Home shows, last opened first, in place of what was waiting.
    func want(_ pages: [BoardMap.Page]) {
        waiting = pages.filter { stamps[$0] != Self.stamp($0) && $0 != current?.page }
        next()
    }

    private static func stamp(_ page: BoardMap.Page) -> String {
        "home|" + (OpenDocument.modificationDate(page.file).map { String($0.timeIntervalSince1970) } ?? "-")
    }

    private func next() {
        guard current == nil, !waiting.isEmpty else { return }
        let page = waiting.removeFirst()
        let stamp = Self.stamp(page)
        current = (page, stamp)
        attempt += 1
        let started = attempt
        snapshotter.want([(.init(path: page.file.path, width: page.width, height: page.height), stamp)],
                         in: page.board.deletingLastPathComponent().appendingPathComponent(".design/snapshots"))
        // In case the snapshotter never answers.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, attempt == started, current != nil else { return }
            done(page, stamp, nil)
        }
    }

    private func made(_ found: [(job: FrameSnapshotter.Job, file: String, page: Int)]) {
        guard let (page, stamp) = current,
              let file = found.first(where: { $0.job.path == page.file.path })?.file else { return }
        // The picture is there: from here the timeout no longer applies.
        attempt += 1
        let started = attempt
        Task {
            let loaded = await Task.detached { Self.load(URL(fileURLWithPath: file)) }.value
            guard attempt == started else { return }
            done(page, stamp, loaded.map { Cover(image: NSImage(cgImage: $0.image, size: .zero), isLong: $0.isLong) })
        }
    }

    private func done(_ page: BoardMap.Page, _ stamp: String, _ cover: Cover?) {
        stamps[page] = stamp
        if let cover {
            covers[page] = cover
            failed.remove(page)
        } else if covers[page] == nil {
            failed.insert(page)
        }
        current = nil
        attempt += 1
        next()
    }

    private struct Loaded: @unchecked Sendable {
        let image: CGImage
        let isLong: Bool
    }

    /// The top of the picture, as much as a card shows, scaled down to a card's size.
    private nonisolated static func load(_ url: URL) -> Loaded? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let full = CGImageSourceCreateImageAtIndex(source, 0, nil), full.width > 0,
              let top = full.cropping(to: CGRect(x: 0, y: 0, width: full.width, height: min(full.height, full.width)))
        else { return nil }
        let isLong = Double(full.height) / Double(full.width) > wholeRatio
        let width = min(top.width, 640)
        let height = max(1, top.height * width / top.width)
        guard width < top.width,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return Loaded(image: top, isLong: isLong)
        }
        context.interpolationQuality = .high
        context.draw(top, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Loaded(image: context.makeImage() ?? top, isLong: isLong)
    }
}
