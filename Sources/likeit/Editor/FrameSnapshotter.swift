import AppKit
import CryptoKit
import ImageIO
import WebKit

/// Pictures of a board's HTML frames, which the canvas shows instead of the live pages
/// while zooming and when zoomed far out (`updateStill` in canvas.js). A hidden web view
/// renders them one at a time, offline and with the same runtime as the frames. They're
/// kept as files in the board's `.design/snapshots`, so a board opens with its pictures.
/// A picture is the whole page, as the board shows it: `vh` is the job's height
/// (`?lkvh=`), the picture as tall as the page, up to `maxPage`.
@MainActor
final class FrameSnapshotter: NSObject, WKNavigationDelegate {
    struct Job: Hashable {
        let path: String
        let width: Int
        let height: Int
    }

    /// Picture files for jobs, a batch at a time, with the height of the page they show.
    var onSnapshots: (([(job: Job, file: String, page: Int)]) -> Void)?
    /// A job no picture came of: the page didn't load, never settled, or couldn't be written.
    var onFailure: ((Job) -> Void)?
    /// Whether this one clears a folder of pictures not wanted for a week. Home's doesn't:
    /// it only asks for covers, so every other picture of a board would look unwanted.
    var prunes = true
    /// MAX_PAGE in canvas.js.
    private static let maxPage = 12000
    /// The most pixels in one picture. Part of its name: a change makes them again.
    private static let maxPixels = 4_000_000
    /// Beside it a small one (`-small.jpg`), which the board shows far out.
    private nonisolated static let smallPixels = 500_000

    /// Waiting jobs, nearest first, each with the stamp of the file state it should show.
    private var queue: [(job: Job, stamp: String)] = []
    private var current: (job: Job, stamp: String)?
    /// The current job's snapshot is being written: the page is done with, so the timeout
    /// and what the web view does no longer matter to it.
    private var isSaving = false
    /// Encodes and writes one picture at a time, whichever snapshotter it's from.
    private static let encoder = DispatchQueue(label: "likeit.pictures", qos: .userInitiated)
    /// The stamp each job was last wanted with: a picture of an older one isn't shown.
    private var latest: [Job: String] = [:]
    /// Counts loads, so a callback from an abandoned one is ignored.
    private var generation = 0
    private var directory = FileManager.default.temporaryDirectory
    private var prunedDirectories: Set<URL> = []
    private var webView: WKWebView?
    private var window: NSWindow?
    private var isOffline = false
    private var teardown: DispatchWorkItem?
    /// Pages are light on the board, whatever the app's theme.
    private static let appearance = NSAppearance(named: .aqua)

    /// The pictures the page wants, nearest first, in place of what was waiting. `stamp`
    /// names the state of the file, its tokens and the theme: a picture of the same stamp
    /// is already on disk.
    func want(_ jobs: [(job: Job, stamp: String)], in directory: URL) {
        self.directory = directory
        Self.prepareFolder(directory)
        let manager = FileManager.default
        var found: [(job: Job, file: String, page: Int)] = []
        queue = []
        for (job, stamp) in jobs {
            latest[job] = stamp
            let url = file(for: job, stamp: stamp)
            if manager.fileExists(atPath: url.path), manager.fileExists(atPath: Self.small(url).path) {
                // In use: prune() goes by when a picture was last wanted.
                for path in [url.path, Self.small(url).path] {
                    try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: path)
                }
                found.append((job, url.path, Self.pageHeight(of: url, width: job.width)))
            } else if current.map({ $0.job != job || $0.stamp != stamp }) ?? true {
                queue.append((job, stamp))
            }
        }
        if !found.isEmpty { onSnapshots?(found) }
        if prunes, prunedDirectories.insert(directory).inserted { prune(directory) }
        next()
    }

    private func file(for job: Job, stamp: String) -> URL {
        let digest = SHA256.hash(data: Data("\(job.path)|\(job.width)|\(job.height)|\(stamp)|\(PreviewRuntime.version)|\(Self.maxPixels)|\(Self.smallPixels)".utf8))
        let name = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(name).jpg")
    }

    /// Made (again, if something deleted it) and kept out of git.
    private nonisolated static func prepareFolder(_ directory: URL) {
        let manager = FileManager.default
        let ignore = directory.appendingPathComponent(".gitignore")
        if !manager.fileExists(atPath: ignore.path) {
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
            try? Data("*\n".utf8).write(to: ignore)
        }
    }

    /// Once per launch, after the first pictures wanted were found: rid of those not made
    /// or wanted for a week (files that changed since, frames since resized, other sizes).
    private func prune(_ directory: URL) {
        let manager = FileManager.default
        let weekAgo = Date().addingTimeInterval(-7 * 24 * 3600)
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.pathExtension == "jpg" {
            let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let date, date < weekAgo { try? manager.removeItem(at: file) }
        }
    }

    private func next() {
        guard current == nil, !queue.isEmpty else { return }
        guard let webView = prepare() else { return } // continues once the network rules are in
        teardown?.cancel()
        let entry = queue.removeFirst()
        current = entry
        generation += 1
        let size = NSSize(width: entry.job.width, height: entry.job.height)
        window?.setContentSize(size)
        webView.frame = NSRect(origin: .zero, size: size)
        var url = URLComponents()
        url.scheme = "mdfile"
        url.path = entry.job.path
        url.queryItems = [URLQueryItem(name: "v", value: entry.stamp), URLQueryItem(name: "lkvh", value: String(entry.job.height))]
        webView.load(URLRequest(url: url.url!))
        // A page that never settles (a script in a loop) mustn't hold up the rest.
        let started = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, generation == started, !isSaving, let job = current?.job else { return }
            close()
            onFailure?(job)
            next()
        }
    }

    /// The hidden web view, made on first use: nothing loads before the offline rules.
    private func prepare() -> WKWebView? {
        if let webView { return isOffline ? webView : nil }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: "mdfile")
        config.userContentController.addUserScript(WKUserScript(
            source: PreviewRuntime.script(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.appearance = Self.appearance
        // WebKit only draws a web view that is in a window: one far off screen.
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 100, height: 100),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = Self.appearance
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.ignoresMouseEvents = true
        // Off screen isn't enough: in a fullscreen Space the system moves the window into
        // view, and the page being pictured lay on top of the board.
        window.alphaValue = 0
        window.hasShadow = false
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.contentView = webView
        window.orderBack(nil)
        self.webView = webView
        self.window = window
        PreviewRuntime.blockNetwork(config.userContentController) { [weak self, weak webView] installed in
            // Fail closed: no pictures. Only for the web view this was asked for.
            guard let self, installed, webView != nil, webView === self.webView else { return }
            isOffline = true
            next()
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        let loaded = generation
        // Local @font-face files may still be loading after the load event, and WebKit
        // decodes large images while painting, off the main thread: a snapshot then shows
        // them blank. Sync decoding and a moment to paint make sure they're in (no
        // requestAnimationFrame: it never fires in a window off screen).
        // The same for pages inside the page (an <iframe> of another screen), which
        // didFinish doesn't wait for: their fonts and images too.
        let ready = """
        const docs = (doc) => [doc, ...[...doc.querySelectorAll('iframe')]
          .flatMap((f) => { try { return f.contentDocument ? docs(f.contentDocument) : [] } catch { return [] } })]
        const settle = async (doc) => {
          if (doc.readyState !== 'complete') await new Promise((r) => doc.defaultView.addEventListener('load', r, { once: true }))
          await doc.fonts.ready
          for (const img of doc.images) img.decoding = 'sync'
          await Promise.all([...doc.images].map((i) => i.decode().catch(() => {})))
        }
        await Promise.all(docs(document).map(settle))
        await new Promise((r) => setTimeout(r, 50))
        // Entrances (motion.js, CSS keyframes) never play off screen: show their end state.
        for (const doc of docs(document)) for (const a of doc.getAnimations()) { try { a.finish() } catch {} }
        return window.__lkPageHeight?.() ?? 0
        """
        webView.callAsyncJavaScript(ready, in: nil, in: .page) { [weak self] result in
            let page = (try? result.get()).flatMap { ($0 as? NSNumber)?.intValue } ?? 0
            self?.grow(to: page, loaded)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === self.webView, !isSaving { finish(nil, generation) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === self.webView, !isSaving { finish(nil, generation) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === self.webView, !isSaving { finish(nil, generation) }
    }

    /// The whole page in view before the picture: as tall as it measures. vh stays the job's
    /// height (preview-runtime.js), so the page doesn't change with it.
    private func grow(to page: Int, _ loaded: Int) {
        guard let webView, let job = current?.job, loaded == generation else { return }
        let height = min(max(page, job.height), Self.maxPage)
        guard height > job.height else { return capture(loaded) }
        let size = NSSize(width: job.width, height: height)
        window?.setContentSize(size)
        webView.frame = NSRect(origin: .zero, size: size)
        // A moment to lay out and paint at the new size.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.capture(loaded) }
    }

    private func capture(_ loaded: Int) {
        guard let webView, let job = current?.job, loaded == generation else { return }
        let config = WKSnapshotConfiguration()
        config.rect = webView.bounds
        // 640 wide (1280 on Retina): sharp for a desktop frame up to about 45 % zoom,
        // well past STILL_BELOW; soft only while zooming in closer. A long page is narrower,
        // so no picture is more than maxPixels: decoded, each costs four bytes a pixel.
        let scale = Double(window?.backingScaleFactor ?? 2)
        let aspect = Double(webView.bounds.height / max(webView.bounds.width, 1))
        let widest = (Double(Self.maxPixels) / max(aspect, 0.01)).squareRoot() / scale
        config.snapshotWidth = NSNumber(value: min(Double(job.width), 640, widest).rounded(.down))
        webView.takeSnapshot(with: config) { [weak self] image, _ in self?.save(image, loaded) }
    }

    /// Encoding and writing take tens of milliseconds, too long for the main thread. The job
    /// stays current meanwhile, so the next page only loads once this one is on disk.
    private func save(_ image: NSImage?, _ loaded: Int) {
        guard let entry = current, loaded == generation else { return }
        guard let image else { return finish(nil, loaded) }
        isSaving = true
        // Named here: `directory` may be another by the time it's written.
        let url = file(for: entry.job, stamp: entry.stamp)
        Self.encoder.async { [weak self] in
            let written = Self.write(image, to: url)
            DispatchQueue.main.async { self?.finish(written ? url : nil, loaded) }
        }
    }

    private nonisolated static func write(_ image: NSImage, to url: URL) -> Bool {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = jpegData(picture), let small = jpegData(shrunk(picture)) else { return false }
        prepareFolder(url.deletingLastPathComponent())
        return (try? small.write(to: Self.small(url), options: .atomic)) != nil
            && (try? data.write(to: url, options: .atomic)) != nil
    }

    /// Written even when the file changed meanwhile (it's named by its stamp), but only
    /// shown if it's still the state the page wants. No file: no picture came of the job.
    private func finish(_ file: URL?, _ loaded: Int) {
        guard let entry = current, loaded == generation else { return }
        if let file {
            if latest[entry.job] == entry.stamp {
                onSnapshots?([(entry.job, file.path, Self.pageHeight(of: file, width: entry.job.width))])
            }
        } else {
            onFailure?(entry.job)
        }
        isSaving = false
        current = nil
        if queue.isEmpty {
            // Idle: let the web view's process go after a while.
            teardown?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.close() }
            teardown = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        } else {
            next()
        }
    }

    private func close() {
        teardown?.cancel()
        teardown = nil
        current = nil
        generation += 1
        window?.close()
        window = nil
        webView = nil
        isOffline = false
    }

    /// The page's height from its picture's proportions, without decoding it.
    private static func pageHeight(of url: URL, width: Int) -> Int {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0 else { return 0 }
        return Int((Double(h) * Double(width) / Double(w)).rounded())
    }

    /// The small picture's file, next to the big one (canvas.js makes the same name).
    private nonisolated static func small(_ url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-small.jpg")
    }

    /// The picture at no more than `smallPixels`; itself if it's that small already.
    private nonisolated static func shrunk(_ image: CGImage) -> CGImage {
        let factor = (Double(smallPixels) / Double(max(image.width * image.height, 1))).squareRoot()
        guard factor < 1 else { return image }
        // The height from the width, so both pictures have the same proportions.
        let width = max(1, Int((Double(image.width) * factor).rounded()))
        let height = max(1, Int((Double(width) * Double(image.height) / Double(image.width)).rounded()))
        // The picture's own colors (Display P3 on such a screen), so the two look alike.
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    private nonisolated static func jpegData(_ cgImage: CGImage) -> Data? {
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }
}
