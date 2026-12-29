import AppKit
import SwiftUI

/// likeit design tokens mirrored from editor.html's :root (light) and its
/// prefers-color-scheme: dark block — keep the two in sync.
enum Theme {
    static let background = Color(light: 0xFFFFFF, dark: 0x181818)
    static let foreground = Color(light: 0x171717, dark: 0xFFFFFF)
    static let mutedForeground = Color(light: 0xA3A3A3, dark: 0x8A8A8A)
    static let secondaryForeground = Color(light: 0x525252, dark: 0xB4B4B4)
    static let border = Color(light: 0xE5E5E5, dark: 0x2E2E2E)
    static let card = Color(light: 0xFFFFFF, dark: 0x212121)
    static let muted = Color(light: 0xF5F5F5, dark: 0x2A2A2A)
    /// The chosen part of a segmented control, raised from its muted ground.
    static let selectedSegment = Color(light: 0xFFFFFF, dark: 0x3D3D3D)
    /// Title bar behind the tabs; the darkest chrome in dark mode.
    static let tabBar = Color(light: 0xF1F1F1, dark: 0x121212)

    /// File-type tags and Home's minimaps; same values as `--type-*` in
    /// likeit/screens/window/app.css. md is `--color-blue`.
    static func fileType(_ ext: String) -> Color {
        switch ext {
        case "html", "htm": Color(light: 0xC4621C, dark: 0xE8914F)
        case "canvas": Color(light: 0x6F52CC, dark: 0xA08AE8)
        case _ where FolderScanner.codeExtensions.contains(ext): Color(light: 0x2F8F5B, dark: 0x6FCF97)
        default: Color(light: 0x2E7AB5, dark: 0x5B9BD5)
        }
    }

    /// A tab group's color; same values as `--group-*` in likeit/screens/window/app.css.
    static func group(_ color: GroupColor) -> Color {
        switch color {
        case .teal: Color(light: 0x138A7A, dark: 0x3CC4AE)
        case .rose: Color(light: 0xC8416E, dark: 0xEC7AA0)
        case .amber: Color(light: 0xA87A0C, dark: 0xE0B448)
        case .slate: Color(light: 0x5F6B7A, dark: 0x9AA6B4)
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// The app's brand: one accent and one type family, the same in every web view and in
/// the native chrome. Not user settings.
enum Brand {
    /// Signal blue: buttons, selection, comment pins.
    static let accentHex: UInt32 = 0x2F6BFF
    /// Text on the accent, white in both themes (--color-on-primary in the web views).
    static let onAccentHex: UInt32 = 0xFFFFFF
    static let font = "Geist"
    static let monoFont = "Geist Mono"

    /// Geist and Geist Mono ship in the bundle (Fonts/); registered for this process
    /// before any window shows.
    static func registerFonts() {
        guard let dir = Bundle.module.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        let fonts = files.filter { $0.pathExtension == "woff2" } // not OFL.txt
        CTFontManagerRegisterFontsForURLs(fonts as CFArray, .process, nil)
    }
}

extension Font {
    /// Geist at a fixed size: what `.system(size:weight:)` was in the chrome.
    static func app(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(Brand.font, fixedSize: size).weight(weight)
    }

    static func appMono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(Brand.monoFont, fixedSize: size).weight(weight)
    }
}

@MainActor
final class ThemeSettings: ObservableObject {
    static let shared = ThemeSettings()

    @Published var appearance: AppearanceMode {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            applyAppearance()
        }
    }

    var accent: Color { Color(hex: Brand.accentHex) }

    private init() {
        appearance = UserDefaults.standard.string(forKey: "appearance").flatMap(AppearanceMode.init) ?? .system
    }

    func resetToDefaults() {
        appearance = .system
    }

    /// CSS custom properties for the editor web views.
    var cssVariables: [String: String] {
        [
            "--color-primary": String(format: "#%06x", Brand.accentHex),
            "--font-heading": "'\(Brand.font)', system-ui, sans-serif",
            "--font-body": "'\(Brand.font)', system-ui, sans-serif",
            "--font-mono": "'\(Brand.monoFont)', ui-monospace, monospace",
        ]
    }

    func applyAppearance() {
        NSApplication.shared.appearance = switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Resolves per appearance, so explicit light/dark overrides apply too.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
    }
}
