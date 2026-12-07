import Foundation

/// The four colors a tab group can wear (`Theme.group`).
enum GroupColor: String, Codable, CaseIterable {
    case teal, rose, amber, slate
}

/// The open tabs from one project folder, in tab order. Groups make themselves:
/// a tab belongs to its file's project folder (`FileTreeModel.root(for:)`), or a
/// folder above it the user grouped it with (`SessionModel.liftedGroups`).
struct TabGroup: Identifiable {
    let folder: URL
    var docs: [OpenDocument]
    var name: String
    var color: GroupColor
    var isFolded: Bool
    /// The folder's own name, shown as "Named after its folder" and given back on reset.
    var defaultName: String { folder.namedAfter.prettyName }
    var id: URL { folder }
}

/// What the user set on a group, by folder path. A nil name is the folder's own.
struct GroupSettings: Codable {
    var name: String?
    var color: GroupColor
}

/// The files sidebar's level: every project with open tabs, or one project's folder.
enum SidebarLevel {
    case projects, folder
}
