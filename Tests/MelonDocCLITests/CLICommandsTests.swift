import Foundation
import XCTest
import MelonDocCore
@testable import melon_doc

final class CLICommandsTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("melon-doc-cli-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let sampleDoc = """
        <meta>
        title: 架构决策记录
        status: active
        tags: architecture, bdm
        updated: 2026-04-19
        </>

        <summary>
        melon-doc 采用纯本地 Markdown + BDM 文件存储，并用 SQLite FTS5 做派生全文检索。
        </>

        <decision>
        结论: 使用 Swift 原生开发 macOS 客户端与 CLI
        理由: 零 Electron 内存开销，原生 FSEvents 与 SQLite3 支持
        </>

        ## 补充说明

        标准 Markdown 段落可以被解析为 markdown#0 块。
        """

        let notesDir = tempDir.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try sampleDoc.write(
            to: tempDir.appendingPathComponent("adr.md"),
            atomically: true,
            encoding: .utf8
        )
        try """
        <meta>
        title: 工作流笔记
        tags: workflow
        </>

        <discipline>
        所有写操作必须先写临时文件再原子重命名。
        </>
        """.write(
            to: notesDir.appendingPathComponent("workflow.md"),
            atomically: true,
            encoding: .utf8
        )
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testParserGlobalFlagsBeforeAndAfterSubcommand() throws {
        let inv1 = try CLIParser.parse(["--workspace", "/tmp/ws", "--json", "list", "--tag", "bdm"])
        XCTAssertEqual(inv1.workspacePath, "/tmp/ws")
        XCTAssertTrue(inv1.jsonOutput)
        XCTAssertEqual(inv1.command, .list(prefix: nil, tag: "bdm"))

        let inv2 = try CLIParser.parse(["list", "--prefix", "notes/", "--space=/tmp/ws2", "--json"])
        XCTAssertEqual(inv2.workspacePath, "/tmp/ws2")
        XCTAssertTrue(inv2.jsonOutput)
        XCTAssertEqual(inv2.command, .list(prefix: "notes/", tag: nil))
    }

    func testListCommandJSONAndFilters() throws {
        let res = CLIRunner.execute(arguments: ["list", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(res.exitCode, 0, res.stderr)

        let json = try JSONDecoder().decode(JSONValue.self, from: Data(res.stdout.utf8))
        let docs = try XCTUnwrap(json["documents"]?.arrayValue)
        XCTAssertEqual(docs.count, 2)
        XCTAssertEqual(docs[0]["path"]?.stringValue, "adr.md")
        XCTAssertEqual(docs[0]["blockCount"]?.intValue, 4)
        XCTAssertEqual(docs[0]["pendingDiffCount"]?.intValue, 0)

        let filtered = CLIRunner.execute(arguments: ["list", "--workspace", tempDir.path, "--tag", "workflow", "--json"])
        XCTAssertEqual(filtered.exitCode, 0)
        let filteredJSON = try JSONDecoder().decode(JSONValue.self, from: Data(filtered.stdout.utf8))
        XCTAssertEqual(filteredJSON["documents"]?.arrayValue?.count, 1)
        XCTAssertEqual(filteredJSON["documents"]?.arrayValue?.first?["path"]?.stringValue, "notes/workflow.md")
    }

    func testSearchCommand() throws {
        let res = CLIRunner.execute(arguments: ["search", "SQLite", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(res.exitCode, 0, res.stderr)

        let json = try JSONDecoder().decode(JSONValue.self, from: Data(res.stdout.utf8))
        let matches = try XCTUnwrap(json["matches"]?.arrayValue)
        XCTAssertFalse(matches.isEmpty)
        XCTAssertEqual(matches[0]["path"]?.stringValue, "adr.md")

        let tagFiltered = CLIRunner.execute(arguments: [
            "search", "原子重命名", "--tag", "discipline", "--workspace", tempDir.path, "--json"
        ])
        XCTAssertEqual(tagFiltered.exitCode, 0, tagFiltered.stderr)
        let tagJSON = try JSONDecoder().decode(JSONValue.self, from: Data(tagFiltered.stdout.utf8))
        XCTAssertEqual(tagJSON["matches"]?.arrayValue?.count, 1)
        XCTAssertEqual(tagJSON["matches"]?.arrayValue?.first?["blockId"]?.stringValue, "discipline#0")
    }

    func testReadBlocksUpdateAppendDeleteAndDiffFlow() throws {
        // 1. read-blocks
        let readRes = CLIRunner.execute(arguments: ["read-blocks", "adr.md", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(readRes.exitCode, 0, readRes.stderr)
        let readJSON = try JSONDecoder().decode(JSONValue.self, from: Data(readRes.stdout.utf8))
        let initialHash = try XCTUnwrap(readJSON["docHash"]?.stringValue)
        let blocks = try XCTUnwrap(readJSON["blocks"]?.arrayValue)
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks[2]["blockId"]?.stringValue, "decision#0")

        // 2. update-block via --stdin (leaves baseline intact!)
        let updateRes = CLIRunner.execute(
            arguments: [
                "update-block", "adr.md",
                "--block", "decision#0",
                "--stdin",
                "--expected-hash", initialHash,
                "--workspace", tempDir.path,
                "--json"
            ],
            stdinProvider: { "结论: 使用 Swift 原生开发 macOS 客户端、CLI 与 MCP Server" }
        )
        XCTAssertEqual(updateRes.exitCode, 0, updateRes.stderr)
        let updateJSON = try JSONDecoder().decode(JSONValue.self, from: Data(updateRes.stdout.utf8))
        let hashAfterUpdate = try XCTUnwrap(updateJSON["docHash"]?.stringValue)
        XCTAssertNotEqual(hashAfterUpdate, initialHash)

        // 3. Stale hash should fail with CONFLICT
        let conflictRes = CLIRunner.execute(arguments: [
            "update-block", "adr.md",
            "--block", "decision#0",
            "--content", "should fail",
            "--expected-hash", initialHash,
            "--workspace", tempDir.path,
            "--json"
        ])
        XCTAssertEqual(conflictRes.exitCode, 1)
        let conflictJSON = try JSONDecoder().decode(JSONValue.self, from: Data(conflictRes.stderr.utf8))
        XCTAssertEqual(conflictJSON["errorCode"]?.stringValue, "CONFLICT")

        // 4. append-block
        let appendRes = CLIRunner.execute(arguments: [
            "append-block", "adr.md",
            "--tag", "log",
            "--content", "2026-04-19: Agent 更新了决策块",
            "--workspace", tempDir.path,
            "--json"
        ])
        XCTAssertEqual(appendRes.exitCode, 0, appendRes.stderr)
        let appendJSON = try JSONDecoder().decode(JSONValue.self, from: Data(appendRes.stdout.utf8))
        XCTAssertEqual(appendJSON["block"]?["blockId"]?.stringValue, "log#0")

        // 5. delete-block
        let deleteRes = CLIRunner.execute(arguments: [
            "delete-block", "adr.md",
            "--block", "markdown#0",
            "--workspace", tempDir.path,
            "--json"
        ])
        XCTAssertEqual(deleteRes.exitCode, 0, deleteRes.stderr)
        let deleteJSON = try JSONDecoder().decode(JSONValue.self, from: Data(deleteRes.stdout.utf8))
        XCTAssertEqual(deleteJSON["deletedBlockId"]?.stringValue, "markdown#0")

        // 6. diff should report 3 pending block diffs (modified decision#0, added log#0, deleted markdown#0)
        let diffRes = CLIRunner.execute(arguments: ["diff", "adr.md", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(diffRes.exitCode, 0, diffRes.stderr)
        let diffJSON = try JSONDecoder().decode(JSONValue.self, from: Data(diffRes.stdout.utf8))
        XCTAssertEqual(diffJSON["pendingCount"]?.intValue, 3)

        let statuses = Dictionary(
            uniqueKeysWithValues: (diffJSON["entries"]?.arrayValue ?? []).compactMap { entry -> (String, String)? in
                guard let id = entry["blockId"]?.stringValue, let st = entry["status"]?.stringValue else { return nil }
                return (id, st)
            }
        )
        XCTAssertEqual(statuses["decision#0"], "modified")
        XCTAssertEqual(statuses["log#0"], "added")
        XCTAssertEqual(statuses["markdown#0"], "deleted")

        // 7. list should reflect pendingDiffCount == 3 for adr.md
        let listRes = CLIRunner.execute(arguments: ["list", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(listRes.exitCode, 0)
        let listJSON = try JSONDecoder().decode(JSONValue.self, from: Data(listRes.stdout.utf8))
        let adrItem = listJSON["documents"]?.arrayValue?.first { $0["path"]?.stringValue == "adr.md" }
        XCTAssertEqual(adrItem?["pendingDiffCount"]?.intValue, 3)
    }

    func testPathTraversalRejected() throws {
        let res = CLIRunner.execute(arguments: ["read-blocks", "../etc/passwd", "--workspace", tempDir.path, "--json"])
        XCTAssertEqual(res.exitCode, 1)
        let errJSON = try JSONDecoder().decode(JSONValue.self, from: Data(res.stderr.utf8))
        XCTAssertEqual(errJSON["errorCode"]?.stringValue, "INVALID_PATH")
    }
}
