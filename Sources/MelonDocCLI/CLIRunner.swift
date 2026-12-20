import Foundation
import MelonDocCore

/// Result of executing a single CLI command (facilitates both `main.swift` and unit tests).
public struct CLIResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Shared JSON DTOs for CLI `--json` and MCP tool responses.
enum DTO {
    struct BlockPayload: Codable, Sendable {
        let blockId: String
        let index: Int
        let kind: String
        let tag: String
        let headerArg: String?
        let syntaxVersion: String
        let content: String
        let keyValues: [KeyValuePayload]?
        let startLine: Int
        let endLine: Int

        init(from block: BDMBlock) {
            self.blockId = block.id
            self.index = block.index
            self.kind = block.kind.rawValue
            self.tag = block.tag
            self.headerArg = block.headerArg
            self.syntaxVersion = block.syntaxVersion.rawValue
            self.content = block.content
            self.keyValues = block.keyValues.isEmpty ? nil : block.keyValues.map {
                KeyValuePayload(key: $0.key, value: $0.value)
            }
            self.startLine = block.startLine
            self.endLine = block.endLine
        }
    }

    struct KeyValuePayload: Codable, Sendable {
        let key: String
        let value: String
    }

    struct DocumentListItem: Codable, Sendable {
        let path: String
        let title: String
        let tags: [String]
        let status: String?
        let blockCount: Int
        let pendingDiffCount: Int
        let updatedAt: Date
        let docHash: String

        init(from summary: DocumentSummary) {
            self.path = summary.relativePath
            self.title = summary.title
            self.tags = summary.tags
            self.status = summary.status
            self.blockCount = summary.blockCount
            self.pendingDiffCount = summary.pendingDiffCount
            self.updatedAt = summary.updatedAt
            self.docHash = summary.docHash
        }
    }

    struct ListResponse: Codable, Sendable {
        let documents: [DocumentListItem]
    }

    struct SearchMatchItem: Codable, Sendable {
        let path: String
        let title: String
        let blockId: String
        let tag: String
        let snippet: String
        let rank: Double

        init(from match: SearchMatch) {
            self.path = match.relativePath
            self.title = match.title
            self.blockId = match.blockID
            self.tag = match.tag
            self.snippet = match.snippet
            self.rank = match.rank
        }
    }

    struct SearchResponse: Codable, Sendable {
        let query: String
        let matches: [SearchMatchItem]
    }

    struct ReadBlocksResponse: Codable, Sendable {
        let path: String
        let title: String
        let docHash: String
        let blocks: [BlockPayload]
    }

    struct MutateBlockResponse: Codable, Sendable {
        let path: String
        let docHash: String
        let block: BlockPayload
    }

    struct DeleteBlockResponse: Codable, Sendable {
        let path: String
        let docHash: String
        let deletedBlockId: String
    }

    struct DiffEntryPayload: Codable, Sendable {
        let blockId: String
        let status: String
        let tag: String
        let kind: String
        let baselineContent: String?
        let currentContent: String?

        init(from entry: BlockDiffEntry) {
            self.blockId = entry.blockID
            self.status = entry.status.rawValue
            self.tag = entry.tag
            self.kind = entry.kind.rawValue
            self.baselineContent = entry.baselineBlock?.content
            self.currentContent = entry.currentBlock?.content
        }
    }

    struct DocumentDiffResponse: Codable, Sendable {
        let path: String
        let pendingCount: Int
        let entries: [DiffEntryPayload]
    }

    struct WorkspaceDiffResponse: Codable, Sendable {
        let pendingDocumentCount: Int
        let documents: [DocumentDiffResponse]
    }

    struct ErrorResponse: Codable, Sendable {
        let errorCode: String
        let message: String
        let expectedDocHash: String?
        let actualDocHash: String?
    }

    static func encodeJSON<T: Encodable>(_ value: T, pretty: Bool = true) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if pretty {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        } else {
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        }
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Executes parsed `melon-doc` CLI invocations against `WorkspaceStore`.
public enum CLIRunner {
    public static func execute(
        arguments: [String],
        currentDirectory: String = FileManager.default.currentDirectoryPath,
        stdinProvider: () -> String = { readAllStdin() }
    ) -> CLIResult {
        let invocation: CLIInvocation
        do {
            invocation = try CLIParser.parse(arguments, currentDirectory: currentDirectory)
        } catch {
            return CLIResult(
                exitCode: 2,
                stderr: "Error: \(error.localizedDescription)\nRun `melon-doc --help` for usage.\n"
            )
        }

        switch invocation.command {
        case .help:
            return CLIResult(exitCode: 0, stdout: CLIParser.usageText + "\n")
        case .version:
            return CLIResult(exitCode: 0, stdout: "melon-doc \(CLIParser.versionString)\n")
        case .mcp:
            // MCP is run directly via `MCPServer` from `main.swift`.
            return runMCPServer(workspacePath: invocation.workspacePath)
        default:
            break
        }

        do {
            let store = try openStore(at: invocation.workspacePath)
            let output = try executeCommand(
                invocation.command,
                store: store,
                jsonOutput: invocation.jsonOutput,
                stdinProvider: stdinProvider
            )
            return CLIResult(exitCode: 0, stdout: output.hasSuffix("\n") ? output : output + "\n")
        } catch let error as WorkspaceError {
            return formatError(error, jsonOutput: invocation.jsonOutput)
        } catch {
            if invocation.jsonOutput {
                let payload = DTO.ErrorResponse(
                    errorCode: "INTERNAL_ERROR",
                    message: error.localizedDescription,
                    expectedDocHash: nil,
                    actualDocHash: nil
                )
                let json = (try? DTO.encodeJSON(payload)) ?? "{\"errorCode\":\"INTERNAL_ERROR\"}"
                return CLIResult(exitCode: 1, stderr: json + "\n")
            }
            return CLIResult(exitCode: 1, stderr: "Error: \(error.localizedDescription)\n")
        }
    }

    // MARK: - Command Dispatch

    private static func executeCommand(
        _ command: CLICommand,
        store: WorkspaceStore,
        jsonOutput: Bool,
        stdinProvider: () -> String
    ) throws -> String {
        switch command {
        case .list(let prefix, let tag):
            let docs = try store.listDocuments(prefix: prefix, tag: tag)
            if jsonOutput {
                return try DTO.encodeJSON(DTO.ListResponse(documents: docs.map(DTO.DocumentListItem.init)))
            }
            return formatListText(docs)

        case .search(let query, let tag, let limit):
            // Ensure derived FTS5 index reflects current workspace files on disk.
            try store.rebuildSearchIndex()
            let matches = try store.search(query: query, tag: tag, limit: limit)
            if jsonOutput {
                return try DTO.encodeJSON(DTO.SearchResponse(
                    query: query,
                    matches: matches.map(DTO.SearchMatchItem.init)
                ))
            }
            return formatSearchText(query: query, matches: matches)

        case .readBlocks(let relPath, let blockIDs, let tags):
            let doc = try store.readDocument(relativePath: relPath)
            let filtered = filterBlocks(doc.blocks, blockIDs: blockIDs, tags: tags)
            if jsonOutput {
                return try DTO.encodeJSON(DTO.ReadBlocksResponse(
                    path: doc.relativePath,
                    title: doc.title,
                    docHash: doc.docHash,
                    blocks: filtered.map(DTO.BlockPayload.init)
                ))
            }
            return formatReadBlocksText(doc: doc, blocks: filtered)

        case .updateBlock(let relPath, let blockID, let content, let readFromStdin, let tag, let expectedDocHash):
            let resolvedContent = readFromStdin ? stdinProvider() : (content ?? "")
            let (doc, block) = try store.updateBlock(
                relativePath: relPath,
                blockID: blockID,
                content: resolvedContent,
                tag: tag,
                expectedDocHash: expectedDocHash,
                updateBaseline: false
            )
            if jsonOutput {
                return try DTO.encodeJSON(DTO.MutateBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    block: DTO.BlockPayload(from: block)
                ))
            }
            return "Updated \(block.id) in \(doc.relativePath) (docHash: \(String(doc.docHash.prefix(16))))"

        case .appendBlock(let relPath, let tag, let content, let readFromStdin, let afterBlockID, let expectedDocHash):
            let resolvedContent = readFromStdin ? stdinProvider() : (content ?? "")
            let (doc, block) = try store.appendBlock(
                relativePath: relPath,
                tag: tag,
                content: resolvedContent,
                afterBlockID: afterBlockID,
                expectedDocHash: expectedDocHash,
                updateBaseline: false
            )
            if jsonOutput {
                return try DTO.encodeJSON(DTO.MutateBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    block: DTO.BlockPayload(from: block)
                ))
            }
            return "Appended \(block.id) (@\(block.tag)) to \(doc.relativePath) (docHash: \(String(doc.docHash.prefix(16))))"

        case .deleteBlock(let relPath, let blockID, let expectedDocHash):
            let (doc, deletedID) = try store.deleteBlock(
                relativePath: relPath,
                blockID: blockID,
                expectedDocHash: expectedDocHash,
                updateBaseline: false
            )
            if jsonOutput {
                return try DTO.encodeJSON(DTO.DeleteBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    deletedBlockId: deletedID
                ))
            }
            return "Deleted \(deletedID) from \(doc.relativePath) (docHash: \(String(doc.docHash.prefix(16))))"

        case .diff(let maybePath):
            if let relPath = maybePath {
                let state = try store.reviewState(for: relPath)
                let pending = state.pendingEntries
                if jsonOutput {
                    return try DTO.encodeJSON(DTO.DocumentDiffResponse(
                        path: state.relativePath,
                        pendingCount: pending.count,
                        entries: pending.map(DTO.DiffEntryPayload.init)
                    ))
                }
                return formatDocumentDiffText(state)
            } else {
                let allPending = try store.allPendingReviews()
                if jsonOutput {
                    let docs = allPending.map { state in
                        DTO.DocumentDiffResponse(
                            path: state.relativePath,
                            pendingCount: state.pendingCount,
                            entries: state.pendingEntries.map(DTO.DiffEntryPayload.init)
                        )
                    }
                    return try DTO.encodeJSON(DTO.WorkspaceDiffResponse(
                        pendingDocumentCount: docs.count,
                        documents: docs
                    ))
                }
                return formatWorkspaceDiffText(allPending)
            }

        case .help, .version, .mcp:
            return ""
        }
    }

    // MARK: - Helpers

    static func openStore(at workspacePath: String) throws -> WorkspaceStore {
        let expanded = (workspacePath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, isDirectory: true)
        return try WorkspaceStore(rootURL: url)
    }

    static func filterBlocks(_ blocks: [BDMBlock], blockIDs: [String], tags: [String]) -> [BDMBlock] {
        var result = blocks
        if !blockIDs.isEmpty {
            let idSet = Set(blockIDs)
            let shorthandSet = Set(blockIDs.map { $0.contains("#") ? $0 : "\($0)#0" })
            result = result.filter { idSet.contains($0.id) || shorthandSet.contains($0.id) }
        }
        if !tags.isEmpty {
            let lowerTags = Set(tags.map { $0.lowercased() })
            result = result.filter { lowerTags.contains($0.tag.lowercased()) }
        }
        return result
    }

    private static func runMCPServer(workspacePath: String) -> CLIResult {
        do {
            let store = try openStore(at: workspacePath)
            try store.rebuildSearchIndex()
            let server = MCPServer(store: store)
            server.runStdio()
            return CLIResult(exitCode: 0)
        } catch {
            return CLIResult(exitCode: 1, stderr: "Error starting MCP server: \(error.localizedDescription)\n")
        }
    }

    private static func formatError(_ error: WorkspaceError, jsonOutput: Bool) -> CLIResult {
        if jsonOutput {
            let expected: String?
            let actual: String?
            if case .conflict(let exp, let act) = error {
                expected = exp
                actual = act
            } else {
                expected = nil
                actual = nil
            }
            let payload = DTO.ErrorResponse(
                errorCode: error.errorCode,
                message: error.localizedDescription,
                expectedDocHash: expected,
                actualDocHash: actual
            )
            let json = (try? DTO.encodeJSON(payload)) ?? "{\"errorCode\":\"\(error.errorCode)\"}"
            return CLIResult(exitCode: 1, stderr: json + "\n")
        }
        return CLIResult(exitCode: 1, stderr: "Error [\(error.errorCode)]: \(error.localizedDescription)\n")
    }

    private static func formatListText(_ docs: [DocumentSummary]) -> String {
        if docs.isEmpty {
            return "No Markdown documents found in workspace."
        }
        var lines: [String] = []
        for doc in docs {
            let diffBadge = doc.pendingDiffCount > 0 ? " [\(doc.pendingDiffCount) pending]" : ""
            let tagText = doc.tags.isEmpty ? "" : " (\(doc.tags.joined(separator: ", ")))"
            lines.append("\(doc.relativePath)  |  \(doc.title)  |  \(doc.blockCount) blocks\(diffBadge)\(tagText)")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatSearchText(query: String, matches: [SearchMatch]) -> String {
        if matches.isEmpty {
            return "No matches for \"\(query)\"."
        }
        var lines: [String] = []
        for match in matches {
            lines.append("\(match.relativePath) [\(match.blockID)] @\(match.tag) — \(match.snippet)")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatReadBlocksText(doc: BDMDocument, blocks: [BDMBlock]) -> String {
        var lines: [String] = []
        lines.append("# \(doc.relativePath) (hash: \(String(doc.docHash.prefix(16))), blocks: \(blocks.count))")
        for block in blocks {
            lines.append("")
            let header = block.isMarkdown
                ? "@md"
                : (block.headerArg.map { "@\(block.tag) \($0)" } ?? "@\(block.tag)")
            lines.append("[\(block.index)] \(block.id) \(header) (L\(block.startLine)-L\(block.endLine))")
            lines.append(block.content)
        }
        return lines.joined(separator: "\n")
    }

    private static func formatDocumentDiffText(_ state: BlockReviewState) -> String {
        let pending = state.pendingEntries
        if pending.isEmpty {
            return "No pending block diffs in \(state.relativePath)."
        }
        var lines: [String] = []
        lines.append("\(state.relativePath): \(pending.count) pending block diff(s)")
        for entry in pending {
            lines.append("")
            lines.append("[\(entry.status.rawValue.uppercased())] \(entry.blockID) @\(entry.tag)")
            if let base = entry.baselineBlock {
                for line in base.content.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append("  - \(line)")
                }
            }
            if let curr = entry.currentBlock {
                for line in curr.content.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append("  + \(line)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func formatWorkspaceDiffText(_ states: [BlockReviewState]) -> String {
        if states.isEmpty {
            return "No pending block diffs in workspace."
        }
        return states.map { formatDocumentDiffText($0) }.joined(separator: "\n\n---\n\n")
    }

    public static func readAllStdin() -> String {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }
}
