import XCTest
@testable import MelonDocCore

final class BDMMultimediaLayoutTests: XCTestCase {
    func testMediaParsingInferenceAndRoundTrip() {
        let source = """
        <media>
        src: assets/bdm-pipeline.png
        kind: image
        caption: 图 1：本地文件经 Parser 生成语义 AST
        alt: BDM Pipeline Diagram
        ratio: 16:9
        width: full
        </>

        <media>
        src: assets/demo.mp4
        caption: 演示视频
        </>

        <media>
        src: assets/podcast.m4a
        </>

        <media>
        src: assets/spec.pdf
        </>

        <media>
        src: assets/archive.zip
        </>
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "media.md")
        XCTAssertEqual(doc.blocks.count, 5)

        let m0 = doc.blocks[0]
        XCTAssertEqual(m0.id, "media#0")
        XCTAssertEqual(m0.kind, .media)
        XCTAssertEqual(m0.media?.src, "assets/bdm-pipeline.png")
        XCTAssertEqual(m0.media?.kind, .image)
        XCTAssertEqual(m0.media?.caption, "图 1：本地文件经 Parser 生成语义 AST")
        XCTAssertEqual(m0.media?.alt, "BDM Pipeline Diagram")
        XCTAssertEqual(m0.media?.ratio, "16:9")
        XCTAssertEqual(m0.media?.width, "full")

        XCTAssertEqual(doc.blocks[1].media?.kind, .video)
        XCTAssertEqual(doc.blocks[2].media?.kind, .audio)
        XCTAssertEqual(doc.blocks[3].media?.kind, .pdf)
        XCTAssertEqual(doc.blocks[4].media?.kind, .file)

        // Lossless round-trip
        let serialized = BDMSerializer.serialize(doc)
        XCTAssertEqual(serialized, source)
        XCTAssertEqual(BDMParser.parse(serialized, relativePath: "media.md"), doc)
    }

    func testGalleryParsingAndRoundTrip() {
        let source = """
        <gallery>
        columns: 3
        item: assets/arch-overview.png | 三层解耦架构总览
        item: assets/theme-preview.png ｜ 多主题色板对比
        item: assets/bdm-pipeline.png
        </>
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "gallery.md")
        XCTAssertEqual(doc.blocks.count, 1)
        let block = doc.blocks[0]
        XCTAssertEqual(block.kind, .gallery)
        XCTAssertEqual(block.gallery?.columns, 3)
        XCTAssertEqual(block.gallery?.items.count, 3)
        XCTAssertEqual(block.gallery?.items[0].src, "assets/arch-overview.png")
        XCTAssertEqual(block.gallery?.items[0].caption, "三层解耦架构总览")
        XCTAssertEqual(block.gallery?.items[0].kind, .image)
        XCTAssertEqual(block.gallery?.items[1].caption, "多主题色板对比")
        XCTAssertNil(block.gallery?.items[2].caption)

        let serialized = BDMSerializer.serialize(doc)
        XCTAssertEqual(serialized, source)
        XCTAssertEqual(BDMParser.parse(serialized, relativePath: "gallery.md"), doc)
    }

    func testAllLayoutTypesAndRoundTrip() {
        let source = """
        <layout>
        type: hero
        eyebrow: BDM V1.1 · THREE-LAYER
        title: 语义与视觉彻底解耦
        subtitle: 纯文本驱动多主题渲染
        pills: 零样式规范, 强类型 AST, 多主题渲染器
        </>

        <layout>
        type: split
        ratio: 2:1
        ---
        badge: CORE
        title: 架构边界
        body: Parser 零 UI 依赖。
        补充说明行。
        ---
        media: assets/arch-overview.png
        caption: 架构总览图
        </>

        <layout>
        type: cards
        columns: 3
        title: 核心能力
        ---
        badge: MEDIA
        title: 多媒体
        body: 支持图片与 PDF。
        ---
        badge: LAYOUT
        title: 布局
        body: 支持五种声明式布局。
        </>

        <layout>
        type: columns
        columns: 2
        ---
        title: 左栏
        metric: 100% 本地
        ---
        title: 右栏
        body: 零外部依赖
        </>

        <layout>
        type: timeline
        title: 演进路线
        ---
        badge: v1.0
        title: 扁平语义块
        body: 确立基础语法与 MCP。
        ---
        badge: v1.1
        title: 多媒体与多主题
        body: 引入 media、gallery、layout。
        </>

        <layout>
        type: bento
        title: 自定义布局回退
        </>
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "layouts.md")
        XCTAssertEqual(doc.blocks.count, 6)

        // hero
        let hero = doc.blocks[0].layout
        XCTAssertEqual(hero?.type, .hero)
        XCTAssertEqual(hero?.eyebrow, "BDM V1.1 · THREE-LAYER")
        XCTAssertEqual(hero?.title, "语义与视觉彻底解耦")
        XCTAssertEqual(hero?.subtitle, "纯文本驱动多主题渲染")
        XCTAssertEqual(hero?.pills, ["零样式规范", "强类型 AST", "多主题渲染器"])
        XCTAssertTrue(hero?.sections.isEmpty ?? false)

        // split
        let split = doc.blocks[1].layout
        XCTAssertEqual(split?.type, .split)
        XCTAssertEqual(split?.ratio, "2:1")
        XCTAssertEqual(split?.sections.count, 2)
        XCTAssertEqual(split?.sections[0].badge, "CORE")
        XCTAssertEqual(split?.sections[0].title, "架构边界")
        XCTAssertEqual(split?.sections[0].body, "Parser 零 UI 依赖。\n补充说明行。")
        XCTAssertEqual(split?.sections[1].mediaSrc, "assets/arch-overview.png")
        XCTAssertEqual(split?.sections[1].mediaCaption, "架构总览图")
        XCTAssertEqual(split?.sections[1].mediaKind, .image)

        // cards
        let cards = doc.blocks[2].layout
        XCTAssertEqual(cards?.type, .cards)
        XCTAssertEqual(cards?.columns, 3)
        XCTAssertEqual(cards?.title, "核心能力")
        XCTAssertEqual(cards?.sections.count, 2)

        // columns with extra keyValues
        let cols = doc.blocks[3].layout
        XCTAssertEqual(cols?.type, .columns)
        XCTAssertEqual(cols?.columns, 2)
        XCTAssertEqual(cols?.sections[0].keyValues.first?.key, "metric")
        XCTAssertEqual(cols?.sections[0].keyValues.first?.value, "100% 本地")

        // timeline
        let timeline = doc.blocks[4].layout
        XCTAssertEqual(timeline?.type, .timeline)
        XCTAssertEqual(timeline?.sections.count, 2)
        XCTAssertEqual(timeline?.sections[1].badge, "v1.1")

        // custom fallback
        let custom = doc.blocks[5].layout
        XCTAssertEqual(custom?.type, .custom("bento"))

        // Lossless round-trip
        let serialized = BDMSerializer.serialize(doc)
        XCTAssertEqual(serialized, source)
        XCTAssertEqual(BDMParser.parse(serialized, relativePath: "layouts.md"), doc)
    }

    func testMultimediaLayoutDiffAndSearchIndex() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MelonDocMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try WorkspaceStore(rootURL: tempDir)
        let initial = """
        <meta>
        title: 多媒体演示
        </>

        <layout>
        type: hero
        title: 旧标题
        pills: 本地优先
        </>

        <media>
        src: assets/arch-overview.png
        caption: 初始架构图说明
        </>
        """ + "\n"

        try store.createDocument(relativePath: "demo.md", content: initial)

        // Update layout block via atomic API (simulating Agent edit)
        let (updatedDoc, updatedBlock) = try store.updateBlock(
            relativePath: "demo.md",
            blockID: "layout#0",
            content: "type: hero\ntitle: 全新多主题标题\npills: 本地优先, 多主题渲染"
        )
        XCTAssertEqual(updatedBlock.layout?.title, "全新多主题标题")
        XCTAssertEqual(updatedBlock.layout?.pills, ["本地优先", "多主题渲染"])
        XCTAssertEqual(updatedDoc.block(withID: "media#0")?.media?.src, "assets/arch-overview.png")

        // Block-level diff surfaces modified layout#0
        let review = try store.reviewState(for: "demo.md")
        XCTAssertEqual(review.pendingCount, 1)
        XCTAssertEqual(review.entry(for: "layout#0")?.status, .modified)

        // FTS5 search finds text inside layout & media blocks
        let layoutHits = try store.search(query: "多主题标题", tag: "layout")
        XCTAssertEqual(layoutHits.count, 1)
        XCTAssertEqual(layoutHits[0].blockID, "layout#0")

        let mediaHits = try store.search(query: "架构图说明", tag: "media")
        XCTAssertEqual(mediaHits.count, 1)
        XCTAssertEqual(mediaHits[0].blockID, "media#0")

        // Revert restores old hero title on disk
        let reverted = try store.revertBlock(relativePath: "demo.md", blockID: "layout#0")
        XCTAssertEqual(reverted.pendingCount, 0)
        XCTAssertEqual(try store.readDocument(relativePath: "demo.md").block(withID: "layout#0")?.layout?.title, "旧标题")
    }

    func testMagazineFieldsDropcapDisciplineLabelAndProseColons() throws {
        let source = """
        <meta>
        title: 如何用 AI 将任何技能的学习效率提升 10 倍
        status: active
        tags: ai, learning, magazine
        </>

        <layout>
        type: hero
        title: 如何用
        accent: AI
        title_after: 10 倍速学会任何技能
        subtitle: 一份基于真实教育研究的实战手册。
        </>

        <layout>
        type: columns
        columns: 2
        ---
        dropcap: true
        body: 大多数人用 AI 学习的方式，和过去用搜索引擎没什么两样。

        同一个工具其实能做到强大得多的事：充当一位耐心的私人导师。
        ---
        badge: SECTION 01
        title: 导师难题
        body: 布鲁姆称之为「2 西格玛难题」：一对一辅导极其有效。
        </>

        <discipline>
        label: 法则 · RULE
        别把 AI 当搜索框用。把它当成你从未拥有过的私人导师。
        </>

        <discipline>
        纯文本纪律块不含 label 行，应保持向后兼容。
        </>
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "magazine.md")
        XCTAssertEqual(doc.blocks.count, 5)

        // Hero accent & titleAfter
        let hero = doc.blocks[1].layout
        XCTAssertEqual(hero?.type, .hero)
        XCTAssertEqual(hero?.title, "如何用")
        XCTAssertEqual(hero?.accent, "AI")
        XCTAssertEqual(hero?.titleAfter, "10 倍速学会任何技能")
        XCTAssertEqual(hero?.subtitle, "一份基于真实教育研究的实战手册。")

        // Columns dropcap & multi-paragraph body containing Chinese colons
        let cols = doc.blocks[2].layout
        XCTAssertEqual(cols?.sections.count, 2)
        XCTAssertEqual(cols?.sections[0].dropcap, true)
        XCTAssertTrue(cols?.sections[0].body.contains("同一个工具其实能做到强大得多的事：充当一位耐心的私人导师。") ?? false)
        XCTAssertTrue(cols?.sections[0].keyValues.isEmpty ?? false)
        XCTAssertEqual(cols?.sections[1].dropcap, false)
        XCTAssertEqual(cols?.sections[1].badge, "SECTION 01")
        XCTAssertTrue(cols?.sections[1].body.contains("「2 西格玛难题」：一对一辅导极其有效。") ?? false)

        // Labeled vs plain discipline
        let labeledDiscipline = doc.blocks[3]
        XCTAssertEqual(labeledDiscipline.disciplineLabel, "法则 · RULE")
        XCTAssertEqual(labeledDiscipline.disciplineBody, "别把 AI 当搜索框用。把它当成你从未拥有过的私人导师。")

        let plainDiscipline = doc.blocks[4]
        XCTAssertNil(plainDiscipline.disciplineLabel)
        XCTAssertEqual(plainDiscipline.disciplineBody, "纯文本纪律块不含 label 行，应保持向后兼容。")

        // Lossless round-trip
        let serialized = BDMSerializer.serialize(doc)
        XCTAssertEqual(serialized, source)
        XCTAssertEqual(BDMParser.parse(serialized, relativePath: "magazine.md"), doc)

        // Verify the real sample document (migrated to BDM v2.0) parses cleanly if present in repo
        let sampleURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("examples/sample-space/如何用AI十倍速学会任何技能.md")
        if FileManager.default.fileExists(atPath: sampleURL.path) {
            let sampleText = try String(contentsOf: sampleURL, encoding: .utf8)
            let sampleDoc = BDMParser.parse(sampleText, relativePath: "如何用AI十倍速学会任何技能.md")
            XCTAssertEqual(sampleDoc.blocks.count, 5)
            XCTAssertEqual(sampleDoc.block(withID: "hero#0")?.layout?.accent, "AI")
            XCTAssertEqual(sampleDoc.block(withID: "hero#0")?.layout?.titleAfter, "10 倍速学会任何技能")
            XCTAssertEqual(sampleDoc.block(withID: "columns#0")?.layout?.sections.first?.dropcap, true)
            XCTAssertEqual(sampleDoc.block(withID: "rule#0")?.disciplineLabel, "法则 · RULE")
            XCTAssertEqual(sampleDoc.block(withID: "columns#1")?.layout?.sections.count, 2)
        }
    }
}
