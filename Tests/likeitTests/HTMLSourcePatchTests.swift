import Testing
@testable import likeit

/// HTMLSourcePatch writes into the user's own HTML files: everything outside the edit
/// must stay byte for byte, and an ambiguous target must change nothing.
struct HTMLSourcePatchTests {
    // MARK: setStyle

    @Test func setStyleChangesOneDeclaration() {
        let source = #"<div data-id="card" style="color: red; padding: 8px">Hi</div>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: "card", prop: "color", value: "blue")
            == #"<div data-id="card" style="color: blue; padding: 8px">Hi</div>"#)
    }

    @Test func setStyleAddsAStyleAttribute() {
        let source = #"<div data-id="card" class="x">Hi</div>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: "card", prop: "gap", value: "4px")
            == #"<div data-id="card" class="x" style="gap: 4px">Hi</div>"#)
    }

    @Test func setStyleRemovesTheLastDeclarationAndTheAttribute() {
        let source = #"<div data-id="card" style="gap: 4px">Hi</div>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: "card", prop: "gap", value: nil)
            == #"<div data-id="card">Hi</div>"#)
    }

    @Test func setStyleEscapesQuotesInTheValue() {
        let source = #"<p data-id="t">Hi</p>"#
        let result = HTMLSourcePatch.setStyle(in: source, id: "t", prop: "font-family", value: #""Geist", sans-serif"#)
        #expect(result == #"<p data-id="t" style="font-family: &quot;Geist&quot;, sans-serif">Hi</p>"#)
        #expect(HTMLSourcePatch.setStyle(in: #"<p data-id="t" style="gap: 0">Hi</p>"#, id: "t", prop: "font-family", value: #""Geist""#)
            == #"<p data-id="t" style="gap: 0; font-family: &quot;Geist&quot;">Hi</p>"#)
    }

    // MARK: setText

    @Test func setTextReplacesALeafAndEscapes() {
        let source = "<ul>\n  <li data-id=\"item\">Old</li>\n</ul>"
        #expect(HTMLSourcePatch.setText(in: source, id: "item", text: "Æble <& pære>")
            == "<ul>\n  <li data-id=\"item\">Æble &lt;&amp; pære&gt;</li>\n</ul>")
    }

    @Test func setTextRefusesAnElementWithChildren() {
        #expect(HTMLSourcePatch.setText(in: #"<p data-id="t">a <b>b</b></p>"#, id: "t", text: "x") == nil)
    }

    @Test func setTextRefusesAVoidElement() {
        #expect(HTMLSourcePatch.setText(in: #"<img data-id="pic" src="a.png">"#, id: "pic", text: "x") == nil)
    }

    @Test func setTextWritesLineBreaksAndTakesThemAway() throws {
        let source = #"<p data-id="t">One two</p>"#
        let broken = try #require(HTMLSourcePatch.setText(in: source, id: "t", text: "One\ntwo"))
        #expect(broken == #"<p data-id="t">One<br>two</p>"#)
        #expect(HTMLSourcePatch.setText(in: broken, id: "t", text: "One\ntwo <3\nthree")
            == #"<p data-id="t">One<br>two &lt;3<br>three</p>"#)
        #expect(HTMLSourcePatch.setText(in: broken, id: "t", text: "One two") == source)
        // A trailing ⇧Return is two breaks; an emptied element can be typed in again.
        #expect(HTMLSourcePatch.setText(in: source, id: "t", text: "One\n\n") == #"<p data-id="t">One<br><br></p>"#)
        #expect(HTMLSourcePatch.setText(in: broken, id: "t", text: "") == #"<p data-id="t"></p>"#)
        #expect(HTMLSourcePatch.setText(in: #"<p data-id="t"></p>"#, id: "t", text: "One two") == source)
        #expect(HTMLSourcePatch.setText(in: #"<p data-id="t">a<BR />b</p>"#, id: "t", text: "ab") == #"<p data-id="t">ab</p>"#)
        #expect(HTMLSourcePatch.setText(in: #"<p data-id="t">a<br><b>b</b></p>"#, id: "t", text: "x") == nil)
    }

    // MARK: Ambiguous targets

    @Test(arguments: ["missing", "twice"])
    func everyEditRefusesAMissingOrRepeatedId(id: String) {
        let source = #"<div data-id="twice">a</div><div data-id="twice">b</div>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: id, prop: "color", value: "red") == nil)
        #expect(HTMLSourcePatch.setText(in: source, id: id, text: "x") == nil)
        #expect(HTMLSourcePatch.remove(in: source, id: id) == nil)
        #expect(HTMLSourcePatch.duplicate(in: source, id: id) == nil)
        #expect(HTMLSourcePatch.insert(in: source, id: id, html: #"<p data-id="{id}">x</p>"#, base: "text") == nil)
    }

    @Test func singleQuotedIdsAreFound() {
        #expect(HTMLSourcePatch.setText(in: "<p data-id='t'>a</p>", id: "t", text: "b") == "<p data-id='t'>b</p>")
    }

    // MARK: remove

    @Test func removeTakesItsLinesWithIt() {
        let source = "<main>\n  <p data-id=\"a\">A</p>\n  <p data-id=\"b\">B</p>\n</main>\n"
        #expect(HTMLSourcePatch.remove(in: source, id: "a") == "<main>\n  <p data-id=\"b\">B</p>\n</main>\n")
    }

    @Test func removeInlineLeavesTheRestOfTheLine() {
        let source = #"<p>One <span data-id="s">two</span> three</p>"#
        #expect(HTMLSourcePatch.remove(in: source, id: "s") == "<p>One  three</p>")
        #expect(HTMLSourcePatch.remove(in: #"<p>One <span data-id="s">two</span>"#, id: "s") == "<p>One ")
    }

    @Test func removeTakesNestedElements() {
        let source = "<div data-id=\"box\">\n\t<div><p>x</p></div>\n</div>\n<p data-id=\"after\">y</p>\n"
        #expect(HTMLSourcePatch.remove(in: source, id: "box") == "<p data-id=\"after\">y</p>\n")
    }

    // MARK: duplicate

    @Test func duplicateGivesEveryIdInTheCopyANewOne() throws {
        let source = "<ul>\n  <li data-id=\"item\"><b data-id=\"label\">A</b></li>\n</ul>\n"
        let result = try #require(HTMLSourcePatch.duplicate(in: source, id: "item"))
        #expect(result.id == "item-2")
        #expect(result.source == "<ul>\n  <li data-id=\"item\"><b data-id=\"label\">A</b></li>\n"
            + "  <li data-id=\"item-2\"><b data-id=\"label-2\">A</b></li>\n</ul>\n")
    }

    @Test func duplicateCountsOnFromANumber() throws {
        let source = #"<p data-id="card-2">a</p><p data-id="card-3">b</p>"#
        let result = try #require(HTMLSourcePatch.duplicate(in: source, id: "card-2"))
        #expect(result.id == "card-4")
        #expect(result.source == #"<p data-id="card-2">a</p><p data-id="card-4">a</p><p data-id="card-3">b</p>"#)
    }

    // MARK: insert

    @Test func insertGoesInsideAContainerOneStepIn() throws {
        let source = "<section data-id=\"s\">\n  <p>a</p>\n</section>\n"
        let result = try #require(HTMLSourcePatch.insert(in: source, id: "s", html: #"<p data-id="{id}">New</p>"#, base: "text"))
        #expect(result.id == "text")
        #expect(result.source == "<section data-id=\"s\">\n  <p>a</p>\n  <p data-id=\"text\">New</p>\n</section>\n")
    }

    @Test func insertFollowsTabIndentation() throws {
        let source = "<body>\n\t<div data-id=\"d\">\n\t\t<p>a</p>\n\t</div>\n</body>\n"
        let result = try #require(HTMLSourcePatch.insert(in: source, id: "d", html: #"<p data-id="{id}"></p>"#, base: "text"))
        #expect(result.source == "<body>\n\t<div data-id=\"d\">\n\t\t<p>a</p>\n\t\t<p data-id=\"text\"></p>\n\t</div>\n</body>\n")
    }

    @Test func insertAfterANonContainerWithAFreshId() throws {
        let source = "<div>\n  <p data-id=\"text\">a</p>\n</div>\n"
        let result = try #require(HTMLSourcePatch.insert(in: source, id: "text", html: #"<p data-id="{id}">b</p>"#, base: "text"))
        #expect(result.id == "text-2")
        #expect(result.source == "<div>\n  <p data-id=\"text\">a</p>\n  <p data-id=\"text-2\">b</p>\n</div>\n")
    }

    @Test func nonASCIITextAroundTheEditStaysIntact() throws {
        let source = "<h1>Æøå 🎨</h1>\n<p data-id=\"p\" style=\"color: red\">Blåbær</p>\n<footer>Ü</footer>\n"
        let styled = try #require(HTMLSourcePatch.setStyle(in: source, id: "p", prop: "color", value: "blue"))
        #expect(styled == "<h1>Æøå 🎨</h1>\n<p data-id=\"p\" style=\"color: blue\">Blåbær</p>\n<footer>Ü</footer>\n")
        #expect(HTMLSourcePatch.remove(in: source, id: "p") == "<h1>Æøå 🎨</h1>\n<footer>Ü</footer>\n")
    }

    // MARK: Bytes and entities

    @Test func aSecondStyleEditKeepsAQuotedValueWhole() throws {
        let source = #"<p data-id="t">Hi</p>"#
        let quoted = try #require(HTMLSourcePatch.setStyle(in: source, id: "t", prop: "font-family", value: #""Geist Mono", monospace"#))
        let red = try #require(HTMLSourcePatch.setStyle(in: quoted, id: "t", prop: "color", value: "red"))
        #expect(red == #"<p data-id="t" style="font-family: &quot;Geist Mono&quot;, monospace; color: red">Hi</p>"#)
        #expect(HTMLSourcePatch.setStyle(in: red, id: "t", prop: "font-family", value: "serif")
            == #"<p data-id="t" style="font-family: serif; color: red">Hi</p>"#)
        #expect(HTMLSourcePatch.setStyle(in: red, id: "t", prop: "font-family", value: nil)
            == #"<p data-id="t" style="color: red">Hi</p>"#)
    }

    @Test func aSemicolonInsideEntityQuotesDoesntSplit() {
        let source = #"<p data-id="t" style="content: &#34;a;b&#34;; color: red">Hi</p>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: "t", prop: "color", value: "blue")
            == #"<p data-id="t" style="content: &#34;a;b&#34;; color: blue">Hi</p>"#)
    }

    @Test func aSingleQuotedStyleKeepsItsQuotes() {
        let source = #"<p data-id="t" style='font-family: "Geist", serif'>Hi</p>"#
        #expect(HTMLSourcePatch.setStyle(in: source, id: "t", prop: "color", value: "red")
            == #"<p data-id="t" style='font-family: "Geist", serif; color: red'>Hi</p>"#)
    }

    @Test func anUnquotedStyleGetsQuotes() {
        #expect(HTMLSourcePatch.setStyle(in: "<p data-id=t style=color:red>Hi</p>", id: "t", prop: "gap", value: "4px")
            == #"<p data-id=t style="color:red; gap: 4px">Hi</p>"#)
    }

    /// Undo of a structural edit compares the file byte for byte.
    @Test(arguments: ["padding:8px", "padding: 8px;", "color:red;", "color: red;  padding:8px", ""])
    func undoingAStyleEditGivesBackTheSameBytes(style: String) throws {
        let source = "<p data-id=\"t\" style=\"\(style)\">Hi</p>"
        let added = try #require(HTMLSourcePatch.setStyle(in: source, id: "t", prop: "margin", value: "4px"))
        let removed = try #require(HTMLSourcePatch.setStyle(in: added, id: "t", prop: "margin", value: nil))
        #expect(removed == (style.isEmpty ? #"<p data-id="t">Hi</p>"# : source))
        if style.hasPrefix("padding") {
            let changed = try #require(HTMLSourcePatch.setStyle(in: source, id: "t", prop: "padding", value: "20px"))
            #expect(HTMLSourcePatch.setStyle(in: changed, id: "t", prop: "padding", value: "8px") == source)
        }
    }

    @Test func aBareLessThanIsText() throws {
        let source = "<div class=\"wrap\">\n  <div data-id=\"a\">1 < 2</div>\n  <div>keep me</div>\n</div>\n<p>after</p>\n"
        #expect(HTMLSourcePatch.remove(in: source, id: "a") == "<div class=\"wrap\">\n  <div>keep me</div>\n</div>\n<p>after</p>\n")
        #expect(HTMLSourcePatch.remove(in: #"<p data-id="a">under < 5 min</p>"#, id: "a") == "")
        #expect(HTMLSourcePatch.setText(in: #"<p data-id="a">1 < 2</p>"#, id: "a", text: "2 < 3") == #"<p data-id="a">2 &lt; 3</p>"#)
    }

    @Test func aTagInsideAnAttributeValueIsNotATag() {
        #expect(HTMLSourcePatch.remove(in: #"<div data-id="box"><div data-tip="<br/>">x</div></div>"#, id: "box") == "")
    }

    @Test func aCopyOfTheLastLineGoesOnItsOwnLine() {
        let source = #"  <p data-id="a">A</p>"#
        #expect(HTMLSourcePatch.duplicate(in: source, id: "a")?.source == "  <p data-id=\"a\">A</p>\n  <p data-id=\"a-2\">A</p>")
        #expect(HTMLSourcePatch.insert(in: source, id: "a", html: #"<p data-id="{id}">b</p>"#, base: "text")?.source
            == "  <p data-id=\"a\">A</p>\n  <p data-id=\"text\">b</p>")
    }

    @Test func tabsInRawTextDontIndentWithTabs() {
        let source = "<pre>\n\tcode\n</pre>\n<div data-id=\"d\">\n  <p>a</p>\n</div>\n"
        #expect(HTMLSourcePatch.insert(in: source, id: "d", html: #"<p data-id="{id}">b</p>"#, base: "text")?.source
            == "<pre>\n\tcode\n</pre>\n<div data-id=\"d\">\n  <p>a</p>\n  <p data-id=\"text\">b</p>\n</div>\n")
    }

    /// "</colgroup>" starts with "</col", so only the void element guard says no.
    @Test func setTextRefusesAVoidElementBeforeALongerClosingTag() {
        #expect(HTMLSourcePatch.setText(in: #"<colgroup><col data-id="c"> </colgroup>"#, id: "c", text: "x") == nil)
    }
}
