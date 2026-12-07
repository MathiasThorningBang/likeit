import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let markdown = UTType(importedAs: "net.daringfireball.markdown")
    static let jsonCanvas = UTType(importedAs: "org.jsoncanvas.canvas")
}

extension URL {
    /// A file's name as the app shows it: no extension, dashes as spaces and the first
    /// letter capitalized ("design-system.canvas" → "Design system"). Never for paths.
    var prettyName: String {
        let name = deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// What a project folder or board is named after: a `likeit/` design folder, and an
    /// older `likeit/likeit.canvas` in it, go by the folder they sit in ("landing/likeit" → landing).
    var namedAfter: URL {
        let folder = lastPathComponent == "likeit.canvas" ? deletingLastPathComponent() : self
        return folder.lastPathComponent == "likeit" ? folder.deletingLastPathComponent() : self
    }
}

struct FileEntry: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }
}

enum FolderScanner {
    /// The extensions Info.plist imports net.daringfireball.markdown with (UTImportedTypeDeclarations).
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown"]
    /// Shown read-only (HTMLViewerController).
    static let htmlExtensions: Set<String> = ["html", "htm"]
    /// JSON Canvas files (jsoncanvas.org), shown on a pan/zoom canvas (CanvasController).
    static let canvasExtensions: Set<String> = ["canvas"]
    /// Shown as a picture (ImageViewerController); the same list as the board's image nodes.
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "heic"]

    /// Edited as code (CodeEditorController). HTML is a page, not code.
    static let codeExtensions: Set<String> = [
        "css", "scss", "less", "js", "mjs", "cjs", "jsx", "ts", "tsx", "json", "yml", "yaml", "xml", "toml", "txt",
    ]

    static func isCode(_ url: URL) -> Bool {
        codeExtensions.contains(url.pathExtension.lowercased())
    }

    static func isHTML(_ url: URL) -> Bool {
        htmlExtensions.contains(url.pathExtension.lowercased())
    }

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Rendered from disk by their viewer: no text to read, edit or save.
    static func isRendered(_ url: URL) -> Bool {
        isHTML(url) || isImage(url)
    }

    static func isCanvas(_ url: URL) -> Bool {
        canvasExtensions.contains(url.pathExtension.lowercased())
    }

    /// A folder as the files sidebar shows it, in Finder's order: hidden files,
    /// dependencies and build output left out, five levels and 800 entries at most.
    static func tree(_ folder: URL) -> [FileNode] {
        var budget = 800
        func scan(_ dir: URL, depth: Int) -> [FileNode] {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            return items
                .filter { !["node_modules", "build", "dist", ".next", "out"].contains($0.lastPathComponent) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .compactMap { url in
                    guard budget > 0 else { return nil }
                    budget -= 1
                    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                    return FileNode(url: url, children: isDirectory ? (depth < 5 ? scan(url, depth: depth + 1) : []) : nil)
                }
        }
        return scan(folder, depth: 1)
    }

    static func scan(_ folder: URL) -> [FileEntry] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return contents
            .filter {
                let ext = $0.pathExtension.lowercased()
                return markdownExtensions.contains(ext) || htmlExtensions.contains(ext)
                    || canvasExtensions.contains(ext)
            }
            .map(FileEntry.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
