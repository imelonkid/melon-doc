import Foundation

/// A tree node representing a folder or document inside a local knowledge base workspace.
public struct WorkspaceNode: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { relativePath }
    public let name: String
    public let relativePath: String
    public let isDirectory: Bool
    public let isMarkdown: Bool
    public let children: [WorkspaceNode]?
    public let pendingDiffCount: Int

    public init(
        name: String,
        relativePath: String,
        isDirectory: Bool,
        isMarkdown: Bool,
        children: [WorkspaceNode]? = nil,
        pendingDiffCount: Int = 0
    ) {
        self.name = name
        self.relativePath = relativePath
        self.isDirectory = isDirectory
        self.isMarkdown = isMarkdown
        self.children = children
        self.pendingDiffCount = pendingDiffCount
    }
}

/// Summary metadata for a single `.md` document in the workspace.
public struct DocumentSummary: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { relativePath }
    public let relativePath: String
    public let title: String
    public let tags: [String]
    public let status: String?
    public let blockCount: Int
    public let pendingDiffCount: Int
    public let updatedAt: Date
    public let docHash: String

    public init(
        relativePath: String,
        title: String,
        tags: [String],
        status: String?,
        blockCount: Int,
        pendingDiffCount: Int,
        updatedAt: Date,
        docHash: String
    ) {
        self.relativePath = relativePath
        self.title = title
        self.tags = tags
        self.status = status
        self.blockCount = blockCount
        self.pendingDiffCount = pendingDiffCount
        self.updatedAt = updatedAt
        self.docHash = docHash
    }
}

/// Manages a local folder-based BDM + Markdown knowledge base workspace,
/// including baseline snapshots, block-level diff/review, atomic writes, and SQLite3 FTS5 search.
public final class WorkspaceStore: @unchecked Sendable {
    public let rootURL: URL
    public let metadataDirectoryURL: URL
    public let snapshotsDirectoryURL: URL
    public let searchIndexURL: URL

    private let standardizedRootPath: String
    private let fileManager = FileManager.default
    private let searchIndex: SearchIndex

    /// Opens a workspace at `rootURL`, creating `.melon-doc/snapshots/` and `.melon-doc/index.sqlite` as needed.
    public init(rootURL: URL) throws {
        let resolved = rootURL.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue else {
            throw WorkspaceError.invalidPath(resolved.path)
        }

        self.rootURL = resolved
        self.standardizedRootPath = resolved.path.hasSuffix("/") ? resolved.path : resolved.path + "/"
        self.metadataDirectoryURL = resolved.appendingPathComponent(".melon-doc", isDirectory: true)
        self.snapshotsDirectoryURL = metadataDirectoryURL.appendingPathComponent("snapshots", isDirectory: true)
        self.searchIndexURL = metadataDirectoryURL.appendingPathComponent("index.sqlite", isDirectory: false)

        try fileManager.createDirectory(at: snapshotsDirectoryURL, withIntermediateDirectories: true)
        self.searchIndex = try SearchIndex(databaseURL: searchIndexURL)
    }

    // MARK: - Path Sandboxing

    /// Resolves a relative path safely inside `rootURL`, preventing directory traversal or symlink escapes.
    public func resolveSafeURL(relativePath: String) throws -> URL {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else {
            throw WorkspaceError.invalidPath(relativePath)
        }
        let components = trimmed.split(separator: "/")
        if components.contains("..") || components.contains(".") {
            throw WorkspaceError.invalidPath(relativePath)
        }
        if let first = components.first, first == ".git" || first == ".melon-doc" {
            throw WorkspaceError.invalidPath(relativePath)
        }

        let candidate = rootURL.appendingPathComponent(trimmed).standardizedFileURL
        let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL

        guard resolved.path.hasPrefix(standardizedRootPath) else {
            throw WorkspaceError.invalidPath(relativePath)
        }
        return resolved
    }

    /// Normalizes a relative path (strips leading/trailing whitespace and redundant slashes).
    public func normalizeRelativePath(_ relativePath: String) throws -> String {
        let resolved = try resolveSafeURL(relativePath: relativePath)
        return String(resolved.path.dropFirst(standardizedRootPath.count))
    }

    // MARK: - Scanning & Listing

    /// Recursively scans the workspace into a tree of folders and `.md` files (optionally including attachments).
    /// - Parameters:
    ///   - includeAttachments: Whether to include non-Markdown files.
    ///   - maxDepth: Maximum folder nesting depth (default `3`: depth 1 = top-level folder, depth 2 = child folder,
    ///     depth 3 = grandchild folder; files inside depth-3 folders are included, deeper subfolders are omitted).
    public func scanTree(includeAttachments: Bool = false, maxDepth: Int = 3) throws -> [WorkspaceNode] {
        var visitedDirs: Set<String> = [rootURL.path]
        return try buildNodes(
            in: rootURL,
            relativePrefix: "",
            includeAttachments: includeAttachments,
            currentDepth: 0,
            maxDepth: max(0, maxDepth),
            visitedDirs: &visitedDirs
        )
    }

    /// Lists all `.md` documents in the workspace with optional subdirectory prefix, `<meta> tags`, and folder depth filtering.
    public func listDocuments(prefix: String? = nil, tag: String? = nil, maxDepth: Int = 3) throws -> [DocumentSummary] {
        let relPaths = try collectMarkdownRelativePaths(maxDepth: max(0, maxDepth))
        let normalizedPrefix = prefix?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTag = tag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var summaries: [DocumentSummary] = []
        for relPath in relPaths {
            if let normalizedPrefix, !normalizedPrefix.isEmpty, !relPath.hasPrefix(normalizedPrefix) {
                continue
            }
            let doc = try readDocument(relativePath: relPath)
            if let normalizedTag, !normalizedTag.isEmpty {
                let hasTag = doc.tags.contains { $0.lowercased() == normalizedTag }
                if !hasTag { continue }
            }

            let fileURL = try resolveSafeURL(relativePath: relPath)
            let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path)
            let updatedAt = (attrs?[.modificationDate] as? Date) ?? Date()
            let pendingCount = (try? reviewState(for: relPath).pendingCount) ?? 0

            summaries.append(DocumentSummary(
                relativePath: relPath,
                title: doc.title,
                tags: doc.tags,
                status: doc.status,
                blockCount: doc.blocks.count,
                pendingDiffCount: pendingCount,
                updatedAt: updatedAt,
                docHash: doc.docHash
            ))
        }

        return summaries.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    // MARK: - Document Read / Write

    /// Reads and parses a `.md` document from disk.
    public func readDocument(relativePath: String) throws -> BDMDocument {
        let normPath = try normalizeRelativePath(relativePath)
        let url = try resolveSafeURL(relativePath: normPath)
        guard fileManager.fileExists(atPath: url.path) else {
            throw WorkspaceError.documentNotFound(normPath)
        }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            return BDMParser.parse(text, relativePath: normPath)
        } catch {
            throw WorkspaceError.ioError("Failed to read \(normPath): \(error.localizedDescription)")
        }
    }

    /// Creates a new `.md` document, writes it atomically, initializes its baseline snapshot, and indexes it.
    @discardableResult
    public func createDocument(relativePath: String, content: String) throws -> BDMDocument {
        let normPath = try normalizeRelativePath(relativePath)
        let url = try resolveSafeURL(relativePath: normPath)
        let parentDir = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

        try atomicWrite(content, to: url)
        let doc = BDMParser.parse(content, relativePath: normPath)
        try writeSnapshot(doc.rawText, for: normPath)
        try searchIndex.index(document: doc)
        return doc
    }

    /// Saves full document text atomically to disk, refreshes FTS5 index, and optionally updates baseline snapshot.
    @discardableResult
    public func saveDocument(
        _ content: String,
        relativePath: String,
        updateBaseline: Bool = false
    ) throws -> BDMDocument {
        let normPath = try normalizeRelativePath(relativePath)
        let url = try resolveSafeURL(relativePath: normPath)

        // If not updating baseline and no snapshot exists yet, capture the pre-edit content as baseline first
        if !updateBaseline && fileManager.fileExists(atPath: url.path) {
            try ensureBaselineExists(for: normPath)
        }

        let parentDir = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        try atomicWrite(content, to: url)

        let doc = BDMParser.parse(content, relativePath: normPath)
        if updateBaseline {
            try writeSnapshot(doc.rawText, for: normPath)
        }
        try searchIndex.index(document: doc)
        return doc
    }

    /// Deletes a document, its snapshot, and its search index entries.
    public func deleteDocument(relativePath: String) throws {
        let normPath = try normalizeRelativePath(relativePath)
        let url = try resolveSafeURL(relativePath: normPath)
        guard fileManager.fileExists(atPath: url.path) else {
            throw WorkspaceError.documentNotFound(normPath)
        }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw WorkspaceError.ioError("Failed to delete \(normPath): \(error.localizedDescription)")
        }
        let snapURL = snapshotURL(for: normPath)
        if fileManager.fileExists(atPath: snapURL.path) {
            try? fileManager.removeItem(at: snapURL)
        }
        try searchIndex.removeDocument(relativePath: normPath)
    }

    // MARK: - Atomic Block Operations (CLI / MCP / UI)

    /// Atomically updates a single block in `relativePath` and persists to disk.
    /// By default `updateBaseline` is `false` so external/agent edits surface as pending block-level diffs.
    @discardableResult
    public func updateBlock(
        relativePath: String,
        blockID: String,
        content: String,
        tag: String? = nil,
        expectedDocHash: String? = nil,
        updateBaseline: Bool = false
    ) throws -> (document: BDMDocument, block: BDMBlock) {
        let normPath = try normalizeRelativePath(relativePath)
        let currentDoc = try readDocument(relativePath: normPath)
        try verifyConcurrencyHash(expected: expectedDocHash, actual: currentDoc.docHash)

        if !updateBaseline {
            try ensureBaselineExists(for: normPath, fallbackText: currentDoc.rawText)
        }

        let (updatedDoc, updatedBlock) = try currentDoc.updatingBlock(id: blockID, content: content, tag: tag)
        let url = try resolveSafeURL(relativePath: normPath)
        try atomicWrite(updatedDoc.rawText, to: url)

        if updateBaseline {
            try writeSnapshot(updatedDoc.rawText, for: normPath)
        }
        try searchIndex.index(document: updatedDoc)
        return (updatedDoc, updatedBlock)
    }

    /// Atomically appends (or inserts after `afterBlockID`) a new block in `relativePath` and persists to disk.
    @discardableResult
    public func appendBlock(
        relativePath: String,
        tag: String,
        content: String,
        afterBlockID: String? = nil,
        expectedDocHash: String? = nil,
        updateBaseline: Bool = false
    ) throws -> (document: BDMDocument, block: BDMBlock) {
        let normPath = try normalizeRelativePath(relativePath)
        let currentDoc = try readDocument(relativePath: normPath)
        try verifyConcurrencyHash(expected: expectedDocHash, actual: currentDoc.docHash)

        if !updateBaseline {
            try ensureBaselineExists(for: normPath, fallbackText: currentDoc.rawText)
        }

        let (updatedDoc, appendedBlock) = try currentDoc.appendingBlock(
            tag: tag,
            content: content,
            afterBlockID: afterBlockID
        )
        let url = try resolveSafeURL(relativePath: normPath)
        try atomicWrite(updatedDoc.rawText, to: url)

        if updateBaseline {
            try writeSnapshot(updatedDoc.rawText, for: normPath)
        }
        try searchIndex.index(document: updatedDoc)
        return (updatedDoc, appendedBlock)
    }

    /// Atomically deletes a single block in `relativePath` and persists to disk.
    @discardableResult
    public func deleteBlock(
        relativePath: String,
        blockID: String,
        expectedDocHash: String? = nil,
        updateBaseline: Bool = false
    ) throws -> (document: BDMDocument, deletedBlockID: String) {
        let normPath = try normalizeRelativePath(relativePath)
        let currentDoc = try readDocument(relativePath: normPath)
        try verifyConcurrencyHash(expected: expectedDocHash, actual: currentDoc.docHash)

        if !updateBaseline {
            try ensureBaselineExists(for: normPath, fallbackText: currentDoc.rawText)
        }

        let (updatedDoc, deletedBlock) = try currentDoc.deletingBlock(id: blockID)
        let url = try resolveSafeURL(relativePath: normPath)
        try atomicWrite(updatedDoc.rawText, to: url)

        if updateBaseline {
            try writeSnapshot(updatedDoc.rawText, for: normPath)
        }
        try searchIndex.index(document: updatedDoc)
        return (updatedDoc, deletedBlock.id)
    }

    // MARK: - Baseline Snapshots & Block-Level Diff Review

    /// Seeds baseline snapshots for all `.md` documents that do not have a snapshot yet.
    public func ensureBaselinesForAllDocuments() throws {
        let paths = try collectMarkdownRelativePaths()
        for relPath in paths {
            try ensureBaselineExists(for: relPath)
        }
    }

    /// Computes the current `BlockReviewState` comparing the saved baseline snapshot vs. disk content.
    public func reviewState(for relativePath: String) throws -> BlockReviewState {
        let normPath = try normalizeRelativePath(relativePath)
        let currentDoc = try readDocument(relativePath: normPath)
        let baselineDoc = readSnapshot(for: normPath) ?? currentDoc
        return BlockReviewState(relativePath: normPath, baseline: baselineDoc, current: currentDoc)
    }

    /// Returns `BlockReviewState` for all documents in the workspace that have at least 1 pending diff.
    public func allPendingReviews() throws -> [BlockReviewState] {
        let paths = try collectMarkdownRelativePaths()
        var pending: [BlockReviewState] = []
        for relPath in paths {
            let state = try reviewState(for: relPath)
            if state.hasPendingChanges {
                pending.append(state)
            }
        }
        return pending
    }

    /// Accepts a single block's diff (updates the persisted baseline snapshot for that block).
    @discardableResult
    public func acceptBlock(relativePath: String, blockID: String) throws -> BlockReviewState {
        let state = try reviewState(for: relativePath)
        let nextState = try state.accepting(blockID: blockID)
        try writeSnapshot(nextState.baseline.rawText, for: nextState.relativePath)
        return nextState
    }

    /// Reverts a single block's diff (restores that block in the workspace `.md` file on disk and re-indexes).
    @discardableResult
    public func revertBlock(relativePath: String, blockID: String) throws -> BlockReviewState {
        let state = try reviewState(for: relativePath)
        let nextState = try state.reverting(blockID: blockID)
        let url = try resolveSafeURL(relativePath: nextState.relativePath)
        try atomicWrite(nextState.current.rawText, to: url)
        try searchIndex.index(document: nextState.current)
        return nextState
    }

    /// Accepts all pending block diffs for `relativePath`.
    @discardableResult
    public func acceptAllBlocks(relativePath: String) throws -> BlockReviewState {
        let state = try reviewState(for: relativePath)
        let nextState = state.acceptingAll()
        try writeSnapshot(nextState.baseline.rawText, for: nextState.relativePath)
        return nextState
    }

    /// Reverts all pending block diffs for `relativePath` back to baseline and writes to disk.
    @discardableResult
    public func revertAllBlocks(relativePath: String) throws -> BlockReviewState {
        let state = try reviewState(for: relativePath)
        let nextState = state.revertingAll()
        let url = try resolveSafeURL(relativePath: nextState.relativePath)
        try atomicWrite(nextState.current.rawText, to: url)
        try searchIndex.index(document: nextState.current)
        return nextState
    }

    // MARK: - Search Index

    /// Rebuilds the derived SQLite3 FTS5 search index from all `.md` files on disk.
    public func rebuildSearchIndex() throws {
        let paths = try collectMarkdownRelativePaths()
        let docs = try paths.map { try readDocument(relativePath: $0) }
        try searchIndex.rebuild(documents: docs)
    }

    /// Refreshes the search index for a single document (e.g. after receiving a `DirectoryWatcher` event).
    public func refreshSearchIndex(for relativePath: String) throws {
        let normPath = try normalizeRelativePath(relativePath)
        let url = try resolveSafeURL(relativePath: normPath)
        if fileManager.fileExists(atPath: url.path) {
            let doc = try readDocument(relativePath: normPath)
            try searchIndex.index(document: doc)
        } else {
            try searchIndex.removeDocument(relativePath: normPath)
        }
    }

    /// Searches indexed documents and blocks using SQLite3 FTS5.
    public func search(query: String, tag: String? = nil, limit: Int = 20) throws -> [SearchMatch] {
        try searchIndex.search(query: query, tag: tag, limit: limit)
    }

    // MARK: - Watcher

    /// Creates a `DirectoryWatcher` configured for this workspace's `rootURL`.
    public func makeWatcher(latency: CFTimeInterval = 0.25) -> DirectoryWatcher {
        DirectoryWatcher(rootURL: rootURL, latency: latency)
    }

    // MARK: - Private Helpers

    private func verifyConcurrencyHash(expected: String?, actual: String) throws {
        guard let expected, !expected.isEmpty else { return }
        if expected != actual && !actual.hasPrefix(expected) {
            throw WorkspaceError.conflict(expected: expected, actual: actual)
        }
    }

    private func snapshotURL(for normalizedRelativePath: String) -> URL {
        snapshotsDirectoryURL.appendingPathComponent(normalizedRelativePath, isDirectory: false)
    }

    private func readSnapshot(for normalizedRelativePath: String) -> BDMDocument? {
        let url = snapshotURL(for: normalizedRelativePath)
        guard fileManager.fileExists(atPath: url.path),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }
        return BDMParser.parse(text, relativePath: normalizedRelativePath)
    }

    private func writeSnapshot(_ text: String, for normalizedRelativePath: String) throws {
        let url = snapshotURL(for: normalizedRelativePath)
        let dir = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try atomicWrite(text, to: url)
    }

    private func ensureBaselineExists(for normalizedRelativePath: String, fallbackText: String? = nil) throws {
        let snapURL = snapshotURL(for: normalizedRelativePath)
        guard !fileManager.fileExists(atPath: snapURL.path) else { return }
        if let fallbackText {
            try writeSnapshot(fallbackText, for: normalizedRelativePath)
        } else {
            let doc = try readDocument(relativePath: normalizedRelativePath)
            try writeSnapshot(doc.rawText, for: normalizedRelativePath)
        }
    }

    /// Atomically writes UTF-8 text via a temporary file in the same directory + POSIX `rename`.
    private func atomicWrite(_ text: String, to destinationURL: URL) throws {
        let dir = destinationURL.deletingLastPathComponent()
        let tempName = ".\(destinationURL.lastPathComponent).tmp.\(UUID().uuidString)"
        let tempURL = dir.appendingPathComponent(tempName)

        do {
            guard let data = text.data(using: .utf8) else {
                throw WorkspaceError.ioError("Failed to encode UTF-8 data")
            }
            try data.write(to: tempURL, options: [])
            if rename(tempURL.path, destinationURL.path) != 0 {
                let code = errno
                try? fileManager.removeItem(at: tempURL)
                throw WorkspaceError.ioError("POSIX rename failed with errno \(code)")
            }
        } catch let err as WorkspaceError {
            throw err
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw WorkspaceError.ioError("Atomic write failed: \(error.localizedDescription)")
        }
    }

    private func collectMarkdownRelativePaths(maxDepth: Int = 3) throws -> [String] {
        var result: [String] = []
        var visitedDirs: Set<String> = [rootURL.path]
        try collectMarkdownPaths(
            in: rootURL,
            relativePrefix: "",
            currentDepth: 0,
            maxDepth: max(0, maxDepth),
            visitedDirs: &visitedDirs,
            into: &result
        )
        return result.sorted()
    }

    private func collectMarkdownPaths(
        in directory: URL,
        relativePrefix: String,
        currentDepth: Int,
        maxDepth: Int,
        visitedDirs: inout Set<String>,
        into result: inout [String]
    ) throws {
        let items: [URL]
        do {
            items = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw WorkspaceError.ioError("Failed to list directory \(directory.path): \(error.localizedDescription)")
        }

        for item in items {
            let name = item.lastPathComponent
            if name.hasPrefix(".") || name == ".git" || name == ".melon-doc" || name == "node_modules" {
                continue
            }
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                continue
            }
            let isDir = values?.isDirectory ?? false
            let relPath = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"

            if isDir {
                let nextDepth = currentDepth + 1
                guard nextDepth <= maxDepth else { continue }
                let canonical = item.resolvingSymlinksInPath().standardizedFileURL.path
                guard visitedDirs.insert(canonical).inserted else { continue }
                try collectMarkdownPaths(
                    in: item,
                    relativePrefix: relPath,
                    currentDepth: nextDepth,
                    maxDepth: maxDepth,
                    visitedDirs: &visitedDirs,
                    into: &result
                )
            } else if name.lowercased().hasSuffix(".md") {
                result.append(relPath)
            }
        }
    }

    private func buildNodes(
        in directory: URL,
        relativePrefix: String,
        includeAttachments: Bool,
        currentDepth: Int,
        maxDepth: Int,
        visitedDirs: inout Set<String>
    ) throws -> [WorkspaceNode] {
        let items: [URL]
        do {
            items = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw WorkspaceError.ioError("Failed to scan directory \(directory.path): \(error.localizedDescription)")
        }

        var folders: [WorkspaceNode] = []
        var files: [WorkspaceNode] = []

        for item in items {
            let name = item.lastPathComponent
            if name.hasPrefix(".") || name == ".git" || name == ".melon-doc" || name == "node_modules" {
                continue
            }
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                continue
            }
            let isDir = values?.isDirectory ?? false
            let relPath = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"

            if isDir {
                let nextDepth = currentDepth + 1
                guard nextDepth <= maxDepth else { continue }
                let canonical = item.resolvingSymlinksInPath().standardizedFileURL.path
                guard visitedDirs.insert(canonical).inserted else { continue }
                let children = try buildNodes(
                    in: item,
                    relativePrefix: relPath,
                    includeAttachments: includeAttachments,
                    currentDepth: nextDepth,
                    maxDepth: maxDepth,
                    visitedDirs: &visitedDirs
                )
                let folderPending = children.reduce(0) { $0 + $1.pendingDiffCount }
                folders.append(WorkspaceNode(
                    name: name,
                    relativePath: relPath,
                    isDirectory: true,
                    isMarkdown: false,
                    children: children,
                    pendingDiffCount: folderPending
                ))
            } else {
                let isMd = name.lowercased().hasSuffix(".md")
                if !isMd && !includeAttachments {
                    continue
                }
                let pendingCount = isMd ? ((try? reviewState(for: relPath).pendingCount) ?? 0) : 0
                files.append(WorkspaceNode(
                    name: name,
                    relativePath: relPath,
                    isDirectory: false,
                    isMarkdown: isMd,
                    children: nil,
                    pendingDiffCount: pendingCount
                ))
            }
        }

        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return folders + files
    }
}
