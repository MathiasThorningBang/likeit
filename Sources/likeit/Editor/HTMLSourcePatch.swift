import Foundation

/// Targeted edits to an HTML frame's source, found by data-id. A style edit
/// rewrites only the style attribute of the one opening tag; a text edit rewrites
/// only the content of that element. Everything else stays byte for byte.
/// Each function returns nil when the target isn't unambiguous.
enum HTMLSourcePatch {
    /// Sets one inline declaration of the element `id` (nil removes it).
    static func setStyle(in source: String, id: String, prop: String, value: String?) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id) else { return nil }
        let name = prop.lowercased()
        let styleAttribute = tag.attributes.first { $0.name == "style" }
        var declarations = styleAttribute?.value.map { parseDeclarations(String(decoding: bytes[$0], as: UTF8.self)) } ?? []
        if let value {
            if let index = declarations.firstIndex(where: { $0.name.lowercased() == name }) {
                declarations[index].value = value
                // A repeated declaration is dropped; the first one is the one that changes.
                declarations = declarations.enumerated()
                    .filter { $0.offset <= index || $0.element.name.lowercased() != name }
                    .map(\.element)
            } else {
                declarations.append(Declaration(name: prop, value: value))
            }
        } else {
            declarations.removeAll { $0.name.lowercased() == name }
        }
        let serialized = declarations.map { declaration in
            declaration.value.map { "\(declaration.name): \($0)" } ?? declaration.name
        }.joined(separator: "; ")

        if let attribute = styleAttribute {
            var lower = attribute.range.lowerBound
            var replacement = ""
            if serialized.isEmpty {
                // Drop the attribute and the space in front of it.
                while lower > tag.range.lowerBound + 1, isSpace(bytes[lower - 1]) { lower -= 1 }
            } else {
                replacement = "style=\"\(escapeAttribute(serialized))\""
            }
            return splice(bytes, lower..<attribute.range.upperBound, replacement)
        }
        guard !serialized.isEmpty, let last = tag.attributes.last else { return source }
        let insertion = " style=\"\(escapeAttribute(serialized))\""
        return splice(bytes, last.range.upperBound..<last.range.upperBound, insertion)
    }

    /// Replaces the text of the element `id`. Only text leaves qualify: the
    /// element's content must hold no child elements. `text` is escaped.
    static func setText(in source: String, id: String, text: String) -> String? {
        let bytes = Array(source.utf8)
        guard let tag = uniqueTag(in: bytes, id: id) else { return nil }
        let name = tagName(in: bytes, tag)
        guard !voidElements.contains(name) else { return nil }
        // The content runs to the next "<", which must close this same element.
        guard let close = bytes[tag.range.upperBound...].firstIndex(of: lt),
              close + 1 < bytes.count, bytes[close + 1] == slash,
              String(decoding: bytes[(close + 2)...].prefix(name.utf8.count), as: UTF8.self).lowercased() == name else {
            return nil
        }
        let escaped = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return splice(bytes, tag.range.upperBound..<close, escaped)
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
            return (splice(bytes, lines.upperBound..<lines.upperBound, indent(bytes, range.lowerBound) + text + "\n"), copyId)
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
        let name = tagName(in: bytes, tag)
        guard containers.contains(name), range != tag.range else {
            if let lines = wholeLines(bytes, range) {
                return (splice(bytes, lines.upperBound..<lines.upperBound, indent(bytes, range.lowerBound) + element + "\n"), newId)
            }
            return (splice(bytes, range.upperBound..<range.upperBound, element), newId)
        }
        // Before the closing tag: on a line of its own, one step in, when the closing tag has one.
        let close = closingTagStart(bytes, range)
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
        let name = tagName(in: b, tag)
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
            var j = start
            while j < b.count, !isSpace(b[j]), b[j] != gt, b[j] != slash { j += 1 }
            let other = String(decoding: b[start..<j], as: UTF8.self).lowercased()
            guard let end = b[j...].firstIndex(of: gt) else { return nil }
            if other == name {
                if closing {
                    depth -= 1
                    if depth == 0 { return tag.range.lowerBound..<(end + 1) }
                } else if b[end - 1] != slash {
                    depth += 1
                }
            }
            i = end + 1
            if !closing, other == "script" || other == "style" { i = find(b, "</\(other)", from: i) ?? b.count }
        }
        return nil
    }

    /// Where the closing tag of an element `range` starts.
    private static func closingTagStart(_ b: [UInt8], _ range: Range<Int>) -> Int {
        var i = range.upperBound - 1
        while i > range.lowerBound, b[i] != lt { i -= 1 }
        return i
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

    /// The whitespace the line holding `index` starts with.
    private static func indent(_ b: [UInt8], _ index: Int) -> String {
        var start = index
        while start > 0, b[start - 1] != newline { start -= 1 }
        var end = start
        while end < index, b[end] == 32 || b[end] == 9 { end += 1 }
        return String(decoding: b[start..<end], as: UTF8.self)
    }

    private static func indentUsesTabs(_ b: [UInt8]) -> Bool {
        b.indices.dropLast().contains { b[$0] == newline && b[$0 + 1] == 9 }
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
        let range: Range<Int>   // "<" through ">"
        let attributes: [Attribute]
    }

    private struct Declaration {
        var name: String
        var value: String?      // nil: a fragment without a colon, kept as it was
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
                    guard let close = b[(k + 1)...].firstIndex(of: b[k]) else { return tags }
                    attributes.append(Attribute(name: attributeName, range: nameStart..<(close + 1), value: (k + 1)..<close))
                    j = close + 1
                } else {
                    var close = k
                    while close < n, !isSpace(b[close]), b[close] != gt { close += 1 }
                    attributes.append(Attribute(name: attributeName, range: nameStart..<close, value: k..<close))
                    j = close
                }
            }
            guard let end else { return tags }
            tags.append(OpeningTag(range: i..<end, attributes: attributes))
            i = end
            if name == "script" || name == "style" {
                // Raw text: skip to the closing tag, so markup inside it isn't read as tags.
                i = find(b, "</\(name)", from: i) ?? n
            }
        }
        return tags
    }

    private static func tagName(in b: [UInt8], _ tag: OpeningTag) -> String {
        var j = tag.range.lowerBound + 1
        while j < tag.range.upperBound, !isSpace(b[j]), b[j] != gt, b[j] != slash { j += 1 }
        return String(decoding: b[(tag.range.lowerBound + 1)..<j], as: UTF8.self).lowercased()
    }

    /// Splits "a: b; c: d" at semicolons outside parentheses and quotes.
    private static func parseDeclarations(_ css: String) -> [Declaration] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var quote: Character?
        for character in css {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth = max(0, depth - 1)
            } else if character == ";" && depth == 0 {
                parts.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        parts.append(current)
        return parts.compactMap { part -> Declaration? in
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            guard let colon = trimmed.firstIndex(of: ":") else { return Declaration(name: trimmed, value: nil) }
            let name = trimmed[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            return Declaration(name: name, value: value)
        }
    }

    // MARK: - Helpers

    private static func splice(_ bytes: [UInt8], _ range: Range<Int>, _ text: String) -> String {
        String(decoding: Array(bytes[..<range.lowerBound]) + Array(text.utf8) + Array(bytes[range.upperBound...]),
               as: UTF8.self)
    }

    /// Attribute values are written in double quotes.
    private static func escapeAttribute(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func matches(_ b: [UInt8], at i: Int, _ text: String) -> Bool {
        let pattern = Array(text.utf8)
        return i + pattern.count <= b.count && Array(b[i..<(i + pattern.count)]) == pattern
    }

    /// Index of the first `needle` at or after `from`, ignoring ASCII case.
    private static func find(_ b: [UInt8], _ needle: String, from: Int) -> Int? {
        let pattern = Array(needle.lowercased().utf8)
        guard pattern.count <= b.count else { return nil }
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
