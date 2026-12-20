import XCTest
@testable import MelonDocCore

final class WorkspaceStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MelonDocCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testScanTreeIgnoresHiddenAndInternalDirectories() throws {
        // Create hidden & ignored folders
        try FileManager.default.createDirectory(at: tempDir.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "ignored".write(to: tempDir.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        try "secret".write(to: tempDir.appendingPathComponent(".hidden.md"), atomically: true, encoding: .utf8)

        let store = try WorkspaceStore(rootURL: tempDir)
        try store.createDocument(relativePath: "AGENTS.md", content: "<meta>\ntitle: Agents\n</>\n")
        try store.createDocument(relativePath: "guides/BDM.md", content: "<meta>\ntitle: BDM\n</>\n")

        let tree = try store.scanTree()
        XCTAssertEqual(tree.count, 2)
        // Folders first, then files
        XCTAssertEqual(tree[0].name, "guides")
        XCTAssertTrue(tree[0].isDirectory)
        XCTAssertEqual(tree[0].children?.map(\.relativePath), ["guides/BDM.md"])
        XCTAssertEqual(tree[1].name, "AGENTS.md")
        XCTAssertFalse(tree[1].isDirectory)
    }

    func testPathSandboxRejectsTraversal() throws {
        let store = try WorkspaceStore(rootURL: tempDir)
        XCTAssertThrowsError(try store.resolveSafeURL(relativePath: "../escape.md")) { error in
            XCTAssertEqual(error as? WorkspaceError, .invalidPath("../escape.md"))
        }
        XCTAssertThrowsError(try store.resolveSafeURL(relativePath: "/etc/passwd")) { error in
            XCTAssertEqual(error as? WorkspaceError, .invalidPath("/etc/passwd"))
        }
        XCTAssertThrowsError(try store.resolveSafeURL(relativePath: ".melon-doc/index.sqlite")) { error in
            XCTAssertEqual(error as? WorkspaceError, .invalidPath(".melon-doc/index.sqlite"))
        }
    }

    func testSnapshotDiffAcceptAndRevertOnDisk() throws {
        let store = try WorkspaceStore(rootURL: tempDir)
        let initial = """
        <meta>
        title: 架构决策记录
        tags: architecture, swift
        </>

        <decision>
        结论: 原生 macOS 客户端
        </>
        """ + "\n"

        let created = try store.createDocument(relativePath: "ADR.md", content: initial)
        XCTAssertEqual(try store.reviewState(for: "ADR.md").pendingCount, 0)

        // Simulate external CLI/MCP agent editing decision#0 (updateBaseline defaults to false)
        let (updatedDoc, _) = try store.updateBlock(
            relativePath: "ADR.md",
            blockID: "decision#0",
            content: "结论: 原生 SwiftUI + AppKit 客户端\n理由: 更低内存占用",
            expectedDocHash: created.docHash
        )
        XCTAssertNotEqual(updatedDoc.docHash, created.docHash)

        // Optimistic concurrency conflict check with stale hash
        XCTAssertThrowsError(try store.updateBlock(
            relativePath: "ADR.md",
            blockID: "decision#0",
            content: "stale edit",
            expectedDocHash: created.docHash
        )) { error in
            guard case WorkspaceError.conflict = error else {
                return XCTFail("Expected conflict error, got \(error)")
            }
        }

        // Pending diff should surface automatically
        let review = try store.reviewState(for: "ADR.md")
        XCTAssertEqual(review.pendingCount, 1)
        XCTAssertEqual(review.entry(for: "decision#0")?.status, .modified)

        // Revert block -> disk file should revert back to initial decision
        let afterRevert = try store.revertBlock(relativePath: "ADR.md", blockID: "decision#0")
        XCTAssertEqual(afterRevert.pendingCount, 0)
        let diskDoc = try store.readDocument(relativePath: "ADR.md")
        XCTAssertEqual(diskDoc.block(withID: "decision#0")?.content, "结论: 原生 macOS 客户端")

        // Edit again and accept -> baseline updates, disk keeps new content
        try store.updateBlock(
            relativePath: "ADR.md",
            blockID: "decision#0",
            content: "结论: 已确认的最终方案"
        )
        XCTAssertEqual(try store.allPendingReviews().count, 1)

        let afterAccept = try store.acceptBlock(relativePath: "ADR.md", blockID: "decision#0")
        XCTAssertEqual(afterAccept.pendingCount, 0)
        XCTAssertEqual(try store.readDocument(relativePath: "ADR.md").block(withID: "decision#0")?.content, "结论: 已确认的最终方案")
    }

    func testSQLiteFTS5IndexingAndSearch() throws {
        let store = try WorkspaceStore(rootURL: tempDir)

        try store.createDocument(relativePath: "bdm.md", content: """
        <meta>
        title: BDM 语法规范
        tags: bdm, spec
        </>

        <summary>
        Banana Document Markup 是一种面向本地 AI 知识库的零缩进语义标记语言。
        </>

        <discipline>
        严禁在代码块外部破坏原子块边界。
        </>
        """ + "\n")

        try store.createDocument(relativePath: "ops.md", content: """
        <meta>
        title: 运维手册
        tags: ops
        </>

        <decision>
        结论: 所有索引文件均可从磁盘重建。
        </>
        """ + "\n")

        // English FTS5 trigram search
        let enMatches = try store.search(query: "Banana")
        XCTAssertEqual(enMatches.count, 1)
        XCTAssertEqual(enMatches[0].relativePath, "bdm.md")
        XCTAssertEqual(enMatches[0].blockID, "summary#0")

        // Chinese 3+ char FTS5 trigram search
        let zhMatches = try store.search(query: "知识库")
        XCTAssertEqual(zhMatches.count, 1)
        XCTAssertEqual(zhMatches[0].relativePath, "bdm.md")
        XCTAssertEqual(zhMatches[0].tag, "summary")

        // Short 2-char CJK query (LIKE fallback)
        let shortMatches = try store.search(query: "索引")
        XCTAssertEqual(shortMatches.count, 1)
        XCTAssertEqual(shortMatches[0].relativePath, "ops.md")
        XCTAssertEqual(shortMatches[0].blockID, "decision#0")

        // Tag-filtered search
        let taggedNone = try store.search(query: "知识库", tag: "discipline")
        XCTAssertTrue(taggedNone.isEmpty)

        let taggedHit = try store.search(query: "原子块", tag: "discipline")
        XCTAssertEqual(taggedHit.count, 1)
        XCTAssertEqual(taggedHit[0].tag, "discipline")

        // Rebuild index from disk and verify search still works
        try store.rebuildSearchIndex()
        let afterRebuild = try store.search(query: "Banana")
        XCTAssertEqual(afterRebuild.count, 1)
    }

    func testDirectoryWatcherEmitsFileChange() throws {
        final class FulfillOnce: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            private let exp: XCTestExpectation
            init(_ exp: XCTestExpectation) { self.exp = exp }
            func trigger() {
                lock.lock()
                defer { lock.unlock() }
                if !done {
                    done = true
                    exp.fulfill()
                }
            }
        }

        let store = try WorkspaceStore(rootURL: tempDir)
        let watcher = store.makeWatcher(latency: 0.1)
        let exp = expectation(description: "Receives file change event")
        let gate = FulfillOnce(exp)

        watcher.start { event in
            if event.relativePaths.contains("watched.md") {
                gate.trigger()
            }
        }
        defer { watcher.stop() }

        let targetURL = tempDir.appendingPathComponent("watched.md")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) {
            try? "# Hello Watcher\n".write(to: targetURL, atomically: true, encoding: .utf8)
        }

        wait(for: [exp], timeout: 5.0)
    }

    func testDirectoryWatcherIgnoresInternalAndTempFilesAndStopsCleanly() throws {
        let store = try WorkspaceStore(rootURL: tempDir)
        let watcher = store.makeWatcher(latency: 0.05)

        let root = store.rootURL.path
        XCTAssertNil(watcher.filterRelativePath("\(root)/.melon-doc/index.sqlite"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/.melon-doc/index.sqlite-wal"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/.melon-doc/index.sqlite-shm"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/.melon-doc/snapshots/AGENTS.md"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/.git/index"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/.AGENTS.md.tmp.1234"))
        XCTAssertNil(watcher.filterRelativePath("\(root)/notes/foo.sqlite-wal"))
        XCTAssertEqual(watcher.filterRelativePath("\(root)/AGENTS.md"), "AGENTS.md")
        XCTAssertEqual(watcher.filterRelativePath("\(root)/sub/guide.md"), "sub/guide.md")

        // Stress rapid start/stop while files are being written (regression test for AB-BA deadlock)
        for i in 0..<5 {
            watcher.start { _ in }
            let url = tempDir.appendingPathComponent("burst-\(i).md")
            try "# Burst \(i)\n".write(to: url, atomically: true, encoding: .utf8)
            watcher.stop()
        }
    }

    func testScanTreeHandlesSymlinkLoopWithoutHanging() throws {
        let subDir = tempDir.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let loopLink = subDir.appendingPathComponent("loop")
        try FileManager.default.createSymbolicLink(at: loopLink, withDestinationURL: tempDir)

        let store = try WorkspaceStore(rootURL: tempDir)
        try store.createDocument(relativePath: "sub/doc.md", content: "<meta>\ntitle: Safe\n</>\n")

        let tree = try store.scanTree()
        XCTAssertEqual(tree.count, 1)
        XCTAssertEqual(tree[0].name, "sub")
        XCTAssertEqual(tree[0].children?.map(\.relativePath), ["sub/doc.md"])

        let docs = try store.listDocuments()
        XCTAssertEqual(docs.map(\.relativePath), ["sub/doc.md"])
    }

    func testScanTreeAndListDocumentsCapAtThreeDirectoryLevels() throws {
        let store = try WorkspaceStore(rootURL: tempDir)
        try store.createDocument(relativePath: "root.md", content: "<meta>\ntitle: Root\n</>\n")
        try store.createDocument(relativePath: "l1/d1.md", content: "<meta>\ntitle: D1\n</>\n")
        try store.createDocument(relativePath: "l1/l2/d2.md", content: "<meta>\ntitle: D2\n</>\n")
        try store.createDocument(relativePath: "l1/l2/l3/d3.md", content: "<meta>\ntitle: D3\n</>\n")
        try store.createDocument(relativePath: "l1/l2/l3/l4/d4.md", content: "<meta>\ntitle: D4\n</>\n")

        // Default maxDepth = 3: includes l1, l2, l3 folders and d3.md, but omits l4 folder and d4.md
        let tree = try store.scanTree()
        XCTAssertEqual(tree.map(\.name), ["l1", "root.md"])
        let l1 = tree[0]
        XCTAssertEqual(l1.children?.map(\.name), ["l2", "d1.md"])
        let l2 = l1.children![0]
        XCTAssertEqual(l2.children?.map(\.name), ["l3", "d2.md"])
        let l3 = l2.children![0]
        XCTAssertEqual(l3.children?.map(\.name), ["d3.md"]) // l4 subfolder is capped!

        let docs = try store.listDocuments()
        XCTAssertEqual(
            docs.map(\.relativePath),
            ["l1/d1.md", "l1/l2/d2.md", "l1/l2/l3/d3.md", "root.md"]
        )

        // Custom maxDepth = 4 includes d4.md when explicitly requested
        let docsDepth4 = try store.listDocuments(maxDepth: 4)
        XCTAssertTrue(docsDepth4.map(\.relativePath).contains("l1/l2/l3/l4/d4.md"))
    }
}
