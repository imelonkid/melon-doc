import XCTest
@testable import MelonDocCore

final class BDMv2Tests: XCTestCase {
    func testV2HeaderOnlyParsingAndLosslessRoundTrip() {
        let source = """
        @meta
        title: BDM v2.0 完整测试
        status: active
        owner: core
        tags: bdm-v2, parser
        updated: 2026-04-20

        @hero
        eyebrow: BDM V2.0
        title: 如何用
        accent: AI
        title_after: 10 倍速学会任何技能
        subtitle: 零闭标签、直写正文。
        pills: 本地优先, 三层解耦

        @columns 2
        --- dropcap
        第一段正文直接书写，无需任何前缀。

        第二段包含中文冒号：也应完整保留在正文中。
        --- SECTION 01 | 导师难题
        media: assets/bloom-two-sigma.png
        caption: 示意图说明
        1984 年，布鲁姆发表了重要研究：**两个标准差**。

        @rule 法则 · RULE
        别把 AI 当搜索框用。

        @decision ADR-001 本地纯文本目录作为唯一事实源
        结论: 所有文档以 UTF-8 .md 存放。
        理由: 兼容 Git 与任意编辑器。

        @media assets/bdm-pipeline.png
        caption: 架构流水线图
        ratio: 16:9
        width: full

        @gallery 2
        assets/arch-overview.png | 架构总览
        assets/theme-preview.png | 主题对比

        @md
        ## 自由 Markdown

        回到标准 Markdown 书写，里面的代码块不应被切分：

        ```markdown
        @meta
        title: 代码块内的 @meta 不应触发分块
        ```
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "v2.md")
        XCTAssertEqual(doc.blocks.count, 8)
        XCTAssertEqual(doc.blocks.map(\.id), [
            "meta#0",
            "hero#0",
            "columns#0",
            "rule#0",
            "decision#0",
            "media#0",
            "gallery#0",
            "markdown#0"
        ])
        XCTAssertTrue(doc.blocks.allSatisfy { $0.syntaxVersion == .v2 })

        // @hero
        let hero = doc.block(withID: "hero#0")?.layout
        XCTAssertEqual(hero?.type, .hero)
        XCTAssertEqual(hero?.title, "如何用")
        XCTAssertEqual(hero?.accent, "AI")
        XCTAssertEqual(hero?.titleAfter, "10 倍速学会任何技能")
        XCTAssertEqual(hero?.pills, ["本地优先", "三层解耦"])

        // @columns 2
        let cols = doc.block(withID: "columns#0")?.layout
        XCTAssertEqual(cols?.type, .columns)
        XCTAssertEqual(cols?.columns, 2)
        XCTAssertEqual(cols?.sections.count, 2)
        XCTAssertEqual(cols?.sections[0].dropcap, true)
        XCTAssertTrue(cols?.sections[0].body.contains("第二段包含中文冒号：也应完整保留在正文中。") ?? false)
        XCTAssertEqual(cols?.sections[1].badge, "SECTION 01")
        XCTAssertEqual(cols?.sections[1].title, "导师难题")
        XCTAssertEqual(cols?.sections[1].mediaSrc, "assets/bloom-two-sigma.png")
        XCTAssertEqual(cols?.sections[1].mediaCaption, "示意图说明")
        XCTAssertTrue(cols?.sections[1].body.contains("**两个标准差**") ?? false)

        // @rule
        let rule = doc.block(withID: "rule#0")
        XCTAssertEqual(rule?.kind, .discipline)
        XCTAssertEqual(rule?.disciplineLabel, "法则 · RULE")
        XCTAssertEqual(rule?.disciplineBody, "别把 AI 当搜索框用。")

        // @decision
        let decision = doc.block(withID: "decision#0")
        XCTAssertEqual(decision?.kind, .decision)
        XCTAssertEqual(decision?.decisionHeader, "ADR-001 本地纯文本目录作为唯一事实源")
        XCTAssertEqual(decision?.decisionCodeAndTitle?.code, "ADR-001")
        XCTAssertEqual(decision?.decisionCodeAndTitle?.title, "本地纯文本目录作为唯一事实源")
        XCTAssertEqual(decision?.keyValues.count, 2)

        // @media
        let media = doc.block(withID: "media#0")?.media
        XCTAssertEqual(media?.src, "assets/bdm-pipeline.png")
        XCTAssertEqual(media?.kind, .image)
        XCTAssertEqual(media?.ratio, "16:9")

        // @gallery
        let gallery = doc.block(withID: "gallery#0")?.gallery
        XCTAssertEqual(gallery?.columns, 2)
        XCTAssertEqual(gallery?.items.count, 2)
        XCTAssertEqual(gallery?.items[0].src, "assets/arch-overview.png")
        XCTAssertEqual(gallery?.items[0].caption, "架构总览")

        // @md with fenced code block containing @meta
        let md = doc.block(withID: "markdown#0")
        XCTAssertEqual(md?.kind, .markdown)
        XCTAssertEqual(md?.tag, "md")
        XCTAssertTrue(md?.content.contains("@meta") ?? false)

        // Lossless round-trip (zero `</>`)
        let serialized = BDMSerializer.serialize(doc)
        XCTAssertFalse(serialized.contains("</>"))
        XCTAssertEqual(serialized, source)
        XCTAssertEqual(BDMParser.parse(serialized, relativePath: "v2.md"), doc)
    }

    func testAllMigratedSampleSpaceFilesParseAndRoundTripInV2() throws {
        let sampleRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("examples/sample-space", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sampleRoot.path) else {
            return
        }

        guard let enumerator = FileManager.default.enumerator(
            at: sampleRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return XCTFail("Failed to enumerate examples/sample-space")
        }

        var checkedCount = 0
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension.lowercased() == "md" else { continue }
            let relPath = String(fileURL.path.dropFirst(sampleRoot.path.count + 1))
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            let doc = BDMParser.parse(text, relativePath: relPath)
            XCTAssertFalse(doc.blocks.isEmpty, "Expected blocks in \(relPath)")
            XCTAssertTrue(
                doc.blocks.allSatisfy { $0.syntaxVersion == .v2 },
                "Expected all v2 blocks in \(relPath)"
            )
            let serialized = BDMSerializer.serialize(doc)
            let reparsed = BDMParser.parse(serialized, relativePath: relPath)
            XCTAssertEqual(reparsed.blocks.count, doc.blocks.count, "Block count mismatch on \(relPath)")
            XCTAssertEqual(reparsed.blocks.map(\.id), doc.blocks.map(\.id))
            checkedCount += 1
        }
        XCTAssertGreaterThanOrEqual(checkedCount, 9)
    }

    func testV2AppendDiffRevertAndSearch() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MelonDocV2Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try WorkspaceStore(rootURL: tempDir)
        let initial = """
        @meta
        title: V2 协同测试
        tags: v2, diff

        @summary
        初始摘要内容。
        """ + "\n"

        try store.createDocument(relativePath: "collab.md", content: initial)

        // Append a new v2 block
        let (doc1, appended) = try store.appendBlock(
            relativePath: "collab.md",
            tag: "rule",
            content: "新追加的规则正文。"
        )
        XCTAssertEqual(appended.syntaxVersion, .v2)
        XCTAssertFalse(doc1.rawText.contains("</>"))
        XCTAssertTrue(doc1.rawText.contains("@rule\n新追加的规则正文。"))

        // Diff detects added rule#0
        let review = try store.reviewState(for: "collab.md")
        XCTAssertEqual(review.pendingCount, 1)
        XCTAssertEqual(review.entry(for: "rule#0")?.status, .added)

        // FTS5 search finds text in appended @rule block
        let hits = try store.search(query: "规则正文", tag: "rule")
        XCTAssertEqual(hits.count, 1)

        // Revert removes added block
        let reverted = try store.revertBlock(relativePath: "collab.md", blockID: "rule#0")
        XCTAssertEqual(reverted.pendingCount, 0)
        XCTAssertNil(try store.readDocument(relativePath: "collab.md").block(withID: "rule#0"))
    }
}
