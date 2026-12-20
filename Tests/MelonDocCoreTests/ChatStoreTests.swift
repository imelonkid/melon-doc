import XCTest
@testable import MelonDocCore

final class ChatStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MelonDocChatStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSeedDefaultSessionsAndIdempotency() throws {
        let store = try ChatStore(workspaceRootURL: tempDir)
        XCTAssertTrue(try store.listSessions().isEmpty)

        let seeded = try store.createDefaultSessionsIfEmpty(sampleDocPaths: [
            "架构决策记录.md",
            "BDM 语法规范.md",
            "如何用AI十倍速学会任何技能.md"
        ])
        XCTAssertEqual(seeded.count, 3)
        XCTAssertEqual(seeded[0].mountedDocs, ["架构决策记录.md"])

        // Second call returns existing sessions without duplicating
        let again = try store.createDefaultSessionsIfEmpty(sampleDocPaths: ["other.md"])
        XCTAssertEqual(again.count, 3)
        XCTAssertEqual(again.map(\.id), seeded.map(\.id))
    }

    func testSaveLoadListOrderAndDeleteRoundTrip() throws {
        let store = try ChatStore(workspaceRootURL: tempDir)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = Date(timeIntervalSince1970: 1_700_000_500)

        let diffRef = ChatBlockDiffRef(
            relativePath: "架构决策记录.md",
            blockID: "decision#0",
            summary: "更新了 ADR-001 结论"
        )
        let msg = ChatMessage(
            role: .assistant,
            content: "已更新 `decision#0` 块，请审阅。",
            timestamp: t1,
            diffRefs: [diffRef]
        )
        let topic = ChatTopic(title: "ADR 整理", createdAt: t0, messages: [msg])

        let older = ChatSession(
            title: "旧会话",
            rolePrompt: "系统角色",
            mountedDocs: ["AGENTS.md"],
            messages: [ChatMessage(role: .user, content: "你好", timestamp: t0)],
            topics: [],
            createdAt: t0,
            updatedAt: t0
        )
        let newer = ChatSession(
            title: "新会话",
            rolePrompt: "架构助手",
            mountedDocs: ["架构决策记录.md"],
            messages: [msg],
            topics: [topic],
            createdAt: t0,
            updatedAt: t1
        )

        try store.saveSession(older)
        try store.saveSession(newer)

        // Sorted by updatedAt descending
        let listed = try store.listSessions()
        XCTAssertEqual(listed.map(\.id), [newer.id, older.id])

        // Full round-trip fidelity including diffRefs and topics
        let loaded = try store.loadSession(id: newer.id)
        XCTAssertEqual(loaded, newer)
        XCTAssertEqual(loaded?.messages.first?.diffRefs.first?.blockID, "decision#0")
        XCTAssertEqual(loaded?.topics.first?.title, "ADR 整理")

        // Delete
        try store.deleteSession(id: older.id)
        XCTAssertNil(try store.loadSession(id: older.id))
        XCTAssertEqual(try store.listSessions().map(\.id), [newer.id])
    }
}
