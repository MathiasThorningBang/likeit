import Foundation

/// Targeted edits to an HTML frame's source, found by data-id. A style edit
/// rewrites only the style attribute of the one opening tag; a text edit rewrites
/// only the content of that element. Everything else stays byte for byte.
/// Each function returns nil when the target isn't unambiguous.
enum HTMLSourcePatch {
    /// Sets one inline declaration of the element `id` (nil removes it). The other
    /// declarations keep their bytes, so setting a value back gives the file it was.
    static func setStyle(in source: String, id: String, prop: String, value: String?) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id) else { return nil }
        let name = prop.lowercased()
        let styleAttribute = tag.attributes.first { $0.name == "style" }
        let raw = styleAttribute?.value
        // The quote around the value: nil for a new or unquoted one, which gets double quotes.
        var quote: UInt8?
        if let raw, let attribute = styleAttribute, attribute.range.upperBound > raw.upperBound {
            quote = bytes[raw.upperBound]
        }
        var css = raw.map { Array(bytes[$0]) } ?? []
        if quote == nil { css = Array(String(decoding: css, as: UTF8.self).replacingOccurrences(of: "\"", with: "&quot;").utf8) }
        if let value {
            let escaped = escapeAttribute(value, quote: quote ?? dq)
            var declarations = parseDeclarations(css)
            if let index = declarations.firstIndex(where: { $0.name == name }) {
                if let range = declarations[index].value {
                    css.replaceSubrange(range, with: escaped.utf8)
                } else {
                    css.replaceSubrange(declarations[index].range, with: "\(prop): \(escaped)".utf8)
                }
                // A repeated declaration is dropped; the first one is the one that changes.
                declarations = parseDeclarations(css)
                for other in declarations.indices.reversed() where other > index && declarations[other].name == name {
                    removeDeclaration(other, from: &css)
                }
            } else if let end = declarations.last?.range.upperBound {
                css.insert(contentsOf: "; \(prop): \(escaped)".utf8, at: end)
            } else {
                css = Array("\(prop): \(escaped)".utf8)
            }
        } else {
            while let index = parseDeclarations(css).firstIndex(where: { $0.name == name }) {
                removeDeclaration(index, from: &css)
            }
        }
        let text = String(decoding: css, as: UTF8.self)
        let isEmpty = parseDeclarations(css).isEmpty

        if let attribute = styleAttribute {
            if isEmpty {
                // Drop the attribute and the space in front of it.
                var lower = attribute.range.lowerBound
                while lower > tag.range.lowerBound + 1, isSpace(bytes[lower - 1]) { lower -= 1 }
                return splice(bytes, lower..<attribute.range.upperBound, "")
            }
            if let raw, quote != nil { return splice(bytes, raw, text) }
            return splice(bytes, attribute.range, "style=\"\(text)\"")
        }
        guard !isEmpty, let last = tag.attributes.last else { return source }
        return splice(bytes, last.range.upperBound..<last.range.upperBound, " style=\"\(text)\"")
    }

    /// Replaces the text of the element `id`. Only text leaves qualify: the element's
    /// content must hold no child elements but <br>. `text` is escaped, and its line
    /// breaks become <br>.
    static func setText(in source: String, id: String, text: String) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id) else { return nil }
        let name = tag.name
        guard !voidElements.contains(name) else { return nil }
        // The content runs to the next "<" that starts markup other than a <br>,
        // which must close this same element.
        var i = tag.range.upperBound
        while i + 1 < bytes.count {
            let next = bytes[i + 1]
            guard bytes[i] == lt, isLetter(next) || next == slash || next == UInt8(ascii: "!") else { i += 1; continue }
            guard isLetter(next), let child = openingTag(in: bytes, at: i), child.name == "br" else { break }
            i = child.range.upperBound
        }
        guard i + 1 < bytes.count, bytes[i + 1] == slash,
              String(decoding: bytes[(i + 2)...].prefix(name.utf8.count), as: UTF8.self).lowercased() == name else {
            return nil
        }
        let escaped = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "<br>")
        return splice(bytes, tag.range.upperBound..<i, escaped)
    }

    /// The line(s) holding the opening tag of the element `id`, for the agent.
    static func openingTagSource(in source: String, id: String) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id) else { return nil }
        var start = tag.range.lowerBound
        while start > 0, bytes[start - 1] != newline { start -= 1 }
        var end = tag.range.upperBound
        while end < bytes.count, bytes[end] != newline { end += 1 }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    // MARK: - Structure

    /// Removes the element `id` with everything in it. When it has its lines to itself,
    /// the lines go too, so no blank line is left behind.
    static func remove(in source: String, id: String) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id), let range = elementRange(in: bytes, tag) else { return nil }
        return splice(bytes, wholeLines(bytes, range) ?? range, "")
    }

    /// Inserts a copy of the element `id` right after it. Every data-id in the copy gets a
    /// new, unused one; the copy's own id is returned with the new source.
    static func duplicate(in source: String, id: String) -> (source: String, id: String)? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id), let range = elementRange(in: bytes, tag) else { return nil }
        var used = dataIds(in: bytes)
        var copy = Array(bytes[range])
        var copyId = id
        // From the last data-id to the first, so the earlier ranges stay valid.
        for (index, attribute) in openingTags(in: copy).flatMap(\.attributes)
            .filter({ $0.name == "data-id" && $0.value != nil }).enumerated().reversed() {
            let fresh = unusedId(String(decoding: copy[attribute.value!], as: UTF8.self), &used)
            copy.replaceSubrange(attribute.value!, with: Array(fresh.utf8))
            if index == 0 { copyId = fresh }
        }
        let text = String(decoding: copy, as: UTF8.self)
        if let lines = wholeLines(bytes, range) {
            return (lineAfter(bytes, lines, indent(bytes, range.lowerBound) + text), copyId)
        }
        return (splice(bytes, range.upperBound..<range.upperBound, text), copyId)
    }

    /// Inserts `html` (an element with `data-id="{id}"`) as the last child of the element
    /// `id` when it's a container, or else right after it. `{id}` becomes `base`, made
    /// unique (`text`, `text-2`, …); the new id is returned with the new source.
    static func insert(in source: String, id: String, html: String, base: String) -> (source: String, id: String)? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id), let range = elementRange(in: bytes, tag) else { return nil }
        var used = dataIds(in: bytes)
        let newId = unusedId(base, &used)
        let element = html.replacingOccurrences(of: "{id}", with: escapeAttribute(newId))
        let name = tag.name
        guard containers.contains(name), range != tag.range else {
            if let lines = wholeLines(bytes, range) {
                return (lineAfter(bytes, lines, indent(bytes, range.lowerBound) + element), newId)
            }
            return (splice(bytes, range.upperBound..<range.upperBound, element), newId)
        }
        // Before the closing tag: on a line of its own, one step in, when the closing tag has one.
        let close = bytes[range].lastIndex(of: lt)!
        if let lines = wholeLines(bytes, close..<range.upperBound) {
            let own = indent(bytes, tag.range.lowerBound)
            let step = own.hasPrefix("\t") || indentUsesTabs(bytes) ? "\t" : "  "
            return (splice(bytes, lines.lowerBound..<lines.lowerBound, own + step + element + "\n"), newId)
        }
        return (splice(bytes, close..<close, element), newId)
    }

    /// Elements that take a new child inside them; anything else gets it as a sibling.
    private static let containers: Set<String> = [
        "div", "section", "main", "header", "footer", "nav", "aside", "article", "form", "figure", "ul", "ol", "body",
    ]

    /// The element from its opening tag through its matching closing tag (the tag alone
    /// for void and self-closed elements), or nil when it never closes.
    private static func elementRange(in b: [UInt8], _ tag: OpeningTag) -> Range<Int>? {
        let name = tag.name
        if voidElements.contains(name) || b[tag.range.upperBound - 2] == slash { return tag.range }
        var depth = 1
        var i = tag.range.upperBound
        if name == "script" || name == "style" { i = find(b, "</\(name)", from: i) ?? b.count }
        while i < b.count {
            guard b[i] == lt else { i += 1; continue }
            if matches(b, at: i, "<!--") {
                i = find(b, "-->", from: i + 4).map { $0 + 3 } ?? b.count
                continue
            }
            let closing = i + 1 < b.count && b[i + 1] == slash
            let start = closing ? i + 2 : i + 1
            // A "<" no name follows is text, as in "1 < 2".
            guard start < b.count, isLetter(b[start]) else { i += 1; continue }
            if closing {
                var j = start
                while j < b.count, !isSpace(b[j]), b[j] != gt, b[j] != slash { j += 1 }
                guard let end = b[j...].firstIndex(of: gt) else { return nil }
                if String(decoding: b[start..<j], as: UTF8.self).lowercased() == name {
                    depth -= 1
                    if depth == 0 { return tag.range.lowerBound..<(end + 1) }
                }
                i = end + 1
            } else {
                guard let other = openingTag(in: b, at: i) else { return nil }
                if other.name == name, b[other.range.upperBound - 2] != slash { depth += 1 }
                i = other.range.upperBound
                if other.name == "script" || other.name == "style" { i = find(b, "</\(other.name)", from: i) ?? b.count }
            }
        }
        return nil
    }

    /// `range` widened to the whole lines it's on, through the newline, when nothing but
    /// whitespace shares those lines; nil otherwise.
    private static func wholeLines(_ b: [UInt8], _ range: Range<Int>) -> Range<Int>? {
        var start = range.lowerBound
        while start > 0, b[start - 1] != newline {
            guard isSpace(b[start - 1]) else { return nil }
            start -= 1
        }
        var end = range.upperBound
        while end < b.count, b[end] != newline {
            guard isSpace(b[end]) else { return nil }
            end += 1
        }
        return start..<min(end + 1, b.count)
    }

    /// `bytes` with `line` as a line of its own after `lines`. The file's last line may
    /// have no newline, and then the new one gets none either.
    private static func lineAfter(_ bytes: [UInt8], _ lines: Range<Int>, _ line: String) -> String {
        let end = lines.upperBound
        return splice(bytes, end..<end, bytes[end - 1] == newline ? line + "\n" : "\n" + line)
    }

    /// The whitespace the line holding `index` starts with.
    private static func indent(_ b: [UInt8], _ index: Int) -> String {
        var start = index
        while start > 0, b[start - 1] != newline { start -= 1 }
        var end = start
        while end < index, b[end] == 32 || b[end] == 9 { end += 1 }
        return String(decoding: b[start..<end], as: UTF8.self)
    }

    /// By the lines tags start on: a tab inside <pre> or a script says nothing.
    private static func indentUsesTabs(_ b: [UInt8]) -> Bool {
        openingTags(in: b).contains { indent(b, $0.range.lowerBound).hasPrefix("\t") }
    }

    private static func dataIds(in b: [UInt8]) -> Set<String> {
        Set(openingTags(in: b).flatMap(\.attributes).compactMap { attribute in
            attribute.name == "data-id" ? attribute.value.map { String(decoding: b[$0], as: UTF8.self) } : nil
        })
    }

    /// `base`, or `base-2`, `base-3`, … (counting on from a number it ends with), not yet in `used`.
    private static func unusedId(_ base: String, _ used: inout Set<String>) -> String {
        var stem = base
        var n = 2
        if let dash = base.lastIndex(of: "-"), let number = Int(base[base.index(after: dash)...]) {
            stem = String(base[..<dash])
            n = number + 1
        }
        var id = used.contains(base) ? "\(stem)-\(n)" : base
        while used.contains(id) {
            n += 1
            id = "\(stem)-\(n)"
        }
        used.insert(id)
        return id
    }

    // MARK: - Scanning

    private struct Attribute {
        let name: String        // lowercased
        let range: Range<Int>   // from the name through the closing quote
        let value: Range<Int>?  // raw bytes between the quotes
    }

    private struct OpeningTag {
        let name: String        // lowercased
        let range: Range<Int>   // "<" through ">"
        let attributes: [Attribute]
    }

    private struct Declaration {
        let name: String        // lowercased, entities decoded
        let range: Range<Int>   // the declaration without the space around it
        let value: Range<Int>?  // nil: a fragment without a colon, kept as it was
    }

    private static let lt = UInt8(ascii: "<"), gt = UInt8(ascii: ">"), slash = UInt8(ascii: "/")
    private static let eq = UInt8(ascii: "="), dq = UInt8(ascii: "\""), sq = UInt8(ascii: "'")
    private static let newline = UInt8(ascii: "\n")
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr",
    ]

    /// The one opening tag whose data-id is `id`, or nil when none or several match.
    private static func uniqueTag(in bytes: [UInt8], id: String) -> OpeningTag? {
        let target = Array(id.utf8)
        let matches = openingTags(in: bytes).filter { tag in
            tag.attributes.contains { attribute in
                attribute.name == "data-id" && attribute.value.map { Array(bytes[$0]) == target } == true
            }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Every opening tag outside comments and raw-text elements, in order.
    private static func openingTags(in b: [UInt8]) -> [OpeningTag] {
        var tags: [OpeningTag] = []
        var i = 0
        let n = b.count
        while i < n {
            guard b[i] == lt else { i += 1; continue }
            if matches(b, at: i, "<!--") {
                i = find(b, "-->", from: i + 4).map { $0 + 3 } ?? n
                continue
            }
            // Closing tags, doctype and text like "a < b" aren't opening tags.
            guard i + 1 < n, isLetter(b[i + 1]) else { i += 1; continue }
            guard let tag = openingTag(in: b, at: i) else { return tags }
            tags.append(tag)
            i = tag.range.upperBound
            if tag.name == "script" || tag.name == "style" {
                // Raw text: skip to the closing tag, so markup inside it isn't read as tags.
                i = find(b, "</\(tag.name)", from: i) ?? n
            }
        }
        return tags
    }

    /// The opening tag starting at the "<" at `i`, or nil when it never ends.
    private static func openingTag(in b: [UInt8], at i: Int) -> OpeningTag? {
        let n = b.count
        var j = i + 1
        while j < n, !isSpace(b[j]), b[j] != gt, b[j] != slash { j += 1 }
        let name = String(decoding: b[(i + 1)..<j], as: UTF8.self).lowercased()
        var attributes: [Attribute] = []
        var end: Int?
        while j < n {
            if b[j] == gt { end = j + 1; break }
            if isSpace(b[j]) || b[j] == slash { j += 1; continue }
            let nameStart = j
            while j < n, !isSpace(b[j]), b[j] != eq, b[j] != gt, b[j] != slash { j += 1 }
            let attributeName = String(decoding: b[nameStart..<j], as: UTF8.self).lowercased()
            var k = j
            while k < n, isSpace(b[k]) { k += 1 }
            guard k < n, b[k] == eq else {
                attributes.append(Attribute(name: attributeName, range: nameStart..<j, value: nil))
                continue
            }
            k += 1
            while k < n, isSpace(b[k]) { k += 1 }
            if k < n, b[k] == dq || b[k] == sq {
                guard let close = b[(k + 1)...].firstIndex(of: b[k]) else { return nil }
                attributes.append(Attribute(name: attributeName, range: nameStart..<(close + 1), value: (k + 1)..<close))
                j = close + 1
            } else {
                var close = k
                while close < n, !isSpace(b[close]), b[close] != gt { close += 1 }
                attributes.append(Attribute(name: attributeName, range: nameStart..<close, value: k..<close))
                j = close
            }
        }
        return end.map { OpeningTag(name: name, range: i..<$0, attributes: attributes) }
    }

    /// The declarations of a style attribute's raw value: split at semicolons outside
    /// parentheses and quotes, reading it as CSS does, with entities decoded (the ";"
    /// ending `&quot;` splits nothing). Ranges are into the raw bytes.
    private static func parseDeclarations(_ raw: [UInt8]) -> [Declaration] {
        var characters: [(byte: UInt8, range: Range<Int>)] = []
        var i = 0
        while i < raw.count {
            let (byte, end) = entity(raw, at: i) ?? (raw[i], i + 1)
            characters.append((byte, i..<end))
            i = end
        }
        var declarations: [Declaration] = []
        var start = 0, depth = 0
        var colon: Int?
        var quote: UInt8?
        func close(_ end: Int) {
            var lower = start, upper = end
            while lower < upper, isSpace(characters[lower].byte) { lower += 1 }
            while upper > lower, isSpace(characters[upper - 1].byte) { upper -= 1 }
            guard lower < upper else { return }
            var nameEnd = colon ?? upper
            while nameEnd > lower, isSpace(characters[nameEnd - 1].byte) { nameEnd -= 1 }
            let name = String(decoding: characters[lower..<nameEnd].map(\.byte), as: UTF8.self).lowercased()
            let range = characters[lower].range.lowerBound..<characters[upper - 1].range.upperBound
            let value = colon.map { colon in
                var first = colon + 1
                while first < upper, isSpace(characters[first].byte) { first += 1 }
                return (first < upper ? characters[first].range.lowerBound : range.upperBound)..<range.upperBound
            }
            declarations.append(Declaration(name: name, range: range, value: value))
        }
        for (index, character) in characters.enumerated() {
            let byte = character.byte
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == dq || byte == sq {
                quote = byte
            } else if byte == UInt8(ascii: "(") {
                depth += 1
            } else if byte == UInt8(ascii: ")") {
                depth = max(0, depth - 1)
            } else if byte == UInt8(ascii: ":"), colon == nil {
                colon = index
            } else if byte == UInt8(ascii: ";"), depth == 0 {
                close(index)
                start = index + 1
                colon = nil
            }
        }
        close(characters.count)
        return declarations
    }

    /// The character an entity at `i` stands for and where it ends, for the ones that can
    /// matter to CSS syntax (ASCII); nil for anything else, which is read as written.
    private static func entity(_ raw: [UInt8], at i: Int) -> (UInt8, Int)? {
        guard raw[i] == UInt8(ascii: "&"),
              let semicolon = raw[i...].prefix(10).firstIndex(of: UInt8(ascii: ";")) else { return nil }
        let name = String(decoding: raw[(i + 1)..<semicolon], as: UTF8.self)
        let named: [String: UInt8] = ["quot": dq, "apos": sq, "amp": UInt8(ascii: "&"), "lt": lt, "gt": gt]
        var byte = named[name]
        if byte == nil, name.hasPrefix("#") {
            let number = name.dropFirst()
            let code = number.first == "x" || number.first == "X" ? UInt8(number.dropFirst(), radix: 16) : UInt8(number)
            byte = code.flatMap { $0 < 128 ? $0 : nil }
        }
        return byte.map { ($0, semicolon + 1) }
    }

    /// Takes declaration `index` out with one of the semicolons beside it: the one after
    /// it when another declaration follows, else the one before.
    private static func removeDeclaration(_ index: Int, from css: inout [UInt8]) {
        let declarations = parseDeclarations(css)
        let range = declarations[index].range
        if index + 1 < declarations.count {
            css.removeSubrange(range.lowerBound..<declarations[index + 1].range.lowerBound)
        } else if index > 0 {
            css.removeSubrange(declarations[index - 1].range.upperBound..<range.upperBound)
        } else {
            css.removeSubrange(range)
        }
    }

    // MARK: - Helpers

    private static func splice(_ bytes: [UInt8], _ range: Range<Int>, _ text: String) -> String {
        String(decoding: Array(bytes[..<range.lowerBound]) + Array(text.utf8) + Array(bytes[range.upperBound...]),
               as: UTF8.self)
    }

    /// For an attribute value in `quote`s (double unless the file has single ones).
    private static func escapeAttribute(_ value: String, quote: UInt8 = UInt8(ascii: "\"")) -> String {
        let value = value.replacingOccurrences(of: "&", with: "&amp;")
        return quote == sq ? value.replacingOccurrences(of: "'", with: "&#39;")
            : value.replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func matches(_ b: [UInt8], at i: Int, _ text: String) -> Bool {
        let pattern = Array(text.utf8)
        return i + pattern.count <= b.count && Array(b[i..<(i + pattern.count)]) == pattern
    }

    /// Index of the first `needle` at or after `from`, ignoring ASCII case.
    private static func find(_ b: [UInt8], _ needle: String, from: Int) -> Int? {
        let pattern = Array(needle.lowercased().utf8)
        var i = from
        while i + pattern.count <= b.count {
            if b[i..<(i + pattern.count)].map(lowercaseASCII).elementsEqual(pattern) { return i }
            i += 1
        }
        return nil
    }

    private static func lowercaseASCII(_ byte: UInt8) -> UInt8 {
        byte >= 65 && byte <= 90 ? byte + 32 : byte
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 9 || byte == 10 || byte == 13 || byte == 12
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    }
}
