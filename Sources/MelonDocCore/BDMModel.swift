import Foundation

/// Syntax version of a parsed BDM block (`.v2` header-only `@tag` is primary; `.v1` `<tag>...</>` is legacy read-compat).
public enum BDMSyntaxVersion: String, Codable, Sendable, Equatable, Hashable {
    case v1
    case v2
}

/// Semantic kind of a block within a BDM + Markdown document.
public enum BDMBlockKind: String, Codable, Sendable, Hashable, CaseIterable {
    case markdown = "markdown"
    case meta = "meta"
    case summary = "summary"
    case discipline = "discipline"
    case decision = "decision"
    case specs = "specs"
    case io = "io"
    case pitfalls = "pitfalls"
    case sources = "sources"
    case openQuestions = "open_questions"
    case log = "log"
    case media = "media"
    case gallery = "gallery"
    case layout = "layout"
    case custom = "custom"

    /// Maps a raw tag string (v2 shorthand or v1 canonical) to a known `BDMBlockKind`, falling back to `.custom`.
    public init(tagName: String) {
        let normalized = tagName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "md", "markdown":
            self = .markdown
        case "rule", "discipline":
            self = .discipline
        case "hero", "columns", "split", "cards", "timeline", "layout":
            self = .layout
        default:
            if let matched = BDMBlockKind(rawValue: normalized), matched != .custom {
                self = matched
            } else {
                self = .custom
            }
        }
    }

    /// Whether this block kind parses `key: value` / `键名：值` lines into structured `BDMKeyValue` pairs.
    public var isKeyValueBlock: Bool {
        switch self {
        case .meta, .specs, .io, .decision:
            return true
        default:
            return false
        }
    }

    /// Whether this block kind is rendered with the discipline warm highlight background.
    public var isHighlightBlock: Bool {
        self == .discipline
    }

    /// Human-readable Chinese/English label for UI navigation.
    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .meta: return "元信息"
        case .summary: return "摘要"
        case .discipline: return "纪律"
        case .decision: return "决策"
        case .specs: return "规格"
        case .io: return "输入输出"
        case .pitfalls: return "避坑"
        case .sources: return "来源"
        case .openQuestions: return "待决问题"
        case .log: return "日志"
        case .media: return "媒体"
        case .gallery: return "画廊"
        case .layout: return "布局"
        case .custom: return "自定义"
        }
    }
}

/// A parsed key-value line inside `<meta>`, `<specs>`, `<io>`, or `<decision>`.
public struct BDMKeyValue: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let key: String
    public let value: String
    public let rawLine: String
    public let lineIndex: Int

    public init(key: String, value: String, rawLine: String, lineIndex: Int) {
        self.id = "\(lineIndex):\(key)"
        self.key = key
        self.value = value
        self.rawLine = rawLine
        self.lineIndex = lineIndex
    }
}

/// Semantic media resource kind for `<media>` and `<gallery>` blocks (theme-agnostic).
public enum BDMMediaKind: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case image
    case video
    case audio
    case pdf
    case file

    /// Infers a `BDMMediaKind` from a file path or URL extension.
    public static func infer(from src: String) -> BDMMediaKind {
        let ext = ((src as NSString).pathExtension).lowercased()
        switch ext {
        case "png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "svg", "bmp", "tif", "tiff":
            return .image
        case "mp4", "mov", "m4v", "webm", "mkv", "avi":
            return .video
        case "mp3", "m4a", "wav", "aac", "flac", "ogg":
            return .audio
        case "pdf":
            return .pdf
        default:
            return .file
        }
    }

    /// Resolves `kind` from an optional explicit directive, falling back to extension inference.
    public static func resolve(explicitKind: String?, src: String) -> BDMMediaKind {
        if let explicitKind {
            let normalized = explicitKind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let matched = BDMMediaKind(rawValue: normalized) {
                return matched
            }
        }
        return infer(from: src)
    }
}

/// Pure semantic AST node for a `<media>` block or a single item inside `<gallery>`.
public struct BDMMediaItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let src: String
    public let kind: BDMMediaKind
    public let caption: String?
    public let alt: String?
    public let ratio: String?
    public let width: String?

    public init(
        id: String,
        src: String,
        kind: BDMMediaKind,
        caption: String? = nil,
        alt: String? = nil,
        ratio: String? = nil,
        width: String? = nil
    ) {
        self.id = id
        self.src = src
        self.kind = kind
        self.caption = caption
        self.alt = alt
        self.ratio = ratio
        self.width = width
    }
}

/// Pure semantic AST node for a `<gallery>` block.
public struct BDMGallerySpec: Codable, Sendable, Equatable, Hashable {
    public let columns: Int
    public let items: [BDMMediaItem]

    public init(columns: Int = 2, items: [BDMMediaItem]) {
        self.columns = max(1, min(columns, 4))
        self.items = items
    }
}

/// Semantic layout intent for a `<layout>` block (all visual styling lives strictly in the Renderer).
public enum BDMLayoutType: Sendable, Equatable, Hashable {
    case hero
    case split
    case columns
    case cards
    case timeline
    case custom(String)

    public init(rawName: String) {
        let normalized = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "hero": self = .hero
        case "split": self = .split
        case "columns": self = .columns
        case "cards": self = .cards
        case "timeline": self = .timeline
        default: self = .custom(normalized.isEmpty ? "columns" : normalized)
        }
    }

    public var rawValue: String {
        switch self {
        case .hero: return "hero"
        case .split: return "split"
        case .columns: return "columns"
        case .cards: return "cards"
        case .timeline: return "timeline"
        case .custom(let name): return name
        }
    }
}

extension BDMLayoutType: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawName: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A single `---`-delimited semantic section inside a `<layout>` block.
public struct BDMLayoutSection: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let badge: String?
    public let title: String?
    public let subtitle: String?
    public let mediaSrc: String?
    public let mediaCaption: String?
    public let dropcap: Bool
    public let body: String
    public let keyValues: [BDMKeyValue]

    public init(
        id: String,
        badge: String? = nil,
        title: String? = nil,
        subtitle: String? = nil,
        mediaSrc: String? = nil,
        mediaCaption: String? = nil,
        dropcap: Bool = false,
        body: String = "",
        keyValues: [BDMKeyValue] = []
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.mediaSrc = mediaSrc
        self.mediaCaption = mediaCaption
        self.dropcap = dropcap
        self.body = body
        self.keyValues = keyValues
    }

    /// Inferred media kind when `mediaSrc` is present.
    public var mediaKind: BDMMediaKind? {
        mediaSrc.map { BDMMediaKind.infer(from: $0) }
    }
}

/// Pure semantic AST node for a `<layout>` block.
public struct BDMLayoutSpec: Codable, Sendable, Equatable, Hashable {
    public let type: BDMLayoutType
    public let columns: Int?
    public let ratio: String?
    public let eyebrow: String?
    public let title: String?
    public let accent: String?
    public let titleAfter: String?
    public let subtitle: String?
    public let pills: [String]
    public let sections: [BDMLayoutSection]

    public init(
        type: BDMLayoutType,
        columns: Int? = nil,
        ratio: String? = nil,
        eyebrow: String? = nil,
        title: String? = nil,
        accent: String? = nil,
        titleAfter: String? = nil,
        subtitle: String? = nil,
        pills: [String] = [],
        sections: [BDMLayoutSection] = []
    ) {
        self.type = type
        self.columns = columns
        self.ratio = ratio
        self.eyebrow = eyebrow
        self.title = title
        self.accent = accent
        self.titleAfter = titleAfter
        self.subtitle = subtitle
        self.pills = pills
        self.sections = sections
    }
}

/// A single atomic block (either a BDM `<tag>...</>` block or a `.markdown` block).
public struct BDMBlock: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Deterministic block identifier: `<tag>#<occurrence>` (e.g. `meta#0`, `decision#1`, `markdown#0`).
    public let id: String
    /// 0-based sequential index in the document.
    public let index: Int
    /// Semantic kind of the block.
    public let kind: BDMBlockKind
    /// Exact tag name (e.g. `"meta"`, `"hero"`, `"columns"`, `"rule"`, `"decision"`, `"media"`, `"gallery"`, `"md"`, `"markdown"`).
    public let tag: String
    /// Optional inline argument on the v2 `@tag <arg>` header line (e.g. `"2"`, `"法则 · RULE"`, `"ADR-001 标题"`, `"assets/fig.png"`).
    public let headerArg: String?
    /// Syntax version this block was parsed from (`.v2` default; `.v1` for legacy `<tag>...</>`).
    public let syntaxVersion: BDMSyntaxVersion
    /// Raw body text inside the block (excluding opening header and any legacy closing `</>`).
    public let content: String
    /// Structured key-value pairs parsed from `content` for key-value block kinds.
    public let keyValues: [BDMKeyValue]
    /// Structured multimedia AST when `kind == .media`.
    public let media: BDMMediaItem?
    /// Structured gallery AST when `kind == .gallery`.
    public let gallery: BDMGallerySpec?
    /// Structured custom layout AST when `kind == .layout`.
    public let layout: BDMLayoutSpec?
    /// 1-based inclusive starting line number in the source document.
    public let startLine: Int
    /// 1-based inclusive ending line number in the source document.
    public let endLine: Int
    /// True if a legacy v1 block reached EOF before encountering `</>`.
    public let isUnclosed: Bool

    public init(
        id: String,
        index: Int,
        kind: BDMBlockKind,
        tag: String,
        headerArg: String? = nil,
        syntaxVersion: BDMSyntaxVersion = .v2,
        content: String,
        keyValues: [BDMKeyValue] = [],
        media: BDMMediaItem? = nil,
        gallery: BDMGallerySpec? = nil,
        layout: BDMLayoutSpec? = nil,
        startLine: Int,
        endLine: Int,
        isUnclosed: Bool = false
    ) {
        self.id = id
        self.index = index
        self.kind = kind
        self.tag = tag
        self.headerArg = headerArg
        self.syntaxVersion = syntaxVersion
        self.content = content
        self.keyValues = keyValues
        self.media = media
        self.gallery = gallery
        self.layout = layout
        self.startLine = startLine
        self.endLine = endLine
        self.isUnclosed = isUnclosed
    }

    public var isMarkdown: Bool { kind == .markdown }
    public var isBDM: Bool { kind != .markdown }
    public var openingTag: String {
        switch syntaxVersion {
        case .v2:
            if isMarkdown {
                return tag == "md" ? "@md" : ""
            }
            if let arg = headerArg, !arg.isEmpty {
                return "@\(tag) \(arg)"
            }
            return "@\(tag)"
        case .v1:
            return isBDM ? "<\(tag)>" : ""
        }
    }
    public var closingTag: String {
        switch syntaxVersion {
        case .v2:
            return ""
        case .v1:
            return isBDM ? "</>" : ""
        }
    }

    /// Optional semantic label parsed from v2 `@rule <label>` `headerArg` or legacy `<discipline>` leading `label:` line.
    public var disciplineLabel: String? {
        guard kind == .discipline else { return nil }
        if let arg = headerArg?.trimmingCharacters(in: .whitespacesAndNewlines), !arg.isEmpty {
            return arg
        }
        return parsedDisciplineParts().label
    }

    /// Body text of a `<discipline>` / `@rule` block with any leading `label:` directive stripped.
    public var disciplineBody: String {
        guard kind == .discipline else { return content }
        if let arg = headerArg?.trimmingCharacters(in: .whitespacesAndNewlines), !arg.isEmpty {
            return content
        }
        return parsedDisciplineParts().body
    }

    /// Optional inline decision header from v2 `@decision <code & title>` (e.g. `"ADR-001 本地纯文本目录作为唯一事实源"`).
    public var decisionHeader: String? {
        guard kind == .decision else { return nil }
        let trimmed = headerArg?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    /// Parsed decision code (e.g. `"ADR-001"`) and title from `decisionHeader`, if present.
    public var decisionCodeAndTitle: (code: String?, title: String)? {
        guard let header = decisionHeader else { return nil }
        let parts = header.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
        if parts.count == 2 {
            let first = String(parts[0])
            let second = String(parts[1]).trimmingCharacters(in: .whitespaces)
            let isCodeToken = first.contains("-") && first.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "-") }
            if isCodeToken && !second.isEmpty {
                return (first, second)
            }
        }
        return (nil, header)
    }

    private func parsedDisciplineParts() -> (label: String?, body: String) {
        let lines = content.components(separatedBy: "\n")
        guard let firstNonEmptyIdx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return (nil, content)
        }
        let firstLine = lines[firstNonEmptyIdx].trimmingCharacters(in: .whitespaces)
        guard let colonIdx = firstLine.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return (nil, content)
        }
        let key = firstLine[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
        guard key == "label" else {
            return (nil, content)
        }
        let value = firstLine[firstLine.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
        let remaining = lines.dropFirst(firstNonEmptyIdx + 1)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value.isEmpty ? nil : value, remaining)
    }
}

/// Errors thrown by BDM document operations and WorkspaceStore.
public enum WorkspaceError: Error, LocalizedError, Sendable, Equatable {
    case invalidPath(String)
    case documentNotFound(String)
    case blockNotFound(String)
    case invalidTag(String)
    case conflict(expected: String, actual: String)
    case ioError(String)
    case sqliteError(String)

    public var errorCode: String {
        switch self {
        case .invalidPath: return "INVALID_PATH"
        case .documentNotFound: return "DOCUMENT_NOT_FOUND"
        case .blockNotFound: return "BLOCK_NOT_FOUND"
        case .invalidTag: return "INVALID_TAG"
        case .conflict: return "CONFLICT"
        case .ioError: return "IO_ERROR"
        case .sqliteError: return "SQLITE_ERROR"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidPath(let path):
            return "Invalid or out-of-workspace path: \(path)"
        case .documentNotFound(let path):
            return "Document not found: \(path)"
        case .blockNotFound(let id):
            return "Block not found: \(id)"
        case .invalidTag(let tag):
            return "Invalid BDM tag name: \(tag)"
        case .conflict(let expected, let actual):
            return "Document hash conflict (expected \(expected), actual \(actual))"
        case .ioError(let message):
            return "I/O error: \(message)"
        case .sqliteError(let message):
            return "SQLite error: \(message)"
        }
    }
}

/// A parsed BDM + Markdown document.
public struct BDMDocument: Codable, Sendable, Equatable {
    public let relativePath: String
    public let blocks: [BDMBlock]
    public let rawText: String
    public let docHash: String

    public init(relativePath: String, blocks: [BDMBlock], rawText: String, docHash: String) {
        self.relativePath = relativePath
        self.blocks = blocks
        self.rawText = rawText
        self.docHash = docHash
    }

    /// Key-value metadata extracted from the first `<meta>` block.
    public var meta: [String: String] {
        guard let metaBlock = blocks.first(where: { $0.kind == .meta }) else {
            return [:]
        }
        var result: [String: String] = [:]
        for kv in metaBlock.keyValues {
            result[kv.key.lowercased()] = kv.value
        }
        return result
    }

    /// Document title resolved from `<meta> title`, first Markdown H1 heading, or filename.
    public var title: String {
        if let metaTitle = meta["title"], !metaTitle.isEmpty {
            return metaTitle
        }
        for block in blocks where block.kind == .markdown {
            for line in block.content.split(separator: "\n", omittingEmptySubsequences: false) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("# ") {
                    let heading = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    if !heading.isEmpty {
                        return heading
                    }
                }
            }
        }
        if !relativePath.isEmpty {
            let fileName = (relativePath as NSString).lastPathComponent
            if fileName.lowercased().hasSuffix(".md") {
                return String(fileName.dropLast(3))
            }
            return fileName
        }
        return "Untitled"
    }

    /// Tags parsed from `<meta> tags` (comma or Chinese comma separated).
    public var tags: [String] {
        guard let rawTags = meta["tags"], !rawTags.isEmpty else { return [] }
        return rawTags
            .components(separatedBy: CharacterSet(charactersIn: ",，"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var status: String? { meta["status"] }
    public var owner: String? { meta["owner"] }
    public var updated: String? { meta["updated"] }

    /// Total non-whitespace character count across the raw text.
    public var characterCount: Int {
        rawText.count
    }

    /// Approximate word/CJK-character count for status bar display.
    public var wordCount: Int {
        var count = 0
        var inAsciiWord = false
        for scalar in rawText.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0x3040...0x30FF).contains(scalar.value)
            {
                if inAsciiWord {
                    count += 1
                    inAsciiWord = false
                }
                count += 1
            } else if CharacterSet.alphanumerics.contains(scalar) {
                inAsciiWord = true
            } else {
                if inAsciiWord {
                    count += 1
                    inAsciiWord = false
                }
            }
        }
        if inAsciiWord {
            count += 1
        }
        return count
    }

    /// Looks up a block by canonical ID (e.g. `"decision#0"`, `"meta#0"`) or shorthand alias (`"meta"` -> `"meta#0"`).
    public func block(withID blockID: String) -> BDMBlock? {
        if let exact = blocks.first(where: { $0.id == blockID }) {
            return exact
        }
        if !blockID.contains("#") {
            let candidate = "\(blockID)#0"
            return blocks.first(where: { $0.id == candidate })
        }
        return nil
    }

    /// Looks up a block by its 0-based index.
    public func block(at index: Int) -> BDMBlock? {
        guard index >= 0 && index < blocks.count else { return nil }
        return blocks[index]
    }

    /// Returns all blocks matching a given tag name.
    public func blocks(withTag tag: String) -> [BDMBlock] {
        let normalized = tag.lowercased()
        return blocks.filter { $0.tag.lowercased() == normalized }
    }

    /// Resolves a block index from a blockID (exact or shorthand).
    public func indexOfBlock(withID blockID: String) -> Int? {
        if let exact = blocks.firstIndex(where: { $0.id == blockID }) {
            return exact
        }
        if !blockID.contains("#") {
            let candidate = "\(blockID)#0"
            return blocks.firstIndex(where: { $0.id == candidate })
        }
        return nil
    }

    // MARK: - Immutable Atomic Block Mutations

    /// Returns a new document with the target block's content (and optionally tag) updated.
    public func updatingBlock(
        id blockID: String,
        content: String,
        tag newTag: String? = nil
    ) throws -> (document: BDMDocument, updatedBlock: BDMBlock) {
        guard let idx = indexOfBlock(withID: blockID) else {
            throw WorkspaceError.blockNotFound(blockID)
        }
        return try updatingBlock(at: idx, content: content, tag: newTag)
    }

    /// Returns a new document with the block at `index` updated.
    public func updatingBlock(
        at index: Int,
        content: String,
        tag newTag: String? = nil
    ) throws -> (document: BDMDocument, updatedBlock: BDMBlock) {
        guard index >= 0 && index < blocks.count else {
            throw WorkspaceError.blockNotFound("index:\(index)")
        }
        var mutable = blocks
        let existing = mutable[index]
        let resolvedTag = try validateTagIfNeeded(newTag ?? existing.tag)
        let resolvedKind = BDMBlockKind(tagName: resolvedTag)
        let normalizedContent = normalizeBlockContent(content)
        let kv = resolvedKind.isKeyValueBlock ? BDMParser.parseKeyValues(normalizedContent) : []

        mutable[index] = BDMBlock(
            id: existing.id,
            index: index,
            kind: resolvedKind,
            tag: resolvedTag,
            headerArg: existing.headerArg,
            syntaxVersion: existing.syntaxVersion,
            content: normalizedContent,
            keyValues: kv,
            startLine: existing.startLine,
            endLine: existing.endLine,
            isUnclosed: false
        )

        let serialized = BDMSerializer.serialize(blocks: mutable)
        let reparsed = BDMParser.parse(serialized, relativePath: relativePath)
        let updated = reparsed.blocks[min(index, max(0, reparsed.blocks.count - 1))]
        return (reparsed, updated)
    }

    /// Returns a new document with a new block appended at the end or after `afterBlockID`.
    public func appendingBlock(
        tag: String,
        content: String,
        afterBlockID: String? = nil
    ) throws -> (document: BDMDocument, appendedBlock: BDMBlock) {
        let resolvedTag = try validateTagIfNeeded(tag)
        let resolvedKind = BDMBlockKind(tagName: resolvedTag)
        let normalizedContent = normalizeBlockContent(content)
        let kv = resolvedKind.isKeyValueBlock ? BDMParser.parseKeyValues(normalizedContent) : []

        var mutable = blocks
        let insertIndex: Int
        if let afterID = afterBlockID, !afterID.isEmpty {
            guard let afterIdx = indexOfBlock(withID: afterID) else {
                throw WorkspaceError.blockNotFound(afterID)
            }
            insertIndex = afterIdx + 1
        } else {
            insertIndex = mutable.count
        }

        let effectiveTag = (resolvedKind == .markdown && insertIndex > 0) ? "md" : resolvedTag
        let newBlock = BDMBlock(
            id: "\(effectiveTag)#new",
            index: insertIndex,
            kind: resolvedKind,
            tag: effectiveTag,
            headerArg: nil,
            syntaxVersion: .v2,
            content: normalizedContent,
            keyValues: kv,
            startLine: 1,
            endLine: 1,
            isUnclosed: false
        )
        mutable.insert(newBlock, at: insertIndex)

        let serialized = BDMSerializer.serialize(blocks: mutable)
        let reparsed = BDMParser.parse(serialized, relativePath: relativePath)
        let inserted = reparsed.blocks[min(insertIndex, max(0, reparsed.blocks.count - 1))]
        return (reparsed, inserted)
    }

    /// Returns a new document with the specified block removed.
    public func deletingBlock(id blockID: String) throws -> (document: BDMDocument, deletedBlock: BDMBlock) {
        guard let idx = indexOfBlock(withID: blockID) else {
            throw WorkspaceError.blockNotFound(blockID)
        }
        return try deletingBlock(at: idx)
    }

    /// Returns a new document with the block at `index` removed.
    public func deletingBlock(at index: Int) throws -> (document: BDMDocument, deletedBlock: BDMBlock) {
        guard index >= 0 && index < blocks.count else {
            throw WorkspaceError.blockNotFound("index:\(index)")
        }
        var mutable = blocks
        let deleted = mutable.remove(at: index)
        let serialized = BDMSerializer.serialize(blocks: mutable)
        let reparsed = BDMParser.parse(serialized, relativePath: relativePath)
        return (reparsed, deleted)
    }

    // MARK: - Helpers

    private func validateTagIfNeeded(_ rawTag: String) throws -> String {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "markdown" {
            return "markdown"
        }
        guard BDMParser.isValidTagName(trimmed) else {
            throw WorkspaceError.invalidTag(rawTag)
        }
        return trimmed
    }

    private func normalizeBlockContent(_ content: String) -> String {
        content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
    }
}
