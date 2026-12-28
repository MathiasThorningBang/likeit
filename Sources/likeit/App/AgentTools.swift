import Foundation

/// What the app gives coding agents: its skills and the `likeit` command in ~/.local/bin.
/// Installed at launch, and again when a build brings new ones.
enum AgentTools {
    /// The skills build.sh puts in the app, each with a `.likeit-version` stamp.
    private static var bundledSkills: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("skills")
    }

    static var command: URL {
        Bundle.module.url(forResource: "likeit", withExtension: nil, subdirectory: "Templates/bin")!
    }

    static let commandLink = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin/likeit")

    /// Off the main thread: it's file copying, and nothing waits for it.
    static func install() {
        DispatchQueue.global(qos: .utility).async {
            installSkills()
            linkCommand()
        }
    }

    /// Where agents look for skills: ~/.claude/skills (Claude Code, OpenCode, Cursor) and
    /// the shared ~/.agents/skills (Codex, Gemini CLI, Cursor, OpenCode).
    static let skillFolders = [".claude/skills", ".agents/skills"]

    /// A skill is replaced when its stamp differs from the app's. A symlinked skill is
    /// someone's own setup (a checkout, say) and is left alone.
    private static func installSkills() {
        let fm = FileManager.default
        guard let source = bundledSkills,
              let names = try? fm.contentsOfDirectory(atPath: source.path) else { return }
        for folder in skillFolders {
            installSkills(names, from: source, to: fm.homeDirectoryForCurrentUser.appendingPathComponent(folder))
        }
    }

    private static func installSkills(_ names: [String], from source: URL, to skills: URL) {
        let fm = FileManager.default
        for name in names where !name.hasPrefix(".") {
            let from = source.appendingPathComponent(name)
            let to = skills.appendingPathComponent(name)
            let stamp = { (url: URL) in try? String(contentsOf: url.appendingPathComponent(".likeit-version"), encoding: .utf8) }
            if (try? fm.destinationOfSymbolicLink(atPath: to.path)) != nil { continue }
            guard stamp(from) != stamp(to) else { continue }
            try? fm.createDirectory(at: skills, withIntermediateDirectories: true)
            try? fm.removeItem(at: to)
            try? fm.copyItem(at: from, to: to)
        }
    }

    /// ~/.local/bin/likeit points at the script in this app; a link to another copy is moved over.
    private static func linkCommand() {
        let fm = FileManager.default
        let target = command.path
        if (try? fm.destinationOfSymbolicLink(atPath: commandLink.path)) == target { return }
        guard mayLink(at: commandLink) else { return }
        try? fm.createDirectory(at: commandLink.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: commandLink)
        try? fm.createSymbolicLink(atPath: commandLink.path, withDestinationPath: target)
    }

    /// Only nothing, or a link to some likeit's script (that app may be gone), is replaced,
    /// never a file or another link someone put there.
    static func mayLink(at link: URL) -> Bool {
        let fm = FileManager.default
        if let destination = try? fm.destinationOfSymbolicLink(atPath: link.path) {
            return destination.hasSuffix("/Templates/bin/likeit")
        }
        return !fm.fileExists(atPath: link.path)
    }

    /// Settings › About: the command links to this app's script.
    static var commandLinked: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: commandLink.path)) == command.path
    }

    /// Settings › About: the agents' skill folders that hold this app's skills.
    static var skillsInstalledIn: [String] {
        let fm = FileManager.default
        return skillFolders.filter { folder in
            fm.fileExists(atPath: fm.homeDirectoryForCurrentUser
                .appendingPathComponent(folder).appendingPathComponent("likeit-canvas/SKILL.md").path)
        }
    }

    /// Whether a shell finds `likeit` by name: ~/.local/bin is on the login shell's PATH.
    /// Apps don't get that PATH, so this reads the shells' usual startup files instead.
    static var onPath: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [".zshenv", ".zshrc", ".zprofile", ".bash_profile", ".bashrc", ".profile"].contains { name in
            let text = (try? String(contentsOf: home.appendingPathComponent(name), encoding: .utf8)) ?? ""
            return text.contains(".local/bin")
        }
    }
}
