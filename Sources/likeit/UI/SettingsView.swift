import SwiftUI

/// Settings as a page in the editor canvas (⌘, or the gear in the
/// tab bar). Choosing a tab closes it again.
struct SettingsView: View {
    @ObservedObject var theme = ThemeSettings.shared
    @ObservedObject var boards = BoardDefaults.shared
    @ObservedObject var agents = AgentModels.shared
    @ObservedObject var updates = UpdateChecker.shared
    @ObservedObject var usage = UsageData.shared
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Settings")
                        .font(.app(size: 28, weight: .bold))
                        .tracking(-0.4)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.secondaryForeground)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("Close settings (Esc)")
                    .accessibilityLabel("Close settings")
                }
                .padding(.bottom, 40)

                Text("Appearance")
                    .font(.app(size: 14, weight: .semibold))
                    .padding(.bottom, 12)

                SettingsCard {
                    SettingsRow("Mode") {
                        HStack(spacing: 12) {
                            ForEach(AppearanceMode.allCases) { mode in
                                ModeThumbnail(
                                    mode: mode,
                                    isSelected: theme.appearance == mode
                                ) {
                                    theme.appearance = mode
                                }
                            }
                        }
                    }
                    Rectangle().fill(Theme.border).frame(height: 1)
                    SettingsRow("Board in light") {
                        ShadePicker(shades: BoardDefaults.lightShades, selection: $boards.lightShade, page: Color(hex: 0xFFFFFF))
                    }
                    Rectangle().fill(Theme.border).frame(height: 1)
                    SettingsRow("Board in dark") {
                        ShadePicker(shades: BoardDefaults.darkShades, selection: $boards.darkShade, page: Color(hex: 0x3A3A3A))
                    }
                }
                .padding(.bottom, 16)

                Text("Boards from Next.js projects")
                    .font(.app(size: 14, weight: .semibold))
                    .padding(.top, 32)
                    .padding(.bottom, 12)

                SettingsCard {
                    SettingsRow("Viewports") {
                        HStack(spacing: 8) {
                            ForEach(BoardDefaults.viewports, id: \.name) { viewport in
                                // String(_:) keeps the width free of a locale's thousands separator.
                                Chip(title: "\(viewport.name) \(String(Int(viewport.width)))", isOn: boards.binding(viewport.name))
                            }
                        }
                    }
                }

                Text("Annotations for your agent")
                    .font(.app(size: 14, weight: .semibold))
                    .padding(.top, 32)
                    .padding(.bottom, 12)

                SettingsCard {
                    SettingsRow("Agent") {
                        Segmented(options: AgentModels.agents, selection: $agents.agent)
                    }
                    if agents.agent != "None" {
                        ForEach(AgentModels.tiers.indices, id: \.self) { i in
                            Rectangle().fill(Theme.border).frame(height: 1)
                            SettingsRow(AgentModels.tiers[i]) {
                                InlineField(placeholder: "Model", text: agents.binding(i))
                            }
                        }
                    }
                }

                Text(agents.agent == "None"
                     ? "Pick your agent, and copied annotations say which of its models fits the task."
                     : "Copied annotations end with a line telling your agent which model fits the task. Leave a model empty to skip it.")
                    .font(.app(size: 12))
                    .foregroundStyle(Theme.secondaryForeground)
                    .padding(.top, 8)

                Text("Usage data")
                    .font(.app(size: 14, weight: .semibold))
                    .padding(.top, 32)
                    .padding(.bottom, 12)

                SettingsCard {
                    SettingsRow("Share usage data", detail: "When you open the app and which parts of likeit you use. Never your files, your prompts or who you are.") {
                        Toggle("Share usage data", isOn: Binding(get: { usage.isOn == true }, set: { usage.set($0) }))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }
                    Rectangle().fill(Theme.border).frame(height: 1)
                    SettingsRow("What likeit sends", detail: "The whole list, and what we never send, is on likeit.website.") {
                        CardButton("See the list") { NSWorkspace.shared.open(UsageData.list) }
                    }
                }

                Text("It goes through [PostHog](https://posthog.com), and we only use it to see what to build and fix next. Turn it off and nothing more is sent.")
                    .font(.app(size: 12))
                    .foregroundStyle(Theme.secondaryForeground)
                    .tint(Theme.foreground)
                    .padding(.top, 8)

                Text("About")
                    .font(.app(size: 14, weight: .semibold))
                    .padding(.top, 32)
                    .padding(.bottom, 12)

                SettingsCard {
                    SettingsRow("likeit \(UpdateChecker.current)", detail: updateDetail) {
                        if case .ready = updates.install {
                            HStack(spacing: 8) {
                                CardButton("What's new") { updates.openChangelog() }
                                CardButton("Restart now") { updates.restartNow() }
                            }
                        } else if case .available = updates.status {
                            HStack(spacing: 8) {
                                CardButton("What's new") { updates.openChangelog() }
                                if updates.canUpdate {
                                    CardButton("Update") { updates.update() }
                                        .disabled(updates.isUpdating)
                                }
                            }
                        } else {
                            CardButton("Check for updates") { Task { await updates.checkNow() } }
                                .disabled(updates.status == .checking || (updates.updatesItself && updates.isUpdating))
                        }
                    }
                    if updates.updatesItself {
                        Rectangle().fill(Theme.border).frame(height: 1)
                        SettingsRow("Update automatically", detail: "Downloads new versions and installs them when you quit.") {
                            Toggle("Update automatically", isOn: Binding(get: { updates.updatesAutomatically }, set: { updates.updatesAutomatically = $0 }))
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                        }
                    }
                    Rectangle().fill(Theme.border).frame(height: 1)
                    SettingsRow("Command line", detail: "For likeit init and likeit show in a terminal.") {
                        InstallState(ok: AgentTools.commandLinked && AgentTools.onPath, text: AgentTools.commandLinked
                            ? (AgentTools.onPath ? "~/.local/bin/likeit" : "Add ~/.local/bin to your PATH")
                            : "Not installed")
                    }
                    Rectangle().fill(Theme.border).frame(height: 1)
                    SettingsRow("Agent skills", detail: "likeit-canvas, likeit-setup, likeit-docs and likeit-watch.") {
                        let folders = AgentTools.skillsInstalledIn
                        InstallState(ok: !folders.isEmpty, text: folders.isEmpty ? "Not installed" : folders.map { "~/" + $0 }.joined(separator: ", "))
                    }
                }

                HStack {
                    Spacer()
                    CardButton("Reset to defaults") {
                        theme.resetToDefaults()
                        boards.resetShades()
                    }
                }
                .padding(.top, 16)
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 32)
            .padding(.top, 72)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.foreground)
    }

    private var updateDetail: String {
        switch updates.install {
        case .running(let version):
            return updates.updatesItself ? "Downloading likeit \(version)…" : "Updating to likeit \(version). This takes a few minutes."
        case .ready(let version): return "likeit \(version) installs when you quit."
        case .failed(let message): return "Update failed: \(message)"
        case .idle: break
        }
        return switch updates.status {
        case .idle: "Checks for a new version at launch and once a day."
        case .checking: "Checking…"
        case .latest: "You have the latest version."
        case .available(let version): "likeit \(version) is out."
        case .failed(let message): message
        }
    }
}

/// A small bordered button, for actions inside Settings.
private struct CardButton: View {
    let title: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(size: 13, weight: .medium))
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(hover.isHovered ? Theme.muted : Theme.background))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .clickable(hover)
    }
}

/// Whether one of the app's agent tools is in place: a green dot, or a grey one and what's missing.
private struct InstallState: View {
    let ok: Bool
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(ok ? Color(light: 0x2F9E6B, dark: 0x6FCF97) : Theme.mutedForeground).frame(width: 8, height: 8)
            Text(text)
                .font(ok ? .appMono(size: 12) : .app(size: 13))
                .foregroundStyle(Theme.secondaryForeground)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 18)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.card)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(size: 14, weight: .medium))
                if let detail {
                    Text(detail)
                        .font(.app(size: 12))
                        .foregroundStyle(Theme.secondaryForeground)
                }
            }
            Spacer(minLength: 24)
            control
        }
        .padding(.vertical, 14)
    }
}

/// The board's greys as tiles with a page on them, as on a board, so the close shades
/// read apart; the chosen one has an accent ring and its name beside the row.
private struct ShadePicker: View {
    let shades: [String]
    @Binding var selection: String
    /// The page drawn on each tile: white on the light board, a dark card on the dark one.
    let page: Color

    private static let names = ["Lightest", "Light", "Medium", "Dark", "Darkest"]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(shades.enumerated()), id: \.element) { index, shade in
                Button { selection = shade } label: {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(hex: UInt32(shade.dropFirst(), radix: 16) ?? 0))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border, lineWidth: 1))
                        .overlay(
                            RoundedRectangle(cornerRadius: 2).fill(page)
                                .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                                .frame(width: 20, height: 15)
                        )
                        .frame(width: 44, height: 30)
                        .padding(2)
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selection == shade ? ThemeSettings.shared.accent : .clear, lineWidth: 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Self.names[index % Self.names.count])
                .accessibilityLabel("Board \(Self.names[index % Self.names.count])")
                .accessibilityAddTraits(selection == shade ? .isSelected : [])
            }
            Text(shades.firstIndex(of: selection).map { Self.names[$0 % Self.names.count] } ?? "")
                .font(.appMono(size: 12))
                .foregroundStyle(Theme.secondaryForeground)
                .frame(width: 64, alignment: .trailing)
        }
    }
}

/// Options on a grey track; the chosen one is a raised pill, not an accent fill.
private struct Segmented: View {
    let options: [String]
    @Binding var selection: String
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = selection == option
                Button { selection = option } label: {
                    Text(option)
                        .font(.app(size: 14, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? Theme.foreground : Theme.secondaryForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(light: 0xFFFFFF, dark: 0x3A3A3A))
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .clickable()
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

/// An on/off choice as a chip: filled with a tick when on, outlined when off.
private struct Chip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 6) {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.app(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(.app(size: 14, weight: isOn ? .medium : .regular))
            }
            .foregroundStyle(isOn ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(isOn ? Theme.muted : .clear))
            .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .clickable()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Text that reads as a value and only shows it's a field on hover or while editing.
private struct InlineField: View {
    let placeholder: String
    @Binding var text: String
    @StateObject private var hover = HoverState()
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.app(size: 14))
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(hover.isHovered || isFocused ? Theme.muted : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isFocused ? Theme.border : .clear, lineWidth: 1))
            .frame(width: 200)
            .onContinuousHover { phase in
                let inside = if case .active = phase { true } else { false }
                if hover.isHovered != inside { hover.isHovered = inside }
            }
            .animation(.easeOut(duration: 0.12), value: hover.isHovered || isFocused)
    }
}

/// Miniature window in the given mode; System is split light/dark.
private struct ModeThumbnail: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    switch mode {
                    case .light: MiniWindow(dark: false)
                    case .dark: MiniWindow(dark: true)
                    case .system:
                        MiniWindow(dark: false)
                        MiniWindow(dark: true)
                            .mask(HStack(spacing: 0) { Color.clear; Color.black })
                    }
                }
                .frame(width: 84, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                // The Dark miniature would vanish into the page in dark mode.
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.foreground.opacity(0.12), lineWidth: 1))
                .padding(3)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isSelected ? ThemeSettings.shared.accent : Theme.border, lineWidth: isSelected ? 2 : 1)
                )
                Text(mode.label)
                    .font(.app(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.foreground : Theme.secondaryForeground)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct MiniWindow: View {
    let dark: Bool

    var body: some View {
        let bg = Color(hex: dark ? 0x181818 : 0xFFFFFF)
        let side = Color(hex: dark ? 0x212121 : 0xF5F5F5)
        let line = Color(hex: dark ? 0x3A3A3A : 0xD4D4D4)
        HStack(spacing: 0) {
            side.frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(dark ? Color(hex: 0xFFFFFF) : Color(hex: 0x171717)).frame(width: 30, height: 4)
                Capsule().fill(line).frame(width: 44, height: 3)
                Capsule().fill(line).frame(width: 38, height: 3)
                Capsule().fill(ThemeSettings.shared.accent).frame(width: 20, height: 3)
            }
            .padding(.leading, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(bg)
        }
    }
}
