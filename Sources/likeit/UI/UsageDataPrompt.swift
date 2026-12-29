import AppKit
import SwiftUI

/// The question about usage data (#78; the "Brugsdata" frames on likeit/likeit.canvas):
/// asked once, over whatever is in front, and off until the answer is yes. Someone who
/// already used likeit is told it's new.
struct UsageDataPrompt: View {
    @ObservedObject var usage: UsageData

    private static let counted = [
        "When you open the app, and which version of likeit and macOS you're on",
        "Which parts of likeit you use, like annotations and live frames",
        "What kinds of files you open and edit (markdown, HTML, boards, images, code), not which files",
        "Roughly how big your boards are",
        "A random ID for this install, so your Mac only counts once",
    ]
    private static let neverSent = [
        "File, folder or project names",
        "Anything in your files: text, code, designs, notes",
        "Anything about your AI agent: prompts, usage, skills, MCP",
        "Your name, email or accounts",
        "Your IP address",
    ]

    private var intro: String {
        (usage.wasInUse ? "Until now likeit hasn't counted anything. We'd like to start, " : "We'd like to know how likeit gets used, ")
            + "so we can see what to build and fix next (that's the only reason). It goes through"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(usage.wasInUse ? "New: can we count how you use likeit?" : "Can we count how you use likeit?")
                        .font(.app(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    // Word by word, so the PostHog pill sits in the sentence and wraps with it.
                    WordFlow(spacing: 4.5, lineSpacing: 5) {
                        ForEach(Array(intro.split(separator: " ").enumerated()), id: \.offset) { _, word in
                            Text(word)
                        }
                        PostHogPill()
                        ForEach(Array(", and nothing is sent unless you say yes.".split(separator: " ").enumerated()), id: \.offset) { index, word in
                            // The comma belongs to the pill: no space before it.
                            Text(word).padding(.leading, index == 0 ? -4.5 : 0)
                        }
                    }
                    .font(.app(size: 16))
                    .foregroundStyle(Theme.secondaryForeground)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(intro + " PostHog, and nothing is sent unless you say yes.")
                    // The pill's button is inside the ignored children.
                    .accessibilityAction(named: "Open posthog.com") { NSWorkspace.shared.open(UsageData.posthog) }
                }
                HStack(alignment: .top, spacing: 12) {
                    list("What we count", Self.counted, icon: "checkmark", color: Color(hex: Brand.accentHex))
                    list("What we never send", Self.neverSent, icon: "xmark", color: Theme.mutedForeground)
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text("You can always change it in Settings.")
                        .font(.app(size: 16))
                        .foregroundStyle(Theme.secondaryForeground)
                    Spacer(minLength: 12)
                    PromptButton("No thanks", bordered: false) { usage.set(false) }
                        .keyboardShortcut(.cancelAction)
                    PromptButton("Yes, share usage data", bordered: true) { usage.set(true) }
                }
            }
            .padding(28)
            .frame(maxWidth: 780)
            // The shadow is the card's alone: on the stack it would fall from the buttons too.
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card).shadow(color: .black.opacity(0.24), radius: 32, y: 24))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            .padding(24)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func list(_ title: String, _ items: [String], icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.app(size: 13, weight: .semibold))
                .foregroundStyle(Theme.secondaryForeground)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: icon)
                            .font(.app(size: 11, weight: .bold))
                            .foregroundStyle(color)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                        Text(item)
                            .font(.app(size: 14))
                            .foregroundStyle(Theme.foreground)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
    }
}

/// PostHog's mark and name as a link to them.
private struct PostHogPill: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var hover = HoverState()

    private static func mark(_ name: String) -> NSImage? {
        Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Images").flatMap(NSImage.init(contentsOf:))
    }
    private static let light = mark("posthog")
    private static let dark = mark("posthog-dark")

    var body: some View {
        Button { NSWorkspace.shared.open(UsageData.posthog) } label: {
            HStack(spacing: 6) {
                if let mark = scheme == .dark ? Self.dark : Self.light {
                    Image(nsImage: mark)
                        .resizable()
                        .frame(width: 24, height: 13)
                }
                Text("PostHog")
                    .font(.app(size: 14, weight: .medium))
                    .foregroundStyle(Theme.foreground)
            }
            .padding(.leading, 6)
            .padding(.trailing, 9)
            .frame(height: 22)
            .background(Capsule().fill(hover.isHovered ? Theme.muted : Theme.background))
            .overlay(Capsule().strokeBorder(Theme.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help("posthog.com")
        .accessibilityLabel("PostHog, posthog.com")
    }
}

/// The question's two answers: a ghost button and a bordered one, neither in the accent.
private struct PromptButton: View {
    let title: String
    let bordered: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    init(_ title: String, bordered: Bool, action: @escaping () -> Void) {
        self.title = title
        self.bordered = bordered
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(size: 16, weight: .medium))
                .foregroundStyle(bordered || hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 8).fill(hover.isHovered ? Theme.muted : bordered ? Theme.background : .clear))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(bordered ? Theme.border : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .clickable(hover)
    }
}

/// Lays its views out like words in a paragraph: left to right, wrapping, each line
/// centered on its tallest view.
private struct WordFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private func lines(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var lines: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append((index, size))
            x += size.width + spacing
        }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let lines = lines(subviews, width: width)
        let height = lines.reduce(0) { $0 + ($1.map(\.size.height).max() ?? 0) } + CGFloat(lines.count - 1) * lineSpacing
        let widest = lines.map { $0.reduce(0) { $0 + $1.size.width } + CGFloat(max($0.count - 1, 0)) * spacing }.max() ?? 0
        return CGSize(width: width.isFinite ? width : widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(subviews, width: bounds.width) {
            let height = line.map(\.size.height).max() ?? 0
            var x = bounds.minX
            for item in line {
                subviews[item.index].place(at: CGPoint(x: x, y: y + (height - item.size.height) / 2),
                                           proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height + lineSpacing
        }
    }
}
