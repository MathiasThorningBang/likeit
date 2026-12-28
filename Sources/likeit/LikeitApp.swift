import SwiftUI

@main
struct LikeitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Brand.registerFonts()
    }

    var body: some Scene {
        Window("likeit", id: "main") {
            MainWindowView()
        }
        .defaultSize(width: 1050, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    AppModel.shared.session.showSettings = true
                    AppModel.shared.bringWindowFront()
                }
                .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New File") { AppModel.shared.newDocument() }
                    .keyboardShortcut("n")
                Button("New Board…") { AppModel.shared.newBoard() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Board from Next.js Project…") { AppModel.shared.newBoardFromProject() }
                Button("Open…") { AppModel.shared.openPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { AppModel.shared.saveActive() }
                    .keyboardShortcut("s")
                Button("Close File") { AppModel.shared.closeActive() }
                    .keyboardShortcut("w")
            }
            CommandGroup(replacing: .sidebar) {
                FilesMenuItem(session: AppModel.shared.session)
            }
            CommandMenu("Tabs") {
                Button("Home") { AppModel.shared.session.showHome() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                ForEach(1...9, id: \.self) { number in
                    Button("Tab \(number)") { AppModel.shared.session.activateTab(number) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
                }
            }
        }
    }
}

/// View > Show/Hide Files: the files sidebar's only switch.
private struct FilesMenuItem: View {
    @ObservedObject var session: SessionModel

    var body: some View {
        Button(session.showFiles ? "Hide Files" : "Show Files") { session.showFiles.toggle() }
            .keyboardShortcut("\\", modifiers: .command)
    }
}
