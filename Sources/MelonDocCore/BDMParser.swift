import CryptoKit
import Foundation

/// Parses mixed standard Markdown and Knowledge Base BDM v2.0 (`@block`) + legacy v1 (`<tag>...</>`) documents into `BDMDocument`.
public enum BDMParser {
    /// Validates whether `tag` matches `[a-z][a-z0-9_-]*`.
    public static func isValidTagName(_ tag: String) -> Bool {
        guard !tag.isEmpty else { return false }
        var iterator = tag.unicodeScalars.makeIterator()
        guard let first = iterator.next(), first >= "a" && first <= "z" else {
            return false
        }
        while let scalar = iterator.next() {
            let isLower = scalar >= "a" && scalar <= "z"
            let isDigit = scalar >= "0" && scalar <= "9"
            let isAllowedPunct = scalar == "_" || scalar == "-"
            if !(isLower || isDigit || isAllowedPunct) {
                return false
            }
        }
        return true
    }

    /// Computes a lowercase SHA-256 hex digest of UTF-8 text.
    public static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Parses UTF-8 text into a `BDMDocument` (supports BDM v2.0 `@block` primary syntax and legacy v1 `<tag>...</>`).
    public static func parse(_ text: String, relativePath: String = "") -> BDMDocument {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let docHash = sha256Hex(normalized)

        // Handle empty or whitespace-only text cleanly
        if normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return BDMDocument(relativePath: relativePath, blocks: [], rawText: normalized, docHash: docHash)
        }

        // Split preserving empty lines; remove a single trailing empty element produced by trailing newline
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" && normalized.hasSuffix("\n") {
            lines.removeLast()
        }

        var blocks: [BDMBlock] = []
        var tagCounts: [String: Int] = [:]

        enum ActiveMode {
            case topLevel
            case v1(tag: String, startLine: Int)
            case v2(tag: String, headerArg: String?, startLine: Int)
        }

        var mode: ActiveMode = .topLevel
        var activeLines: [String] = []
        var activeLineNumbers: [Int] = []

        var markdownLines: [String] = []
        var markdownLineNumbers: [Int] = []

        // Fenced code block tracking
        var fenceChar: Character? = nil
        var fenceLength: Int = 0

        func nextBlockID(for tag: String) -> String {
            let count = tagCounts[tag, default: 0]
            tagCounts[tag] = count + 1
            return "\(tag)#\(count)"
        }

        func flushMarkdown() {
            var startIdx = 0
            while startIdx < markdownLines.count && markdownLines[startIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                startIdx += 1
            }
            var endIdx = markdownLines.count - 1
            while endIdx >= startIdx && markdownLines[endIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                endIdx -= 1
            }
            defer {
                markdownLines.removeAll(keepingCapacity: true)
                markdownLineNumbers.removeAll(keepingCapacity: true)
            }
            guard startIdx <= endIdx else { return }

            let slice = Array(markdownLines[startIdx...endIdx])
            let content = slice.joined(separator: "\n")
            let startLine = markdownLineNumbers[startIdx]
            let endLine = markdownLineNumbers[endIdx]
            let blockID = nextBlockID(for: "markdown")

            blocks.append(BDMBlock(
                id: blockID,
                index: blocks.count,
                kind: .markdown,
                tag: "markdown",
                headerArg: nil,
                syntaxVersion: .v2,
                content: content,
                keyValues: [],
                startLine: startLine,
                endLine: endLine,
                isUnclosed: false
            ))
        }

        func flushV1(tag: String, startLine: Int, endLine: Int, isUnclosed: Bool) {
            let content = activeLines.joined(separator: "\n")
            let kind = BDMBlockKind(tagName: tag)
            let blockID = nextBlockID(for: tag)
            let kv = kind.isKeyValueBlock ? parseKeyValues(content) : []
            let media: BDMMediaItem? = (kind == .media) ? parseMedia(content, headerArg: nil, blockID: blockID) : nil
            let gallery: BDMGallerySpec? = (kind == .gallery) ? parseGallery(content, headerArg: nil, blockID: blockID) : nil
            let layout: BDMLayoutSpec? = (kind == .layout) ? parseLayout(content, tag: tag, headerArg: nil) : nil

            blocks.append(BDMBlock(
                id: blockID,
                index: blocks.count,
                kind: kind,
                tag: tag,
                headerArg: nil,
                syntaxVersion: .v1,
                content: content,
                keyValues: kv,
                media: media,
                gallery: gallery,
                layout: layout,
                startLine: startLine,
                endLine: endLine,
                isUnclosed: isUnclosed
            ))

            mode = .topLevel
            activeLines.removeAll(keepingCapacity: true)
            activeLineNumbers.removeAll(keepingCapacity: true)
        }

        func flushV2(tag: String, headerArg: String?, startLine: Int) {
            // Trim leading & trailing inter-block blank lines
            var startIdx = 0
            while startIdx < activeLines.count && activeLines[startIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                startIdx += 1
            }
            var endIdx = activeLines.count - 1
            while endIdx >= startIdx && activeLines[endIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                endIdx -= 1
            }

            let content: String
            let endLine: Int
            if startIdx <= endIdx {
                content = Array(activeLines[startIdx...endIdx]).joined(separator: "\n")
                endLine = activeLineNumbers[endIdx]
            } else {
                content = ""
                endLine = startLine
            }

            let kind = BDMBlockKind(tagName: tag)
            let idPrefix = (tag == "md") ? "markdown" : tag
            let blockID = nextBlockID(for: idPrefix)
            let kv = kind.isKeyValueBlock ? parseKeyValues(content) : []
            let media: BDMMediaItem? = (kind == .media) ? parseMedia(content, headerArg: headerArg, blockID: blockID) : nil
            let gallery: BDMGallerySpec? = (kind == .gallery) ? parseGallery(content, headerArg: headerArg, blockID: blockID) : nil
            let layout: BDMLayoutSpec? = (kind == .layout) ? parseLayout(content, tag: tag, headerArg: headerArg) : nil

            blocks.append(BDMBlock(
                id: blockID,
                index: blocks.count,
                kind: kind,
                tag: tag,
                headerArg: headerArg,
                syntaxVersion: .v2,
                content: content,
                keyValues: kv,
                media: media,
                gallery: gallery,
                layout: layout,
                startLine: startLine,
                endLine: endLine,
                isUnclosed: false
            ))

            mode = .topLevel
            activeLines.removeAll(keepingCapacity: true)
            activeLineNumbers.removeAll(keepingCapacity: true)
        }

        for (zeroIndex, line) in lines.enumerated() {
            let lineNumber = zeroIndex + 1

            // Update fenced code block state
            if let openChar = fenceChar {
                if isClosingFence(line, char: openChar, minLength: fenceLength) {
                    fenceChar = nil
                    fenceLength = 0
                }
                switch mode {
                case .topLevel:
                    markdownLines.append(line)
                    markdownLineNumbers.append(lineNumber)
                case .v1, .v2:
                    activeLines.append(line)
                    activeLineNumbers.append(lineNumber)
                }
                continue
            } else if let fence = detectOpeningFence(line) {
                fenceChar = fence.char
                fenceLength = fence.length
                switch mode {
                case .topLevel:
                    markdownLines.append(line)
                    markdownLineNumbers.append(lineNumber)
                case .v1, .v2:
                    activeLines.append(line)
                    activeLineNumbers.append(lineNumber)
                }
                continue
            }

            switch mode {
            case .v1(let tag, let startLine):
                if isClosingTagLine(line) {
                    flushV1(tag: tag, startLine: startLine, endLine: lineNumber, isUnclosed: false)
                } else {
                    activeLines.append(line)
                    activeLineNumbers.append(lineNumber)
                }

            case .v2(let tag, let headerArg, let startLine):
                if let nextV2 = extractV2Header(line) {
                    flushV2(tag: tag, headerArg: headerArg, startLine: startLine)
                    mode = .v2(tag: nextV2.tag, headerArg: nextV2.arg, startLine: lineNumber)
                } else if let nextV1 = extractOpeningTag(line) {
                    flushV2(tag: tag, headerArg: headerArg, startLine: startLine)
                    mode = .v1(tag: nextV1, startLine: lineNumber)
                } else {
                    activeLines.append(line)
                    activeLineNumbers.append(lineNumber)
                }

            case .topLevel:
                if let v2Header = extractV2Header(line) {
                    flushMarkdown()
                    mode = .v2(tag: v2Header.tag, headerArg: v2Header.arg, startLine: lineNumber)
                } else if let v1Tag = extractOpeningTag(line) {
                    flushMarkdown()
                    mode = .v1(tag: v1Tag, startLine: lineNumber)
                } else {
                    markdownLines.append(line)
                    markdownLineNumbers.append(lineNumber)
                }
            }
        }

        switch mode {
        case .topLevel:
            flushMarkdown()
        case .v1(let tag, let startLine):
            flushV1(tag: tag, startLine: startLine, endLine: lines.count, isUnclosed: true)
        case .v2(let tag, let headerArg, let startLine):
            flushV2(tag: tag, headerArg: headerArg, startLine: startLine)
        }

        return BDMDocument(
            relativePath: relativePath,
            blocks: blocks,
            rawText: normalized,
            docHash: docHash
        )
    }

    /// Parses key-value lines (`键名: 值` or `键名：值`) inside key-value BDM blocks.
    public static func parseKeyValues(_ content: String) -> [BDMKeyValue] {
        guard !content.isEmpty else { return [] }
        let lines = content.components(separatedBy: "\n")
        var result: [BDMKeyValue] = []

        for (idx, line) in lines.enumerated() {
            if let kv = parseSingleKeyValue(line, lineIndex: idx) {
                result.append(kv)
            }
        }

        return result
    }

    // MARK: - Multimedia & Custom Layout AST Parsers (BDM v2.0 & v1.1)

    /// Parses a `@media` / `<media>` block body into a typed `BDMMediaItem`.
    public static func parseMedia(
        _ content: String,
        headerArg: String? = nil,
        blockID: String = "media#0"
    ) -> BDMMediaItem {
        let kvs = parseKeyValues(content)
        var map: [String: String] = [:]
        for kv in kvs {
            let key = kv.key.lowercased()
            if map[key] == nil {
                map[key] = kv.value
            }
        }

        let src = nonEmpty(headerArg) ?? map["src"] ?? map["media"] ?? ""
        let kind = BDMMediaKind.resolve(explicitKind: map["kind"], src: src)
        let caption = nonEmpty(map["caption"])
        let alt = nonEmpty(map["alt"])
        let ratio = nonEmpty(map["ratio"])
        let width = nonEmpty(map["width"])

        return BDMMediaItem(
            id: "\(blockID):\(src)",
            src: src,
            kind: kind,
            caption: caption,
            alt: alt,
            ratio: ratio,
            width: width
        )
    }

    /// Parses a `@gallery` / `<gallery>` block body into a typed `BDMGallerySpec`.
    public static func parseGallery(
        _ content: String,
        headerArg: String? = nil,
        blockID: String = "gallery#0"
    ) -> BDMGallerySpec {
        var columns = headerArg
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .map { max(2, min($0, 3)) } ?? 2
        var items: [BDMMediaItem] = []

        let lines = content.components(separatedBy: "\n")
        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if let kv = parseSingleKeyValue(rawLine, lineIndex: idx) {
                let key = kv.key.lowercased()
                if key == "columns", let parsed = Int(kv.value) {
                    columns = max(2, min(parsed, 3))
                    continue
                }
                if key == "item" {
                    if let item = parseGalleryItemLine(kv.value, blockID: blockID, index: items.count) {
                        items.append(item)
                    }
                    continue
                }
            }

            // BDM v2.0 direct item line: `<src> | <caption>` or `<src>`
            if let item = parseGalleryItemLine(trimmed, blockID: blockID, index: items.count) {
                items.append(item)
            }
        }

        return BDMGallerySpec(columns: columns, items: items)
    }

    private static func parseGalleryItemLine(_ raw: String, blockID: String, index: Int) -> BDMMediaItem? {
        let src: String
        let caption: String?
        if let sepIdx = raw.firstIndex(where: { $0 == "|" || $0 == "｜" }) {
            src = raw[..<sepIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let cap = raw[raw.index(after: sepIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            caption = cap.isEmpty ? nil : cap
        } else {
            src = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            caption = nil
        }
        guard !src.isEmpty else { return nil }
        let kind = BDMMediaKind.infer(from: src)
        return BDMMediaItem(
            id: "\(blockID):\(index):\(src)",
            src: src,
            kind: kind,
            caption: caption
        )
    }

    /// Parses a `@hero`/`@columns`/`@split`/`@cards`/`@timeline` or legacy `<layout>` block into a typed `BDMLayoutSpec`.
    public static func parseLayout(
        _ content: String,
        tag: String = "layout",
        headerArg: String? = nil
    ) -> BDMLayoutSpec {
        let lines = content.components(separatedBy: "\n")

        // Split into header chunk (before first `---`) and section chunks (each with optional divider inline header)
        struct RawSectionChunk {
            let dividerArg: String?
            var lines: [String]
        }

        var headerLines: [String] = []
        var rawSections: [RawSectionChunk] = []
        var inSections = false

        for line in lines {
            if let divider = extractSectionDivider(line) {
                inSections = true
                rawSections.append(RawSectionChunk(dividerArg: divider.arg, lines: []))
            } else if inSections {
                rawSections[rawSections.count - 1].lines.append(line)
            } else {
                headerLines.append(line)
            }
        }

        let headerText = headerLines.joined(separator: "\n")
        let headerKVs = parseKeyValues(headerText)
        var headerMap: [String: String] = [:]
        for kv in headerKVs {
            let key = kv.key.lowercased()
            if headerMap[key] == nil {
                headerMap[key] = kv.value
            }
        }

        let normalizedTag = tag.lowercased()
        let isShorthandLayoutTag = ["hero", "columns", "split", "cards", "timeline"].contains(normalizedTag)
        let layoutType: BDMLayoutType = isShorthandLayoutTag
            ? BDMLayoutType(rawName: normalizedTag)
            : BDMLayoutType(rawName: headerMap["type"] ?? "columns")

        var columns = headerMap["columns"].flatMap { Int($0) }
        var ratio = nonEmpty(headerMap["ratio"])
        if let arg = nonEmpty(headerArg) {
            switch layoutType {
            case .columns, .cards:
                if columns == nil, let parsed = Int(arg) {
                    columns = parsed
                }
            case .split:
                if ratio == nil {
                    ratio = arg
                }
            default:
                break
            }
        }

        let eyebrow = nonEmpty(headerMap["eyebrow"])
        let title = nonEmpty(headerMap["title"])
        let accent = nonEmpty(headerMap["accent"])
        let titleAfter = nonEmpty(headerMap["title_after"] ?? headerMap["titleafter"] ?? headerMap["after"])
        let subtitle = nonEmpty(headerMap["subtitle"])
        let pills: [String] = {
            guard let rawPills = nonEmpty(headerMap["pills"]) else { return [] }
            return rawPills
                .components(separatedBy: CharacterSet(charactersIn: ",，"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }()

        var sections: [BDMLayoutSection] = []
        for chunk in rawSections {
            let hasContent = chunk.dividerArg != nil || !chunk.lines
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            guard hasContent else { continue }

            var badge: String?
            var secTitle: String?
            var secSubtitle: String?
            var mediaSrc: String?
            var mediaCaption: String?
            var dropcap = false
            var inBody = false
            var bodyLines: [String] = []
            var extraKVs: [BDMKeyValue] = []

            // Parse optional v2 `--- [dropcap | badge | title]` inline header
            if let divArg = chunk.dividerArg {
                let lowerDiv = divArg.lowercased()
                if lowerDiv == "dropcap" {
                    dropcap = true
                } else if let sepIdx = divArg.firstIndex(where: { $0 == "|" || $0 == "｜" }) {
                    let left = divArg[..<sepIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                    let right = divArg[divArg.index(after: sepIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if left.lowercased() == "dropcap" {
                        dropcap = true
                    } else if !left.isEmpty {
                        badge = left
                    }
                    if !right.isEmpty {
                        secTitle = right
                    }
                } else {
                    secTitle = divArg
                }
            }

            for (lineIdx, rawLine) in chunk.lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    if !bodyLines.isEmpty {
                        bodyLines.append("")
                    }
                    continue
                }

                if inBody {
                    bodyLines.append(rawLine)
                    continue
                }

                if let kv = parseSingleKeyValue(rawLine, lineIndex: lineIdx) {
                    switch kv.key.lowercased() {
                    case "badge":
                        badge = nonEmpty(kv.value)
                    case "title":
                        secTitle = nonEmpty(kv.value)
                    case "subtitle":
                        secSubtitle = nonEmpty(kv.value)
                    case "media", "src":
                        mediaSrc = nonEmpty(kv.value)
                    case "caption":
                        mediaCaption = nonEmpty(kv.value)
                    case "dropcap":
                        let flag = kv.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        dropcap = (flag == "true" || flag == "yes" || flag == "1")
                    case "body":
                        inBody = true
                        if !kv.value.isEmpty {
                            bodyLines.append(kv.value)
                        }
                    default:
                        let prosePunct = CharacterSet(charactersIn: "，。；！？,.")
                        if kv.key.count <= 24 && kv.key.rangeOfCharacter(from: prosePunct) == nil {
                            extraKVs.append(kv)
                        } else {
                            inBody = true
                            bodyLines.append(rawLine)
                        }
                    }
                } else {
                    inBody = true
                    bodyLines.append(rawLine)
                }
            }

            while bodyLines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
                bodyLines.removeLast()
            }

            sections.append(BDMLayoutSection(
                id: "section#\(sections.count)",
                badge: badge,
                title: secTitle,
                subtitle: secSubtitle,
                mediaSrc: mediaSrc,
                mediaCaption: mediaCaption,
                dropcap: dropcap,
                body: bodyLines.joined(separator: "\n"),
                keyValues: extraKVs
            ))
        }

        return BDMLayoutSpec(
            type: layoutType,
            columns: columns,
            ratio: ratio,
            eyebrow: eyebrow,
            title: title,
            accent: accent,
            titleAfter: titleAfter,
            subtitle: subtitle,
            pills: pills,
            sections: sections
        )
    }

    // MARK: - Line Matchers

    /// Matches BDM v2.0 header line: `^@([a-z][a-z0-9_-]*)(?:[ \t]+(.+?))?[ \t]*$`
    internal static func extractV2Header(_ line: String) -> (tag: String, arg: String?)? {
        guard line.hasPrefix("@") else { return nil }
        let afterAt = line.dropFirst()
        guard let firstChar = afterAt.first, firstChar.isASCII && firstChar >= "a" && firstChar <= "z" else {
            return nil
        }

        var idx = afterAt.startIndex
        while idx < afterAt.endIndex {
            let ch = afterAt[idx]
            let isTagChar = ch.isASCII && ((ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "_" || ch == "-")
            if isTagChar {
                idx = afterAt.index(after: idx)
            } else {
                break
            }
        }

        let tag = String(afterAt[..<idx])
        guard isValidTagName(tag) else { return nil }

        if idx == afterAt.endIndex {
            return (tag, nil)
        }

        let sep = afterAt[idx]
        guard sep == " " || sep == "\t" else {
            // Reject `@email.com` or `@user@host`
            return nil
        }

        let rest = afterAt[idx...].trimmingCharacters(in: .whitespaces)
        return (tag, rest.isEmpty ? nil : rest)
    }

    private struct SectionDivider {
        let arg: String?
    }

    /// Matches `---` or `--- <inline-arg>` section divider (rejects `----`).
    private static func extractSectionDivider(_ line: String) -> SectionDivider? {
        guard line.hasPrefix("---") else { return nil }
        let afterDashes = line.dropFirst(3)
        if afterDashes.isEmpty {
            return SectionDivider(arg: nil)
        }
        guard let first = afterDashes.first, first == " " || first == "\t" else {
            return nil
        }
        let rest = afterDashes.trimmingCharacters(in: .whitespaces)
        return SectionDivider(arg: rest.isEmpty ? nil : rest)
    }

    /// Matches legacy v1 opening tag `^<([a-z][a-z0-9_-]*)>[ \t]*$`
    internal static func extractOpeningTag(_ line: String) -> String? {
        let trimmedRight = trimTrailingHorizontalWhitespace(line)
        guard trimmedRight.hasPrefix("<"), trimmedRight.hasSuffix(">"), trimmedRight.count >= 3 else {
            return nil
        }
        let inner = String(trimmedRight.dropFirst().dropLast())
        guard isValidTagName(inner) else { return nil }
        return inner
    }

    /// Matches legacy v1 closing tag `^</>[ \t]*$`
    internal static func isClosingTagLine(_ line: String) -> Bool {
        trimTrailingHorizontalWhitespace(line) == "</>"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseSingleKeyValue(_ line: String, lineIndex: Int) -> BDMKeyValue? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            return nil
        }
        guard let colonIndex = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return nil
        }
        let rawKey = trimmed[..<colonIndex].trimmingCharacters(in: .whitespaces)
        let afterColon = trimmed[trimmed.index(after: colonIndex)...]
        let rawValue = afterColon.trimmingCharacters(in: .whitespaces)
        guard !rawKey.isEmpty else { return nil }
        let lowerKey = rawKey.lowercased()
        if (lowerKey == "http" || lowerKey == "https" || lowerKey == "file") && rawValue.hasPrefix("//") {
            return nil
        }
        return BDMKeyValue(key: rawKey, value: rawValue, rawLine: line, lineIndex: lineIndex)
    }

    private static func trimTrailingHorizontalWhitespace(_ line: String) -> String {
        var end = line.endIndex
        while end > line.startIndex {
            let prev = line.index(before: end)
            let ch = line[prev]
            if ch == " " || ch == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(line[..<end])
    }

    private static func detectOpeningFence(_ line: String) -> (char: Character, length: Int)? {
        var idx = line.startIndex
        var spaces = 0
        while idx < line.endIndex && line[idx] == " " && spaces < 3 {
            idx = line.index(after: idx)
            spaces += 1
        }
        guard idx < line.endIndex else { return nil }
        let fenceChar = line[idx]
        guard fenceChar == "`" || fenceChar == "~" else { return nil }

        var count = 0
        while idx < line.endIndex && line[idx] == fenceChar {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= 3 else { return nil }

        if fenceChar == "`" && line[idx...].contains("`") {
            return nil
        }
        return (fenceChar, count)
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        var idx = line.startIndex
        var spaces = 0
        while idx < line.endIndex && line[idx] == " " && spaces < 3 {
            idx = line.index(after: idx)
            spaces += 1
        }
        var count = 0
        while idx < line.endIndex && line[idx] == char {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= minLength else { return false }
        return line[idx...].allSatisfy { $0 == " " || $0 == "\t" }
    }
}
