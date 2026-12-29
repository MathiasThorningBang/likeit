import CoreGraphics
import Testing
@testable import likeit

struct PageLayoutTests {
    @Test func desktopFillsTheTabBesideThePanel() {
        let alone = PageLayout(tab: CGSize(width: 1440, height: 860), viewport: .desktop, showsPanel: false)
        #expect(alone.page == CGRect(x: 0, y: 0, width: 1440, height: 860))
        #expect(alone.zoom == 1)

        let beside = PageLayout(tab: CGSize(width: 1440, height: 860), viewport: .desktop, showsPanel: true)
        #expect(beside.page == CGRect(x: 0, y: 0, width: 1140, height: 860))
        #expect(beside.panel == CGRect(x: 1140, y: 0, width: 300, height: 860))
        #expect(beside.zoom == 1)
    }

    @Test func aDeviceIsNeverDrawnLargerThanItIs() {
        for viewport in [PageViewport.tablet, .mobile] {
            let layout = PageLayout(tab: CGSize(width: 3000, height: 2000), viewport: viewport, showsPanel: false)
            #expect(layout.zoom == 1)
            #expect(layout.page.size == viewport.size)
        }
    }

    @Test(arguments: [PageViewport.tablet, .mobile], [false, true])
    func aDeviceFitsItsStageAndKeepsItsMeasure(viewport: PageViewport, showsPanel: Bool) throws {
        let device = try #require(viewport.size)
        for width in stride(from: 560.0, through: 1800, by: 53) {
            for height in stride(from: 340.0, through: 1300, by: 47) {
                let layout = PageLayout(tab: CGSize(width: width, height: height), viewport: viewport, showsPanel: showsPanel)
                #expect(layout.page.minX >= layout.stage.minX && layout.page.maxX <= layout.stage.maxX)
                #expect(layout.page.maxY <= layout.stage.maxY - PageLayout.bottomMargin + 1)
                #expect(abs(layout.page.midX - layout.stage.midX) <= 1)
                // What the page measures.
                #expect(abs(layout.page.width / layout.zoom - device.width) < 0.001)
                #expect(layout.page.height == layout.page.height.rounded())
                #expect(abs(layout.page.height / layout.zoom - device.height) < 1)
            }
        }
    }

    @Test func inANarrowTabThePanelLiesOverThePage() {
        let beside = PageLayout(tab: CGSize(width: 520, height: 600), viewport: .desktop, showsPanel: true)
        #expect(beside.stage.width == 220 && beside.panel.minX == 220)
        let over = PageLayout(tab: CGSize(width: 519, height: 600), viewport: .desktop, showsPanel: true)
        #expect(over.panelIsOver && !beside.panelIsOver)
        #expect(over.stage.width == 519 && over.panel.minX == 219 && over.panel.width == 300)
    }

    @Test func aTabWithNoRoomStillShowsAPage() {
        let layout = PageLayout(tab: CGSize(width: 200, height: 60), viewport: .tablet, showsPanel: true)
        #expect(layout.zoom > 0 && layout.page.width > 0)
        #expect(layout.stage.width >= 0 && layout.panel.width <= 200)
    }
}
