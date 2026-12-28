import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// App-wide entry point: one session, one main window. Every "open" path —
/// Finder, ⌘O, drag — routes through `open(_:)`.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let session = SessionModel()

    /// Captured from the SwiftUI environment by the main window's root view;
    /// used to re-present the window after the user closed it.
    var showWindow: (() -> Void)?

    /// Open a markdown/HTML file or add a folder as a project.
    func open(_ url: URL) {
        open([url])
    }

    /// Open several items as one gesture — the window comes forward once.
    func open(_ urls: [URL]) {
        for url in urls {
            let url = url.standardizedFileURL
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                session.addProject(url)
                session.bumpProject(url)
            } else {
                session.select(url)
                session.bumpProject(url.deletingLastPathComponent())
            }
        }
        bringWindowFront()
    }

    /// `likeit show <file> [--node id]`, as likeit://show?file=…&node=…: a design on the board
    /// it's on. The nearest board with a frame for the file opens with that frame selected and
    /// in view; a .canvas opens at `node`. A file on no board opens in its own tab.
    func show(_ link: URL) {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let path = items.first(where: { $0.name == "file" })?.value else { return }
        let file = URL(fileURLWithPath: path).standardizedFileURL
        let node = items.first { $0.name == "node" }?.value
        let isBoard = file.pathExtension == "canvas"
        guard let board = isBoard ? file : PreviewNotes.board(showing: file) else { return open(file) }
        open(board)
        guard let doc = session.document(for: board),
              let canvas = session.editorPool.controller(for: doc) as? CanvasController else { return }
        canvas.show(isBoard ? nil : file, node: node)
    }

    /// The main window in front of everything: out of the Dock, on its own Space when it's
    /// fullscreen there, or made again after the user closed it. The app is activated too;
    /// ordering a window front in an app that isn't active shows nothing.
    func bringWindowFront() {
        if let window = session.window, window.isVisible || window.isMiniaturized {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            } else if !window.isOnActiveSpace, !window.styleMask.contains(.fullScreen) {
                // After fullscreen the system can leave the window on no Space at all, while
                // AppKit still calls it visible: ordering it front shows nothing. Taken off
                // and put back with `.moveToActiveSpace`, it comes to the Space in front.
                let behavior = window.collectionBehavior
                window.collectionBehavior.insert(.moveToActiveSpace)
                window.orderOut(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak window] in
                    window?.collectionBehavior = behavior
                }
            }
            window.makeKeyAndOrderFront(nil)
        } else {
            showWindow?()
        }
        NSApp.activate()
    }

    /// Puts a file's absolute path on the clipboard (for handing to AI
    /// agents) and confirms it with a toast.
    func copyPath(_ url: URL) {
        copy(url.path, toast: "Path copied")
    }

    func copy(_ string: String, toast: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        session.showToast(toast)
    }

    // MARK: - Menu commands

    func newDocument() {
        session.newDocument()
        bringWindowFront()
    }

    /// A new board is a project folder: <folder>.canvas, the starter tokens.css and an
    /// empty screens/, the layout skills/likeit-canvas expects. Opens in a tab.
    /// The save panel starts in `directory`, or next to the file in front.
    func newBoard(in directory: URL? = nil) {
        let panel = NSSavePanel()
        panel.title = "New Board"
        panel.prompt = "Create"
        panel.nameFieldLabel = "Folder:"
        panel.nameFieldStringValue = "Untitled board"
        panel.canCreateDirectories = true
        panel.directoryURL = directory ?? session.activeDoc?.url?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.path) else {
            session.showToast("\(folder.lastPathComponent) already exists")
            return
        }
        // The same template as `likeit init` (Templates/bin/likeit), the board named after the folder.
        let board = folder.appendingPathComponent(folder.lastPathComponent).appendingPathExtension("canvas")
        let template = Bundle.module.url(forResource: "project", withExtension: nil, subdirectory: "Templates")!
        do {
            try fm.copyItem(at: template, to: folder)
            if board.lastPathComponent != "likeit.canvas" {
                try fm.moveItem(at: folder.appendingPathComponent("likeit.canvas"), to: board)
            }
        } catch {
            session.showToast("Couldn't create the board")
            return
        }
        open([folder, board])
    }

    /// Home › Open an example board: the landing page example build.sh puts in the app,
    /// copied to ~/likeit-example the first time; after that the copy there opens, edits and all.
    func openExample() {
        let fm = FileManager.default
        let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent("likeit-example")
        if !fm.fileExists(atPath: folder.path) {
            guard let example = Bundle.main.resourceURL?.appendingPathComponent("example"),
                  (try? fm.copyItem(at: example, to: folder)) != nil else {
                session.showToast("Couldn't copy the example board")
                return
            }
            // Named after its folder, as New Board does.
            try? fm.moveItem(at: folder.appendingPathComponent("likeit.canvas"),
                             to: folder.appendingPathComponent("likeit-example.canvas"))
        }
        let boards = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "canvas" } ?? []
        open([folder] + boards.prefix(1))
    }

    /// A board of a Next.js project's pages, live from its dev server, in
    /// <project>/<project>.canvas: per static route its chosen viewports side by side, in
    /// a group named after the route when there's more than one; the pages left to right.
    /// On an existing board only pages it doesn't show yet are added, to the right.
    /// (Gaps match canvas.js: 80 between viewports, 40 group padding.)
    func newBoardFromProject() {
        let panel = NSOpenPanel()
        panel.title = "Board from Next.js Project"
        panel.prompt = "Make Board"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        let boxes = BoardDefaults.viewports.map { viewport in
            let box = NSButton(checkboxWithTitle: "\(viewport.name) \(Int(viewport.width))", target: nil, action: nil)
            box.state = BoardDefaults.shared.shown.contains(viewport.name) ? .on : .off
            return box
        }
        let accessory = NSStackView(views: [NSTextField(labelWithString: "Viewports:")] + boxes)
        accessory.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        panel.accessoryView = accessory
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK, let folder = panel.url?.standardizedFileURL else { return }
        let chosen = zip(BoardDefaults.viewports, boxes).filter { $0.1.state == .on }.map(\.0)
        guard !chosen.isEmpty else { return }
        guard let project = NextProject(folder) else {
            session.showToast("No next.config and app/ folder in \(folder.lastPathComponent)")
            return
        }

        let board = folder.appendingPathComponent(folder.lastPathComponent).appendingPathExtension("canvas")
        guard var canvas = Self.canvasToAddTo(board) else {
            let alert = NSAlert()
            alert.messageText = "Couldn't read \(board.lastPathComponent)"
            alert.informativeText = "It isn't valid JSON, so it's left as it is. Fix the file, then make the board again."
            alert.runModal()
            return
        }
        var nodes = canvas["nodes"] as? [[String: Any]] ?? []
        let number = { (node: [String: Any], key: String) in node[key] as? Double ?? 0 }
        let shown = Set(nodes.compactMap { $0["url"] as? String })
        var x = nodes.map { number($0, "x") + number($0, "width") + 240 }.max() ?? 0
        let y = nodes.map { number($0, "y") }.min() ?? 0
        var ids = Set(nodes.compactMap { $0["id"] as? String })
        let uniqueId = { (base: String) -> String in
            var id = base
            if ids.contains(id) { id += "-\(Int.random(in: 1000...9999))" }
            ids.insert(id)
            return id
        }
        var added = 0
        for page in project.pages {
            let url = project.origin + page.route
            guard !shown.contains(url) else { continue }
            let slug = page.route == "/" ? "home" : page.route.dropFirst().replacingOccurrences(of: "/", with: "-")
            let grouped = chosen.count > 1
            let pad = grouped ? 40.0 : 0
            var frameX = x + pad
            var height = 0.0
            for viewport in chosen {
                nodes.append(["id": uniqueId("page-\(slug)" + (viewport.name == "Desktop" ? "" : "-" + viewport.name.lowercased())),
                              "type": "link", "url": url, "x": frameX, "y": y + pad,
                              "width": viewport.width, "height": viewport.height])
                frameX += viewport.width + 80
                height = max(height, viewport.height)
            }
            let width = frameX - 80 + pad - x
            if grouped {
                nodes.insert(["id": uniqueId("group-\(slug)"), "type": "group", "label": page.route,
                              "x": x, "y": y, "width": width, "height": height + pad * 2], at: 0)
            }
            x += width + 240
            added += 1
        }
        canvas["nodes"] = nodes
        if added > 0 {
            guard let data = try? JSONSerialization.data(withJSONObject: canvas, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
                  (try? data.write(to: board, options: .atomic)) != nil else {
                session.showToast("Couldn't write \(board.lastPathComponent)")
                return
            }
        }
        // With only dynamic routes, a new board was never written: there's none to open.
        open(FileManager.default.fileExists(atPath: board.path) ? [folder, board] : [folder])
        var notes: [String] = []
        if added == 0 { notes.append("No new pages") }
        if project.dynamicCount > 0 {
            notes.append("\(project.dynamicCount) dynamic route\(project.dynamicCount == 1 ? "" : "s") skipped")
        }
        if !notes.isEmpty { session.showToast(notes.joined(separator: " · ")) }
    }

    /// What Board from Next.js Project adds pages to: the board's JSON, or an empty one if
    /// there's no board yet. Nil for a board that can't be read, which is never written over.
    nonisolated static func canvasToAddTo(_ board: URL) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: board.path) else { return ["nodes": [Any](), "edges": [Any]()] }
        guard let data = try? Data(contentsOf: board) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.markdown, .html, .jsonCanvas]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    func saveActive() {
        session.saveActive()
    }

    func closeActive() {
        session.closeActive()
    }

    // MARK: - Termination

    /// Flushes everything; prompts once if content would be lost (unsaved
    /// drafts, failed writes). Returns false if the user cancelled quitting.
    func prepareToTerminate() -> Bool {
        session.flushAll()
        let unsaved = session.dirtyDocs
        return unsaved.isEmpty || session.confirmDiscard(unsaved)
    }
}

/// Which viewports a new board from a Next.js project shows its pages at, and the
/// boards' background in light and dark (Settings).
@MainActor
final class BoardDefaults: ObservableObject {
    static let shared = BoardDefaults()
    static let viewports: [(name: String, width: Double, height: Double)] = [
        ("Desktop", 1440, 900), ("Tablet", 768, 1024), ("Mobile", 390, 844),
    ]
    /// Greys for the board behind the frames; the defaults are the tokens' muted.
    static let lightShades = ["#f5f5f5", "#ebebeb", "#e0e0e0", "#d4d4d4", "#c8c8c8"]
    static let darkShades = ["#333333", "#2a2a2a", "#212121", "#181818", "#0f0f0f"]
    static let defaultLight = lightShades[0]
    static let defaultDark = darkShades[1]

    @Published var shown: Set<String> {
        didSet { UserDefaults.standard.set(Array(shown), forKey: "boardViewports") }
    }
    @Published var lightShade: String {
        didSet { UserDefaults.standard.set(lightShade, forKey: "boardLight") }
    }
    @Published var darkShade: String {
        didSet { UserDefaults.standard.set(darkShade, forKey: "boardDark") }
    }

    private init() {
        shown = Set(UserDefaults.standard.stringArray(forKey: "boardViewports") ?? Self.viewports.map(\.name))
        // Only a listed shade: the value ends up in the canvas page's script.
        lightShade = UserDefaults.standard.string(forKey: "boardLight").flatMap { Self.lightShades.contains($0) ? $0 : nil } ?? Self.defaultLight
        darkShade = UserDefaults.standard.string(forKey: "boardDark").flatMap { Self.darkShades.contains($0) ? $0 : nil } ?? Self.defaultDark
    }

    func resetShades() {
        lightShade = Self.defaultLight
        darkShade = Self.defaultDark
    }

    func binding(_ name: String) -> Binding<Bool> {
        Binding(get: { self.shown.contains(name) },
                set: { on in if on { self.shown.insert(name) } else { self.shown.remove(name) } })
    }
}

/// The user's coding agent and up to three of its models, large to light. Copied
/// annotations end with a line telling the agent which model fits which size of task.
/// `likeit watch` (Templates/bin/likeit, modelLine) says the same: keep the two in step.
@MainActor
final class AgentModels: ObservableObject {
    static let shared = AgentModels()
    static let agents = ["None", "Claude", "Codex"]
    static let tiers = ["Large and complex tasks", "Standard work", "Light style changes"]
    static let defaults = ["Claude": ["Opus 5.5", "Sonnet 5.5", "Haiku 5.5"], "Codex": ["Astra 6", "Sol 6.1", "Luna 6"]]

    @Published var agent: String {
        didSet { UserDefaults.standard.set(agent, forKey: "agent") }
    }
    /// Each agent's own models, so switching agent and back keeps what the user typed.
    @Published var models: [String: [String]] {
        didSet { UserDefaults.standard.set(models, forKey: "agentModels") }
    }

    private init() {
        agent = UserDefaults.standard.string(forKey: "agent").flatMap { Self.agents.contains($0) ? $0 : nil } ?? "None"
        let stored = UserDefaults.standard.dictionary(forKey: "agentModels") as? [String: [String]] ?? [:]
        models = stored.filter { $0.value.count == Self.tiers.count }
    }

    /// The chosen agent's models: what the user typed, else its defaults.
    var current: [String] {
        models[agent] ?? Self.defaults[agent] ?? Array(repeating: "", count: Self.tiers.count)
    }

    func binding(_ tier: Int) -> Binding<String> {
        Binding(get: { self.current[tier] },
                set: { model in var list = self.current; list[tier] = model; self.models[self.agent] = list })
    }

    func appendModelLine(to text: String) -> String {
        guard agent != "None" else { return text }
        let named = zip(Self.tiers, current).compactMap { tier, model -> (String, String)? in
            let model = model.trimmingCharacters(in: .whitespaces)
            return model.isEmpty ? nil : (tier, model)
        }
        switch named.count {
        case 0: return text
        case 1: return text + "\n\nUse \(named[0].1) for this task, via a subagent if you can't switch."
        default:
            let tiers = named.map { "\($0.0): \($0.1)." }.joined(separator: " ")
            return text + "\n\nUse the right model for the task, via a subagent if you can't switch. " + tiers
        }
    }
}
