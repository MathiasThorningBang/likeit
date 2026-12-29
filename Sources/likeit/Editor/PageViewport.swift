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
/// annotations panel beside the stage, or over it in a tab too narrow for both.
struct PageLayout: Equatable {
    static let panelWidth: CGFloat = 300
    /// Around a device: above it, at its sides, and below it, where the buttons are.
    static let margin: CGFloat = 24
    static let bottomMargin: CGFloat = 72
    /// Room for the buttons at their smallest.
    static let narrowestStage: CGFloat = 220

    let stage: CGRect
    let panel: CGRect
    let panelIsOver: Bool
    let page: CGRect
    /// The web view's pageZoom: with it the page measures the device, however small it's drawn.
    let zoom: CGFloat

    init(tab: CGSize, viewport: PageViewport, showsPanel: Bool) {
        let panelWidth = showsPanel ? min(Self.panelWidth, tab.width) : 0
        panelIsOver = showsPanel && tab.width - panelWidth < Self.narrowestStage
        stage = CGRect(x: 0, y: 0, width: panelIsOver ? tab.width : tab.width - panelWidth, height: tab.height)
        panel = CGRect(x: tab.width - panelWidth, y: 0, width: panelWidth, height: tab.height)
        guard let device = viewport.size else {
            page = stage
            zoom = 1
            return
        }
        let room = CGSize(width: stage.width - 2 * Self.margin,
                          height: stage.height - Self.margin - Self.bottomMargin)
        // Never up, and never to nothing in a tab with no room.
        let fit = max(0.2, min(1, room.width / device.width, room.height / device.height))
        // A whole width, and the zoom from it: a page a pixel off misses its breakpoint. WebKit
        // cuts a web view's height to whole points too, so of the widths just under the fit,
        // the one whose height is nearest a whole number.
        let widest = (device.width * fit).rounded(.down)
        let excess = { (width: CGFloat) in
            let height = device.height * width / device.width
            return ((height - 0.0001).rounded(.up) - height) / width
        }
        let width = (0..<8).map { widest - CGFloat($0) }.min { excess($0) < excess($1) }!
        // A hair under, or some widths come out as 389.99 px and WebKit says 389.
        zoom = width == device.width ? 1 : width / device.width * 0.999999
        page = CGRect(x: ((stage.width - width) / 2).rounded(), y: Self.margin,
                      width: width, height: (device.height * width / device.width - 0.0001).rounded(.up))
    }
}
