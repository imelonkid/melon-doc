import Foundation
import MelonDocCore

/// Standard MCP (Model Context Protocol) JSON-RPC 2.0 server over stdio.
/// Supports both newline-delimited JSON (standard MCP stdio transport) and `Content-Length` framed messages.
public final class MCPServer {
    public static let defaultProtocolVersion = "2024-11-05"
    public static let serverName = "melon-doc"
    public static let serverVersion = CLIParser.versionString

    private let store: WorkspaceStore

    public init(store: WorkspaceStore) {
        self.store = store
    }

    /// Runs the blocking stdio JSON-RPC loop until EOF.
    public func runStdio() {
        runLoop(input: FileHandle.standardInput, output: FileHandle.standardOutput)
    }

    /// Runs the JSON-RPC loop against arbitrary `FileHandle` streams (useful for integration testing).
    public func runLoop(input: FileHandle, output: FileHandle) {
        var buffer = Data()
        let chunkSize = 4096

        while true {
            let chunk = input.availableData
            if chunk.isEmpty {
                // EOF — process any remaining buffered NDJSON message if present.
                if !buffer.isEmpty {
                    let trimmed = String(decoding: buffer, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty, let response = handleMessage(Data(trimmed.utf8)) {
                        writeNDJSON(response, to: output)
                    }
                }
                break
            }
            buffer.append(chunk)

            // Drain all complete messages from buffer.
            while let (messageData, useContentLength) = extractNextMessage(from: &buffer) {
                guard let responseData = handleMessage(messageData) else { continue }
                if useContentLength {
                    writeContentLengthFramed(responseData, to: output)
                } else {
                    writeNDJSON(responseData, to: output)
                }
            }
            _ = chunkSize
        }
    }

    /// Processes a single JSON-RPC 2.0 request/notification payload and returns a JSON-RPC 2.0 response payload,
    /// or `nil` for notifications (messages without an `id`).
    public func handleMessage(_ data: Data) -> Data? {
        let request: JSONValue
        do {
            request = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            return encodeResponse(errorResponse(
                id: .null,
                code: -32700,
                message: "Parse error: \(error.localizedDescription)"
            ))
        }

        guard let obj = request.objectValue else {
            return encodeResponse(errorResponse(
                id: .null,
                code: -32600,
                message: "Invalid Request: expected JSON object"
            ))
        }

        let id = obj["id"]
        guard let method = obj["method"]?.stringValue else {
            if id == nil { return nil }
            return encodeResponse(errorResponse(
                id: id ?? .null,
                code: -32600,
                message: "Invalid Request: missing method"
            ))
        }

        let params = obj["params"]?.objectValue ?? [:]

        // Notifications have no `id` and must not elicit a response.
        if id == nil {
            return nil
        }

        let responseID = id ?? .null

        switch method {
        case "initialize":
            let clientVersion = params["protocolVersion"]?.stringValue
            let protocolVersion = (clientVersion?.isEmpty == false) ? clientVersion! : Self.defaultProtocolVersion
            let result: JSONValue = .object([
                "protocolVersion": .string(protocolVersion),
                "capabilities": .object([
                    "tools": .object([
                        "listChanged": .bool(false)
                    ])
                ]),
                "serverInfo": .object([
                    "name": .string(Self.serverName),
                    "version": .string(Self.serverVersion)
                ])
            ])
            return encodeResponse(successResponse(id: responseID, result: result))

        case "ping":
            return encodeResponse(successResponse(id: responseID, result: .object([:])))

        case "tools/list":
            let result: JSONValue = .object([
                "tools": .array(toolDefinitions())
            ])
            return encodeResponse(successResponse(id: responseID, result: result))

        case "tools/call":
            guard let toolName = params["name"]?.stringValue, !toolName.isEmpty else {
                return encodeResponse(errorResponse(
                    id: responseID,
                    code: -32602,
                    message: "Invalid params: missing tool name"
                ))
            }
            let arguments = params["arguments"]?.objectValue ?? [:]
            let toolResult = callTool(name: toolName, arguments: arguments)
            return encodeResponse(successResponse(id: responseID, result: toolResult))

        default:
            return encodeResponse(errorResponse(
                id: responseID,
                code: -32601,
                message: "Method not found: \(method)"
            ))
        }
    }

    // MARK: - MCP Tool Definitions

    private func toolDefinitions() -> [JSONValue] {
        [
            toolSchema(
                name: "list_documents",
                description: "List Markdown / BDM v2.0 documents in the local knowledge base workspace with block counts and pending diff counts.",
                properties: [
                    "prefix": .object([
                        "type": .string("string"),
                        "description": .string("Optional relative directory prefix filter.")
                    ]),
                    "tag": .object([
                        "type": .string("string"),
                        "description": .string("Optional @meta tag filter.")
                    ])
                ],
                required: []
            ),
            toolSchema(
                name: "search_documents",
                description: "Search across all indexed BDM v2.0 (@block) and Markdown blocks using SQLite FTS5.",
                properties: [
                    "query": .object([
                        "type": .string("string"),
                        "description": .string("Full-text search query string.")
                    ]),
                    "tag": .object([
                        "type": .string("string"),
                        "description": .string("Optional BDM v2.0 block tag filter (e.g. meta, summary, decision, rule, hero, columns, media, specs).")
                    ]),
                    "limit": .object([
                        "type": .string("integer"),
                        "description": .string("Maximum number of matches to return (default: 20).")
                    ])
                ],
                required: ["query"]
            ),
            toolSchema(
                name: "read_blocks",
                description: "Read structured BDM v2.0 (@block, header-only with zero closing `</>`) and Markdown blocks from a document with deterministic block IDs, tags, headerArg, line ranges, and docHash.",
                properties: [
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Document path relative to the workspace root.")
                    ]),
                    "blockIds": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Optional list of block IDs to include (e.g. [\"meta#0\", \"decision#0\"]).")
                    ]),
                    "tags": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Optional list of block tags to include.")
                    ])
                ],
                required: ["path"]
            ),
            toolSchema(
                name: "update_block",
                description: "Atomically update a single BDM v2.0 (@block) or Markdown block and save to disk while preserving baseline snapshot for UI diff review. BDM v2.0 uses header-only `@tag [arg]` syntax with zero `</>` closing tags.",
                properties: [
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Document path relative to the workspace root.")
                    ]),
                    "blockId": .object([
                        "type": .string("string"),
                        "description": .string("Deterministic block ID (e.g. decision#0, rule#0, columns#0, or shorthand decision).")
                    ]),
                    "index": .object([
                        "type": .string("integer"),
                        "description": .string("Alternative 0-based block index if blockId is not provided.")
                    ]),
                    "content": .object([
                        "type": .string("string"),
                        "description": .string("New body content for the block (excluding the `@tag [arg]` header line; no `</>` needed).")
                    ]),
                    "tag": .object([
                        "type": .string("string"),
                        "description": .string("Optional replacement BDM v2.0 tag name (e.g. meta, summary, decision, rule, hero, columns, media, md).")
                    ]),
                    "expectedDocHash": .object([
                        "type": .string("string"),
                        "description": .string("Optional optimistic concurrency SHA-256 docHash from read_blocks.")
                    ])
                ],
                required: ["path", "content"]
            ),
            toolSchema(
                name: "append_block",
                description: "Atomically append or insert a new BDM v2.0 header-only `@block` (zero `</>`) or Markdown block in a document while preserving baseline snapshot for UI diff review.",
                properties: [
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Document path relative to the workspace root.")
                    ]),
                    "tag": .object([
                        "type": .string("string"),
                        "description": .string("BDM v2.0 tag name without `@` (e.g. meta, summary, decision, rule, hero, columns, split, cards, timeline, media, gallery, log, or `markdown`/`md`).")
                    ]),
                    "content": .object([
                        "type": .string("string"),
                        "description": .string("Body content of the new block (no `</>` closing tag).")
                    ]),
                    "afterBlockId": .object([
                        "type": .string("string"),
                        "description": .string("Optional block ID after which to insert the new block.")
                    ]),
                    "expectedDocHash": .object([
                        "type": .string("string"),
                        "description": .string("Optional optimistic concurrency SHA-256 docHash from read_blocks.")
                    ])
                ],
                required: ["path", "tag", "content"]
            ),
            toolSchema(
                name: "delete_block",
                description: "Atomically delete a single BDM v2.0 (@block) or Markdown block from a document while preserving baseline snapshot for UI diff review.",
                properties: [
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Document path relative to the workspace root.")
                    ]),
                    "blockId": .object([
                        "type": .string("string"),
                        "description": .string("Deterministic block ID to delete.")
                    ]),
                    "index": .object([
                        "type": .string("integer"),
                        "description": .string("Alternative 0-based block index if blockId is not provided.")
                    ]),
                    "expectedDocHash": .object([
                        "type": .string("string"),
                        "description": .string("Optional optimistic concurrency SHA-256 docHash from read_blocks.")
                    ])
                ],
                required: ["path"]
            )
        ]
    }

    private func toolSchema(
        name: String,
        description: String,
        properties: [String: JSONValue],
        required: [String]
    ) -> JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map(JSONValue.string))
            ])
        ])
    }

    // MARK: - Tool Execution

    private func callTool(name: String, arguments: [String: JSONValue]) -> JSONValue {
        do {
            switch name {
            case "list_documents":
                let prefix = arguments["prefix"]?.stringValue
                let tag = arguments["tag"]?.stringValue
                let docs = try store.listDocuments(prefix: prefix, tag: tag)
                let text = try DTO.encodeJSON(DTO.ListResponse(documents: docs.map(DTO.DocumentListItem.init)))
                return toolSuccess(text: text)

            case "search_documents":
                guard let query = arguments["query"]?.stringValue, !query.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: query")
                }
                let tag = arguments["tag"]?.stringValue
                let limit = arguments["limit"]?.intValue ?? 20
                let matches = try store.search(query: query, tag: tag, limit: limit)
                let text = try DTO.encodeJSON(DTO.SearchResponse(
                    query: query,
                    matches: matches.map(DTO.SearchMatchItem.init)
                ))
                return toolSuccess(text: text)

            case "read_blocks":
                guard let path = arguments["path"]?.stringValue, !path.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: path")
                }
                let blockIDs = arguments["blockIds"]?.arrayValue?.compactMap(\.stringValue) ?? []
                let tags = arguments["tags"]?.arrayValue?.compactMap(\.stringValue) ?? []
                let doc = try store.readDocument(relativePath: path)
                let filtered = CLIRunner.filterBlocks(doc.blocks, blockIDs: blockIDs, tags: tags)
                let text = try DTO.encodeJSON(DTO.ReadBlocksResponse(
                    path: doc.relativePath,
                    title: doc.title,
                    docHash: doc.docHash,
                    blocks: filtered.map(DTO.BlockPayload.init)
                ))
                return toolSuccess(text: text)

            case "update_block":
                guard let path = arguments["path"]?.stringValue, !path.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: path")
                }
                guard let content = arguments["content"]?.stringValue else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: content")
                }
                let blockID = try resolveBlockID(
                    path: path,
                    blockID: arguments["blockId"]?.stringValue,
                    index: arguments["index"]?.intValue
                )
                let tag = arguments["tag"]?.stringValue
                let expectedHash = arguments["expectedDocHash"]?.stringValue
                let (doc, block) = try store.updateBlock(
                    relativePath: path,
                    blockID: blockID,
                    content: content,
                    tag: tag,
                    expectedDocHash: expectedHash,
                    updateBaseline: false
                )
                let text = try DTO.encodeJSON(DTO.MutateBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    block: DTO.BlockPayload(from: block)
                ))
                return toolSuccess(text: text)

            case "append_block":
                guard let path = arguments["path"]?.stringValue, !path.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: path")
                }
                guard let tag = arguments["tag"]?.stringValue, !tag.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: tag")
                }
                guard let content = arguments["content"]?.stringValue else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: content")
                }
                let afterBlockID = arguments["afterBlockId"]?.stringValue
                let expectedHash = arguments["expectedDocHash"]?.stringValue
                let (doc, block) = try store.appendBlock(
                    relativePath: path,
                    tag: tag,
                    content: content,
                    afterBlockID: afterBlockID,
                    expectedDocHash: expectedHash,
                    updateBaseline: false
                )
                let text = try DTO.encodeJSON(DTO.MutateBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    block: DTO.BlockPayload(from: block)
                ))
                return toolSuccess(text: text)

            case "delete_block":
                guard let path = arguments["path"]?.stringValue, !path.isEmpty else {
                    return toolError(code: "INVALID_PARAMS", message: "Missing required argument: path")
                }
                let blockID = try resolveBlockID(
                    path: path,
                    blockID: arguments["blockId"]?.stringValue,
                    index: arguments["index"]?.intValue
                )
                let expectedHash = arguments["expectedDocHash"]?.stringValue
                let (doc, deletedID) = try store.deleteBlock(
                    relativePath: path,
                    blockID: blockID,
                    expectedDocHash: expectedHash,
                    updateBaseline: false
                )
                let text = try DTO.encodeJSON(DTO.DeleteBlockResponse(
                    path: doc.relativePath,
                    docHash: doc.docHash,
                    deletedBlockId: deletedID
                ))
                return toolSuccess(text: text)

            default:
                return toolError(code: "UNKNOWN_TOOL", message: "Unknown tool: \(name)")
            }
        } catch let error as WorkspaceError {
            let expected: String?
            let actual: String?
            if case .conflict(let exp, let act) = error {
                expected = exp
                actual = act
            } else {
                expected = nil
                actual = nil
            }
            return toolError(
                code: error.errorCode,
                message: error.localizedDescription,
                expectedDocHash: expected,
                actualDocHash: actual
            )
        } catch {
            return toolError(code: "INTERNAL_ERROR", message: error.localizedDescription)
        }
    }

    private func resolveBlockID(path: String, blockID: String?, index: Int?) throws -> String {
        if let blockID, !blockID.isEmpty {
            return blockID
        }
        if let index {
            let doc = try store.readDocument(relativePath: path)
            guard let block = doc.block(at: index) else {
                throw WorkspaceError.blockNotFound("index:\(index)")
            }
            return block.id
        }
        throw WorkspaceError.blockNotFound("missing blockId or index")
    }

    private func toolSuccess(text: String) -> JSONValue {
        .object([
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text)
                ])
            ]),
            "isError": .bool(false)
        ])
    }

    private func toolError(
        code: String,
        message: String,
        expectedDocHash: String? = nil,
        actualDocHash: String? = nil
    ) -> JSONValue {
        let payload = DTO.ErrorResponse(
            errorCode: code,
            message: message,
            expectedDocHash: expectedDocHash,
            actualDocHash: actualDocHash
        )
        let text = (try? DTO.encodeJSON(payload)) ?? "{\"errorCode\":\"\(code)\",\"message\":\"\(message)\"}"
        return .object([
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text)
                ])
            ]),
            "isError": .bool(true)
        ])
    }

    // MARK: - JSON-RPC Framing Helpers

    private func successResponse(id: JSONValue, result: JSONValue) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result
        ])
    }

    private func errorResponse(id: JSONValue, code: Int, message: String) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object([
                "code": .int(code),
                "message": .string(message)
            ])
        ])
    }

    private func encodeResponse(_ response: JSONValue) -> Data? {
        try? response.toCompactJSONData()
    }

    /// Extracts either a `Content-Length` framed payload or a newline-delimited JSON line from `buffer`.
    private func extractNextMessage(from buffer: inout Data) -> (Data, Bool)? {
        // Trim leading blank lines / whitespace only if not inside a Content-Length body.
        while let first = buffer.first, first == 0x0A || first == 0x0D {
            buffer.removeFirst()
        }
        guard !buffer.isEmpty else { return nil }

        // Check for Content-Length header framing.
        let headerPrefix = Data("Content-Length:".utf8)
        if buffer.count >= headerPrefix.count &&
            buffer.prefix(headerPrefix.count).elementsEqual(headerPrefix)
        {
            let separator = Data("\r\n\r\n".utf8)
            guard let sepRange = buffer.range(of: separator) else {
                return nil // Wait for complete headers
            }
            let headerData = buffer[..<sepRange.lowerBound]
            let headerStr = String(decoding: headerData, as: UTF8.self)
            var contentLength: Int?
            for line in headerStr.components(separatedBy: "\r\n") {
                if line.lowercased().hasPrefix("content-length:") {
                    let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                    contentLength = Int(val)
                }
            }
            guard let length = contentLength, length >= 0 else {
                // Malformed header, drop up to separator
                buffer.removeSubrange(..<sepRange.upperBound)
                return nil
            }
            let bodyStart = sepRange.upperBound
            let totalNeeded = bodyStart + length
            guard buffer.count >= totalNeeded else {
                return nil // Wait for full body
            }
            let body = Data(buffer[bodyStart..<totalNeeded])
            buffer.removeSubrange(..<totalNeeded)
            return (body, true)
        }

        // Standard MCP stdio newline-delimited JSON.
        guard let newlineIdx = buffer.firstIndex(of: 0x0A) else {
            return nil
        }
        let lineData = Data(buffer[..<newlineIdx])
        buffer.removeSubrange(...newlineIdx)
        let trimmed = String(decoding: lineData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return extractNextMessage(from: &buffer)
        }
        return (Data(trimmed.utf8), false)
    }

    private func writeNDJSON(_ payload: Data, to output: FileHandle) {
        var out = payload
        out.append(0x0A)
        output.write(out)
    }

    private func writeContentLengthFramed(_ payload: Data, to output: FileHandle) {
        let header = "Content-Length: \(payload.count)\r\n\r\n"
        var out = Data(header.utf8)
        out.append(payload)
        output.write(out)
    }
}
