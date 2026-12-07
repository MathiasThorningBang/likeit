import AppKit
import Combine
import SwiftUI

struct Project: Identifiable {
    let folderURL: URL
    var files: [FileEntry]
    var id: URL { folderURL }
    var name: String { folderURL.lastPathComponent }
}

/// A file the user opened or activated, newest first in `SessionModel.recents`.
struct RecentFile: Codable, Identifiable {
    let url: URL
    var date: Date
    var id: URL { url }
}

/// The main window's state: the persistent list of project folders, their
/// .md files, and the documents opened from them. Projects accumulate as
/// files/folders are opened and survive relaunches.
@MainActor
final class SessionModel: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published private(set) var openDocs: [OpenDocument] = []
    /// The document in its tab. Nil shows the home tab.
    @Published private(set) var activeDoc: OpenDocument?
    /// Newest first, for the home tab. Persisted across launches.
    @Published private(set) var recents: [RecentFile] = []

    /// Names the user gave tabs, by file path. Only the tab changes, never the file:
    /// a board refers to its pages by file name.
    @Published private(set) var tabTitles = UserDefaults.standard.dictionary(forKey: "tabTitles") as? [String: String] ?? [:]
    /// The files sidebar on the left of every tab. Remembered across launches.
    @Published var showFiles = UserDefaults.standard.object(forKey: "showFiles") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showFiles, forKey: "showFiles") }
    }

    /// Settings shown in the editor canvas instead of the active document.
    @Published var showSettings = false

    /// Names and colors of tab groups, by folder path. Remembered across launches.
    @Published private(set) var groupSettings: [String: GroupSettings] = UserDefaults.standard.data(forKey: "tabGroups")
        .flatMap { try? JSONDecoder().decode([String: GroupSettings].self, from: $0) } ?? [:]
    /// Groups showing only their name; their tabs are hidden.
    @Published private(set) var foldedGroups: Set<URL> = []
    @Published var sidebarLevel: SidebarLevel = .folder
    /// Folders the user grouped with their parent folder ("Group with parent folder"),
    /// by path. Remembered across launches.
    @Published private(set) var liftedGroups: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "liftedGroups") ?? [])
    /// Folders inside a project the user made groups of their own ("New Group from
    /// Folder"), by path. Remembered across launches.
    @Published private(set) var ownGroups: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "ownGroups") ?? [])
    /// Each tab's group folder: its base root, raised past lifted folders. Drafts have none.
    private var groupFolders: [UUID: URL] = [:]
    /// Each tab's project folder (`FileTreeModel.root(for:)`). Finding it reads the
    /// disk, so it's kept per document and grouping again starts from it.
    private var baseRoots: [UUID: URL] = [:]

    let editorPool = EditorPool()

    /// Each open file keeps its web view for instant switching; past this many,
    /// the least recently used hidden ones are released. Text and autosave live
    /// in OpenDocument, so only the view and its undo history go.
    private static let liveEditorLimit = 8
    private var recentDocs: [OpenDocument] = []

    /// Transient confirmation shown by the main window (e.g. "Path copied").
    @Published private(set) var toast: String?
    private var toastTask: Task<Void, Never>?
    /// Word and token count of the active file. The tab bar doesn't show it any more,
    /// but it is still kept current while the file changes.
    @Published private(set) var stats = ""
    private var statsSubscription: AnyCancellable?

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private static let projectsDefaultsKey = "projectFolders"
    private static let recentsDefaultsKey = "recentFiles"
    private static let recentsLimit = 50

    weak var window: NSWindow? {
        didSet {
            // Tabs are drawn in the app's own tab bar — never let macOS tab the window.
            window?.tabbingMode = .disallowed
            updateWindowChrome()
        }
    }

    init() {
        var isDirectory: ObjCBool = false
        projects = (UserDefaults.standard.stringArray(forKey: Self.projectsDefaultsKey) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDirectory) && isDirectory.boolValue }
            .map { Project(folderURL: $0, files: []) }
        persistProjects() // prune folders that no longer exist

        // Scanning folders reads the disk, so it runs off the main actor. The folders show
        // at once and their files fill in when the scan returns.
        let folders = projects.map(\.folderURL)
        Task { [weak self] in
            let scanned = await Task.detached { folders.map { FolderScanner.scan($0) } }.value
            guard let self else { return }
            let filesByFolder = Dictionary(zip(folders, scanned), uniquingKeysWith: { $1 })
            for index in projects.indices {
                if let files = filesByFolder[projects[index].folderURL] { projects[index].files = files }
            }
        }

        let stored = UserDefaults.standard.data(forKey: Self.recentsDefaultsKey)
            .flatMap { try? JSONDecoder().decode([RecentFile].self, from: $0) } ?? []
        // Folders were renamed from local-canvas to likeit: follow the rename, drop what's gone.
        let revived = stored.compactMap { recent -> RecentFile? in
            if FileManager.default.fileExists(atPath: recent.url.path) { return recent }
            let components = recent.url.pathComponents.map { $0 == "local-canvas" ? "likeit" : $0 }
            let moved = URL(fileURLWithPath: NSString.path(withComponents: components))
            guard FileManager.default.fileExists(atPath: moved.path) else { return nil }
            return RecentFile(url: moved, date: recent.date)
        }
        // A moved file can also have a newer entry under its new path; keep the first (newest).
        recents = revived.reduce(into: [RecentFile]()) { result, recent in
            if !result.contains(where: { $0.url == recent.url }) { result.append(recent) }
        }
        persistRecents()

        // Agents edit open files on disk: one cheap modification-date check per file per second.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                openDocs.forEach { $0.syncWithDisk() }
            }
        }
    }

    func addProject(_ folder: URL) {
        let key = canonical(folder)
        guard !projects.contains(where: { $0.folderURL == key }) else { return }
        projects.insert(Project(folderURL: key, files: FolderScanner.scan(key)), at: 0)
        persistProjects()
    }

    /// Most-recently-opened project goes to the top. Called for opens from
    /// outside the app (Finder, ⌘O, drag) — clicks on the home tab deliberately don't
    /// reorder, so groups stay put while you browse them.
    func bumpProject(_ folder: URL) {
        let key = canonical(folder)
        guard let index = projects.firstIndex(where: { $0.folderURL == key }), index != 0 else { return }
        projects.insert(projects.remove(at: index), at: 0)
        persistProjects()
    }

    /// Removes the project from the home tab (files on disk are untouched) and
    /// closes its open documents.
    func removeProject(_ folder: URL) {
        guard projects.contains(where: { $0.folderURL == folder }) else { return }
        let closing = openDocs.filter { doc in
            guard let url = doc.url else { return false }
            return canonical(url.deletingLastPathComponent()) == folder
        }
        // A failed write leaves the text only in memory; keep the project instead of losing it.
        guard closing.map({ $0.flush() }).allSatisfy({ $0 }) else { return }
        projects.removeAll { $0.folderURL == folder }
        persistProjects()
        discard(closing)
    }

    /// Takes a project card off the home tab: the folders under it and its recent
    /// files. The files stay on disk; opening one brings the card back.
    func removeFromHome(_ folder: URL) {
        let path = folder.standardizedFileURL.path
        for project in projects where project.folderURL.path == path || project.folderURL.path.hasPrefix(path + "/") {
            removeProject(project.folderURL)
        }
        recents.removeAll { $0.url.path.hasPrefix(path + "/") }
        persistRecents()
    }

    /// Rescans project folders, publishing only if something actually changed —
    /// this runs on every window focus, and a wholesale array swap would make
    /// the home tab visibly rebuild.
    func refreshFiles() {
        let rescanned = projects.map { Project(folderURL: $0.folderURL, files: FolderScanner.scan($0.folderURL)) }
        if !rescanned.elementsEqual(projects, by: { $0.files == $1.files }) {
            projects = rescanned
        }
        // Renamed or deleted outside the app: drop clean documents. A dirty one stays
        // open (flush won't recreate the old file) until it's saved elsewhere or closed.
        let gone = openDocs.filter { doc in
            guard let url = doc.url else { return false }
            return !doc.isDirty && !FileManager.default.fileExists(atPath: url.path)
        }
        if !gone.isEmpty { discard(gone) }
        let existing = recents.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if existing.count != recents.count {
            recents = existing
            persistRecents()
        }
    }

    func document(for url: URL) -> OpenDocument? {
        let target = url.standardizedFileURL
        return openDocs.first { $0.url?.standardizedFileURL == target }
    }

    func select(_ url: URL) {
        addProject(url.deletingLastPathComponent())
        if let existing = document(for: url) {
            guard existing !== activeDoc else { return }
            activeDoc?.flush()
            activate(existing)
            return
        }
        guard let text = FolderScanner.isRendered(url) ? "" : (try? String(contentsOf: url, encoding: .utf8)) else {
            OpenDocument.presentReadFailure(url)
            return
        }
        activeDoc?.flush()
        let doc = OpenDocument(url: url, text: text)
        openDocs.insert(doc, at: joinGroup(doc, url: url))
        activate(doc)
        UsageData.shared.opened(url, text: text)
    }

    func newDocument() {
        activeDoc?.flush()
        let doc = OpenDocument()
        openDocs.append(doc)
        activate(doc)
    }

    func activate(_ doc: OpenDocument) {
        activeDoc = doc
        // Never land in a hidden tab: ⌘1–9, the sidebar and likeit show unfold its group.
        if let folder = groupFolders[doc.id], foldedGroups.contains(folder) { foldedGroups.remove(folder) }
        showSettings = false
        recentDocs.removeAll { $0 === doc }
        recentDocs.append(doc)
        recentDocs.dropLast(Self.liveEditorLimit).forEach { editorPool.close($0.id) }
        if let url = doc.url { noteRecent(url) }
        updateWindowChrome()
    }

    /// Flushes the current document, then shows `doc` in its tab.
    func focus(_ doc: OpenDocument) {
        activeDoc?.flush()
        showSettings = false
        activate(doc)
    }

    /// ⌘1…⌘9: the nth open document's tab.
    func activateTab(_ number: Int) {
        guard openDocs.indices.contains(number - 1) else { return }
        focus(openDocs[number - 1])
    }

    /// An empty or unchanged title gives the tab its file name back.
    func setTabTitle(_ title: String, for url: URL) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = url.deletingPathExtension().lastPathComponent
        tabTitles[url.path] = trimmed.isEmpty || trimmed == fileName ? nil : trimmed
        UserDefaults.standard.set(tabTitles, forKey: "tabTitles")
    }

    /// Dragging a tab: one place left (-1) or right (+1), within its group. False at
    /// either end of the group.
    @discardableResult
    func moveTab(_ doc: OpenDocument, by step: Int) -> Bool {
        guard let from = openDocs.firstIndex(where: { $0 === doc }), openDocs.indices.contains(from + step),
              groupFolders[openDocs[from + step].id] == groupFolders[doc.id] else { return false }
        openDocs.swapAt(from, from + step)
        return true
    }

    // MARK: Tab groups

    /// Groups in tab order, each where its first tab is. Drafts are in none.
    var tabGroups: [TabGroup] {
        var folders: [URL] = []
        var docs: [URL: [OpenDocument]] = [:]
        for doc in openDocs {
            guard let folder = groupFolders[doc.id] else { continue }
            if docs[folder] == nil { folders.append(folder) }
            docs[folder, default: []].append(doc)
        }
        return folders.map { folder in
            TabGroup(folder: folder, docs: docs[folder] ?? [], name: groupName(folder), color: groupColor(folder), isFolded: foldedGroups.contains(folder))
        }
    }

    /// Untitled drafts: no folder yet, so no group. They sit after the groups.
    var ungroupedDocs: [OpenDocument] {
        openDocs.filter { groupFolders[$0.id] == nil }
    }

    /// The folder of the group `doc` is in; nil for a draft.
    func groupFolder(for doc: OpenDocument) -> URL? {
        groupFolders[doc.id]
    }

    func group(for doc: OpenDocument) -> TabGroup? {
        groupFolders[doc.id].flatMap { folder in tabGroups.first { $0.folder == folder } }
    }

    /// The name the user gave the group, else its folder's.
    func groupName(_ folder: URL) -> String {
        groupSettings[folder.path]?.name ?? folder.namedAfter.prettyName
    }

    func groupColor(_ folder: URL) -> GroupColor {
        groupSettings[folder.path]?.color ?? .slate
    }

    /// Moves a whole group past its neighbouring group, one group per step. False at either end.
    @discardableResult
    func moveGroup(_ folder: URL, by step: Int) -> Bool {
        var groups = tabGroups
        guard let from = groups.firstIndex(where: { $0.folder == folder }), groups.indices.contains(from + step) else { return false }
        groups.insert(groups.remove(at: from), at: from + step)
        openDocs = groups.flatMap(\.docs) + ungroupedDocs
        return true
    }

    /// Clicking a group's name folds it, or unfolds it. Folding the active tab's group
    /// shows the most recently used tab outside it, else Home.
    func toggleFold(_ folder: URL) {
        if foldedGroups.contains(folder) {
            foldedGroups.remove(folder)
            return
        }
        foldedGroups.insert(folder)
        guard let active = activeDoc, groupFolders[active.id] == folder else { return }
        if let next = recentDocs.last(where: { !isHidden($0) }) { focus(next) } else { showHome() }
    }

    /// An empty name, or the folder's own, gives the group its folder's name back.
    func renameGroup(_ folder: URL, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var settings = settings(for: folder)
        settings.name = trimmed.isEmpty || trimmed == folder.namedAfter.prettyName ? nil : trimmed
        groupSettings[folder.path] = settings
        persistGroupSettings()
    }

    func setGroupColor(_ folder: URL, _ color: GroupColor) {
        var settings = settings(for: folder)
        settings.color = color
        groupSettings[folder.path] = settings
        persistGroupSettings()
    }

    /// Group menu › Close N tabs. Asks first if any has unsaved text.
    func closeGroup(_ folder: URL) {
        let closing = openDocs.filter { groupFolders[$0.id] == folder }
        closing.forEach { $0.flush() }
        let dirty = closing.filter(\.isDirty)
        guard dirty.isEmpty || confirmDiscard(dirty) else { return }
        discard(closing)
    }

    /// Projects level: shows the group's most recently used tab.
    func focusGroup(_ folder: URL) {
        guard let doc = recentDocs.last(where: { groupFolders[$0.id] == folder })
            ?? openDocs.first(where: { groupFolders[$0.id] == folder }) else { return }
        focus(doc)
    }

    /// "Group with parent folder" is offered unless the parent is the disk or the home folder.
    func canLiftGroup(_ folder: URL) -> Bool {
        let up = folder.deletingLastPathComponent()
        return up.path != folder.path && up.path != "/" && up != canonical(FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Group menu › Group with parent folder: the group's tabs join its parent folder's group.
    /// A folder made its own group goes back into the group it came from.
    func liftGroup(_ folder: URL) {
        guard canLiftGroup(folder) else { return }
        if ownGroups.remove(folder.path) == nil { liftedGroups.insert(folder.path) }
        regroup()
    }

    /// Sidebar › New Group from Folder: tabs under `folder` leave their group for one of its own.
    func makeGroup(_ folder: URL) {
        ownGroups.insert(canonical(folder).path)
        regroup()
    }

    /// Lifted subfolders whose tabs are in this group, one level down: what
    /// "Split into subfolders" gives their own groups back.
    func splittableFolders(_ folder: URL) -> Set<String> {
        var out: Set<String> = []
        for doc in openDocs where groupFolders[doc.id] == folder {
            guard var dir = baseRoots[doc.id] else { continue }
            while liftedGroups.contains(dir.path), canLiftGroup(dir) {
                let up = dir.deletingLastPathComponent()
                if up == folder { out.insert(dir.path) }
                dir = up
            }
        }
        return out
    }

    /// Group menu › Split into subfolders: undoes "Group with parent folder" one level.
    func splitGroup(_ folder: URL) {
        let split = splittableFolders(folder)
        guard !split.isEmpty else { return }
        liftedGroups.subtract(split)
        regroup()
    }

    /// The group folder for a base root: up past every lifted folder, then down to
    /// the nearest folder of its own between there and the file.
    private func resolveGroup(_ base: URL, file: URL?) -> URL {
        var dir = base
        while liftedGroups.contains(dir.path), canLiftGroup(dir) { dir = dir.deletingLastPathComponent() }
        var inner = file.map { canonical($0.deletingLastPathComponent()) }
        while let folder = inner, folder.path.hasPrefix(dir.path + "/") {
            if ownGroups.contains(folder.path) { return folder }
            inner = folder.deletingLastPathComponent()
        }
        return dir
    }

    /// After a lift or split: every tab's group again (no disk reads), groups kept
    /// together in order of their first tab, drafts last. A new group stays folded
    /// only if all its tabs were hidden; the active tab never ends up hidden.
    private func regroup() {
        UserDefaults.standard.set(liftedGroups.sorted(), forKey: "liftedGroups")
        UserDefaults.standard.set(ownGroups.sorted(), forKey: "ownGroups")
        let wasHidden = Set(openDocs.filter(isHidden).map(\.id))
        let oldFolders = Set(groupFolders.values)
        for doc in openDocs {
            if let base = baseRoots[doc.id] { groupFolders[doc.id] = resolveGroup(base, file: doc.url) }
        }
        var folded: Set<URL> = []
        for group in tabGroups {
            if oldFolders.contains(group.folder) {
                if foldedGroups.contains(group.folder) { folded.insert(group.folder) }
            } else {
                if group.docs.allSatisfy({ wasHidden.contains($0.id) }) { folded.insert(group.folder) }
                assignColor(group.folder)
            }
        }
        if let active = activeDoc, let folder = groupFolders[active.id] { folded.remove(folder) }
        foldedGroups = folded
        openDocs = tabGroups.flatMap(\.docs) + ungroupedDocs
    }

    /// A folder without settings gets the first color no other open group wears,
    /// else the next one round the four again.
    private func assignColor(_ folder: URL) {
        guard groupSettings[folder.path] == nil else { return }
        let groups = tabGroups.filter { $0.folder != folder }
        let used = Set(groups.filter { groupSettings[$0.folder.path] != nil }.map(\.color))
        let color = GroupColor.allCases.first { !used.contains($0) }
            ?? GroupColor.allCases[groups.count % GroupColor.allCases.count]
        groupSettings[folder.path] = GroupSettings(name: nil, color: color)
        persistGroupSettings()
    }

    private func isHidden(_ doc: OpenDocument) -> Bool {
        groupFolders[doc.id].map(foldedGroups.contains) ?? false
    }

    /// Puts `doc` in its folder's group and returns where its tab goes: after the
    /// group's last tab, or for a new group after all groups (drafts stay last).
    private func joinGroup(_ doc: OpenDocument, url: URL) -> Int {
        let base = canonical(FileTreeModel.root(for: url))
        baseRoots[doc.id] = base
        let folder = resolveGroup(base, file: url)
        assignColor(folder)
        let others = openDocs.filter { $0 !== doc }
        let index = others.lastIndex { groupFolders[$0.id] == folder }.map { $0 + 1 }
            ?? others.lastIndex { groupFolders[$0.id] != nil }.map { $0 + 1 }
            ?? 0
        groupFolders[doc.id] = folder
        return index
    }

    private func settings(for folder: URL) -> GroupSettings {
        groupSettings[folder.path] ?? GroupSettings(name: nil, color: groupColor(folder))
    }

    private func persistGroupSettings() {
        UserDefaults.standard.set(try? JSONEncoder().encode(groupSettings), forKey: "tabGroups")
    }

    /// Home tab: no document in view. Open documents stay open in their tabs.
    func showHome() {
        activeDoc?.flush()
        showSettings = false
        activeDoc = nil
        updateWindowChrome()
    }

    /// ⌘W: closes Settings if shown, else the active document, else the window.
    func closeActive() {
        if showSettings {
            showSettings = false
            return
        }
        guard let doc = activeDoc else {
            window?.performClose(nil)
            return
        }
        close(doc)
    }

    /// Closes one document's tab. Asks first if it has unsaved text.
    func close(_ doc: OpenDocument) {
        doc.flush()
        guard !doc.isDirty || confirmDiscard([doc]) else { return }
        discard([doc])
    }

    /// Tab context menu: keeps `doc` and closes every other tab.
    func closeOthers(_ doc: OpenDocument) {
        let others = openDocs.filter { $0 !== doc }
        others.forEach { $0.flush() }
        let dirty = others.filter(\.isDirty)
        guard dirty.isEmpty || confirmDiscard(dirty) else { return }
        focus(doc)
        discard(others)
    }

    /// Most recent first, one entry per file, capped at `recentsLimit`.
    private func noteRecent(_ url: URL) {
        recents.removeAll { $0.url == url }
        recents.insert(RecentFile(url: url, date: .now), at: 0)
        recents = Array(recents.prefix(Self.recentsLimit))
        persistRecents()
    }

    /// ⌘S: untitled documents get the save panel, saved documents just flush
    /// ahead of the autosave debounce.
    func saveActive() {
        guard let doc = activeDoc else { return }
        if doc.url == nil {
            guard doc.saveAs(defaultDirectory: projects.first?.folderURL), let url = doc.url else { return }
            addProject(url.deletingLastPathComponent())
            // The draft now has a folder: its tab moves into that group.
            let index = joinGroup(doc, url: url)
            openDocs.removeAll { $0 === doc }
            openDocs.insert(doc, at: index)
            noteRecent(url)
            refreshFiles()
            updateWindowChrome()
        } else {
            doc.flush()
        }
    }

    func flushAll() {
        openDocs.forEach { $0.flush() }
    }

    /// Documents that would lose content if dropped now: unsaved untitled
    /// drafts and documents whose last write failed or whose file vanished.
    var dirtyDocs: [OpenDocument] {
        openDocs.filter(\.isDirty)
    }

    /// Drops documents and their web views; the most recently used remaining
    /// document becomes active if the active one went. Callers flush first.
    private func discard(_ docs: [OpenDocument]) {
        let ids = Set(docs.map(\.id))
        openDocs.removeAll { ids.contains($0.id) }
        recentDocs.removeAll { ids.contains($0.id) }
        ids.forEach(editorPool.close)
        ids.forEach { groupFolders[$0] = nil; baseRoots[$0] = nil }
        let open = Set(groupFolders.values)
        if !foldedGroups.isSubset(of: open) { foldedGroups.formIntersection(open) }
        if let active = activeDoc, ids.contains(active.id) {
            // Not a tab in a folded group: it would be hidden.
            activeDoc = recentDocs.last { !isHidden($0) }
            updateWindowChrome()
        }
    }

    /// Asks before dropping text that only exists in memory. True = go ahead.
    func confirmDiscard(_ docs: [OpenDocument]) -> Bool {
        let alert = NSAlert()
        alert.messageText = docs.count == 1
            ? "Do you want to save \(docs[0].displayName)?"
            : "Do you want to save \(docs.count) documents?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return docs.allSatisfy { doc in
                guard doc.saveAs(defaultDirectory: projects.first?.folderURL), let url = doc.url else { return false }
                addProject(url.deletingLastPathComponent())
                return true
            }
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func canonical(_ folder: URL) -> URL {
        folder.standardizedFileURL.resolvingSymlinksInPath()
    }

    private func persistProjects() {
        UserDefaults.standard.set(projects.map(\.folderURL.path), forKey: Self.projectsDefaultsKey)
    }

    private func persistRecents() {
        UserDefaults.standard.set(try? JSONEncoder().encode(recents), forKey: Self.recentsDefaultsKey)
    }

    private func updateWindowChrome() {
        stats = ""
        statsSubscription = activeDoc.flatMap { doc in
            doc.isHTML || doc.isImage || doc.isCanvas || doc.isCode ? nil : doc.$text.sink { [weak self] text in
                let stats = OpenDocument.stats(for: text)
                if self?.stats != stats { self?.stats = stats }
            }
        }
        guard let window else { return }
        window.title = activeDoc?.displayName ?? "likeit"
        window.representedURL = activeDoc?.url
    }
}
