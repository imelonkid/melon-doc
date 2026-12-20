import Foundation
import XCTest
import MelonDocCore
@testable import melon_doc

final class MCPServerTests: XCTestCase {
    private var tempDir: URL!
    private var store: WorkspaceStore!
    private var server: MCPServer!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("melon-doc-mcp-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let doc = """
        @meta
        title: MCP 集成测试文档
        status: active
        tags: mcp, bdm

        @summary
        验证 BDM v2.0 与 MCP JSON-RPC 2.0 协议的块级读写。

        @specs
        transport: stdio
        protocol: JSON-RPC 2.0
        """
        try doc.write(
            to: tempDir.appendingPathComponent("spec.md"),
            atomically: true,
            encoding: .utf8
        )

        store = try WorkspaceStore(rootURL: tempDir)
        try store.rebuildSearchIndex()
        server = MCPServer(store: store)
    }

    override func tearDownWithError() throws {
        server = nil
        store = nil
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func send(_ request: JSONValue) throws -> JSONValue? {
        let data = try request.toCompactJSONData()
        guard let responseData = server.handleMessage(data) else {
            return nil
        }
        return try JSONDecoder().decode(JSONValue.self, from: responseData)
    }

    func testInitializeNotificationAndPing() throws {
        let initResp = try XCTUnwrap(send(.object([
            "jsonrpc": .string("2.0"),
            "id": .int(1),
            "method": .string("initialize"),
            "params": .object([
                "protocolVersion": .string("2024-11-05"),
                "capabilities": .object([:]),
                "clientInfo": .object(["name": .string("test-client"), "version": .string("1.0")])
            ])
        ])))

        XCTAssertEqual(initResp["jsonrpc"]?.stringValue, "2.0")
        XCTAssertEqual(initResp["id"]?.intValue, 1)
        XCTAssertEqual(initResp["result"]?["protocolVersion"]?.stringValue, "2024-11-05")
        XCTAssertEqual(initResp["result"]?["serverInfo"]?["name"]?.stringValue, "melon-doc")

        // Notification has no `id` -> must return nil
        let notifResp = try send(.object([
            "jsonrpc": .string("2.0"),
            "method": .string("notifications/initialized")
        ]))
        XCTAssertNil(notifResp)

        let pingResp = try XCTUnwrap(send(.object([
            "jsonrpc": .string("2.0"),
            "id": .string("ping-1"),
            "method": .string("ping")
        ])))
        XCTAssertEqual(pingResp["id"]?.stringValue, "ping-1")
        XCTAssertNotNil(pingResp["result"]?.objectValue)
    }

    func testToolsListExposesAllSixToolsWithBDMv2Descriptions() throws {
        let resp = try XCTUnwrap(send(.object([
            "jsonrpc": .string("2.0"),
            "id": .int(2),
            "method": .string("tools/list")
        ])))

        let tools = try XCTUnwrap(resp["result"]?["tools"]?.arrayValue)
        let names = Set(tools.compactMap { $0["name"]?.stringValue })
        XCTAssertEqual(names, [
            "list_documents",
            "search_documents",
            "read_blocks",
            "update_block",
            "append_block",
            "delete_block"
        ])

        let appendTool = try XCTUnwrap(tools.first { $0["name"]?.stringValue == "append_block" })
        let desc = try XCTUnwrap(appendTool["description"]?.stringValue)
        XCTAssertTrue(desc.contains("BDM v2.0"))
        XCTAssertTrue(desc.contains("@block"))
    }

    func testToolsCallFullRoundTrip() throws {
        // 1. list_documents
        let listPayload = try callTool("list_documents", arguments: [:])
        XCTAssertEqual(listPayload["documents"]?.arrayValue?.count, 1)
        XCTAssertEqual(listPayload["documents"]?.arrayValue?.first?["path"]?.stringValue, "spec.md")

        // 2. search_documents
        let searchPayload = try callTool("search_documents", arguments: [
            "query": .string("JSON-RPC"),
            "tag": .string("specs")
        ])
        XCTAssertEqual(searchPayload["matches"]?.arrayValue?.count, 1)
        XCTAssertEqual(searchPayload["matches"]?.arrayValue?.first?["blockId"]?.stringValue, "specs#0")

        // 3. read_blocks
        let readPayload = try callTool("read_blocks", arguments: [
            "path": .string("spec.md")
        ])
        let initialHash = try XCTUnwrap(readPayload["docHash"]?.stringValue)
        XCTAssertEqual(readPayload["blocks"]?.arrayValue?.count, 3)
        XCTAssertEqual(readPayload["blocks"]?.arrayValue?.first?["syntaxVersion"]?.stringValue, "v2")

        // 4. update_block
        let updatePayload = try callTool("update_block", arguments: [
            "path": .string("spec.md"),
            "blockId": .string("specs#0"),
            "content": .string("transport: stdio\nprotocol: JSON-RPC 2.0\nframing: NDJSON"),
            "expectedDocHash": .string(initialHash)
        ])
        let updatedHash = try XCTUnwrap(updatePayload["docHash"]?.stringValue)
        XCTAssertNotEqual(updatedHash, initialHash)
        XCTAssertTrue(updatePayload["block"]?["content"]?.stringValue?.contains("NDJSON") == true)

        // Verify baseline snapshot preserved for macOS UI pending diff review
        let review = try store.reviewState(for: "spec.md")
        XCTAssertEqual(review.pendingCount, 1)
        XCTAssertEqual(review.pendingEntries.first?.status, .modified)

        // 5. append_block (BDM v2.0 @decision with zero </>)
        let appendPayload = try callTool("append_block", arguments: [
            "path": .string("spec.md"),
            "tag": .string("decision"),
            "content": .string("结论: MCP 工具调用后自动刷新 FTS5 索引")
        ])
        XCTAssertEqual(appendPayload["block"]?["blockId"]?.stringValue, "decision#0")
        XCTAssertEqual(appendPayload["block"]?["syntaxVersion"]?.stringValue, "v2")

        let diskText = try String(contentsOf: tempDir.appendingPathComponent("spec.md"), encoding: .utf8)
        XCTAssertTrue(diskText.contains("@decision\n"))
        XCTAssertFalse(diskText.contains("</>"))

        // Search should immediately find the newly appended block
        let searchNew = try callTool("search_documents", arguments: [
            "query": .string("自动刷新")
        ])
        XCTAssertEqual(searchNew["matches"]?.arrayValue?.count, 1)

        // 6. delete_block by index (index 1 = summary#0)
        let deletePayload = try callTool("delete_block", arguments: [
            "path": .string("spec.md"),
            "index": .int(1)
        ])
        XCTAssertEqual(deletePayload["deletedBlockId"]?.stringValue, "summary#0")

        // 7. Error case: conflict returns isError = true
        let errResp = try XCTUnwrap(send(.object([
            "jsonrpc": .string("2.0"),
            "id": .int(99),
            "method": .string("tools/call"),
            "params": .object([
                "name": .string("update_block"),
                "arguments": .object([
                    "path": .string("spec.md"),
                    "blockId": .string("specs#0"),
                    "content": .string("stale"),
                    "expectedDocHash": .string(initialHash)
                ])
            ])
        ])))
        XCTAssertEqual(errResp["result"]?["isError"]?.boolValue, true)
        let errText = try XCTUnwrap(errResp["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue)
        let errJSON = try JSONDecoder().decode(JSONValue.self, from: Data(errText.utf8))
        XCTAssertEqual(errJSON["errorCode"]?.stringValue, "CONFLICT")
    }

    func testStdioPipeRoundTripNDJSON() throws {
        let inPipe = Pipe()
        let outPipe = Pipe()

        let req1 = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#
        let notif = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
        let req2 = #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#
        let payload = "\(req1)\n\(notif)\n\(req2)\n"

        inPipe.fileHandleForWriting.write(Data(payload.utf8))
        try inPipe.fileHandleForWriting.close()

        server.runLoop(input: inPipe.fileHandleForReading, output: outPipe.fileHandleForWriting)
        try outPipe.fileHandleForWriting.close()

        let outputData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let outputStr = String(decoding: outputData, as: UTF8.self)
        let lines = outputStr
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        // Only 2 responses (initialize + tools/list; notification emits nothing)
        XCTAssertEqual(lines.count, 2)
        let resp1 = try JSONDecoder().decode(JSONValue.self, from: Data(lines[0].utf8))
        let resp2 = try JSONDecoder().decode(JSONValue.self, from: Data(lines[1].utf8))
        XCTAssertEqual(resp1["id"]?.intValue, 1)
        XCTAssertEqual(resp2["id"]?.intValue, 2)
        XCTAssertEqual(resp2["result"]?["tools"]?.arrayValue?.count, 6)
    }

    private func callTool(_ name: String, arguments: [String: JSONValue]) throws -> JSONValue {
        let resp = try XCTUnwrap(send(.object([
            "jsonrpc": .string("2.0"),
            "id": .int(10),
            "method": .string("tools/call"),
            "params": .object([
                "name": .string(name),
                "arguments": .object(arguments)
            ])
        ])))
        XCTAssertEqual(resp["result"]?["isError"]?.boolValue, false, "Unexpected tool error: \(resp)")
        let text = try XCTUnwrap(resp["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue)
        return try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
}
