import Foundation

/// The size an .html file is shown at in its own tab: the tab's own, or a device's.
enum PageViewport: String, CaseIterable, Identifiable {
    case desktop, tablet, mobile

    var id: String { rawValue }

    /// In the page's own pixels; nil fills the tab. The sizes the skills design for.
    var size: CGSize? {
        switch self {
        case .desktop: nil
        case .tablet: CGSize(width: 768, height: 1024)
        case .mobile: CGSize(width: 390, height: 844)
        }
    }

    var label: String {
        switch self {
        case .desktop: "Desktop"
        case .tablet: "Tablet"
        case .mobile: "Mobile"
        }
    }

    var symbol: String {
        switch self {
        case .desktop: "display"
        case .tablet: "ipad"
        case .mobile: "iphone"
        }
    }
}

/// Where the parts of an .html tab go, from the top left: the page on its stage, and the
/// annotations panel beside the stage.
struct PageLayout: Equatable {
    static let panelWidth: CGFloat = 300
    /// Around a device: above it, at its sides, and below it, where the buttons are.
    static let margin: CGFloat = 24
    static let bottomMargin: CGFloat = 72

    let stage: CGRect
    let panel: CGRect
    let page: CGRect
    /// The web view's pageZoom: with it the page measures the device, however small it's drawn.
    let zoom: CGFloat

    init(tab: CGSize, viewport: PageViewport, showsPanel: Bool) {
        let panelWidth = showsPanel ? min(Self.panelWidth, tab.width) : 0
        stage = CGRect(x: 0, y: 0, width: tab.width - panelWidth, height: tab.height)
        panel = CGRect(x: stage.maxX, y: 0, width: panelWidth, height: tab.height)
        guard let device = viewport.size else {
            page = stage
            zoom = 1
            return
        }
        let room = CGSize(width: stage.width - 2 * Self.margin,
                          height: stage.height - Self.margin - Self.bottomMargin)
        // Never up, and never to nothing in a tab with no room.
        let fit = max(0.2, min(1, room.width / device.width, room.height / device.height))
        // Whole points, and the zoom from the width: a page a pixel off misses its breakpoint.
        let width = (device.width * fit).rounded(.down)
        zoom = width / device.width
        page = CGRect(x: ((stage.width - width) / 2).rounded(), y: Self.margin,
                      width: width, height: (device.height * zoom).rounded(.up))
    }
}
