import XCTest
@testable import MelonDocCore

final class BDMParserTests: XCTestCase {
    func testRoundTripMixedBDMAndMarkdown() {
        let source = """
        <meta>
        title: 本地 AI 知识库架构约束
        status: active
        owner: melonkid
        tags: bdm, architecture, local-first
        updated: 2026-04-19
        </>

        <summary>
        melon-doc 以本地 Markdown + BDM 文件为唯一事实源。
        </>

        <discipline>
        所有写入必须采用临时文件加原子重命名。
        </>

        ## 补充说明

        在任意 BDM 块之外，都可以直接书写标准 Markdown 标题与列表：
        - 零缩进齐左
        - 统一闭标签

        <decision>
        结论: 采用原生 Swift + SwiftUI
        理由：启动速度极快且零 Electron 内存开销
        参考: https://swift.org/documentation
        </>

        <decision>
        结论: 本地 SQLite FTS5 作为派生索引
        </>
        """ + "\n"

        let doc = BDMParser.parse(source, relativePath: "架构决策记录.md")
        XCTAssertEqual(doc.blocks.count, 6)
        XCTAssertEqual(doc.blocks.map(\.id), [
            "meta#0",
            "summary#0",
            "discipline#0",
            "markdown#0",
            "decision#0",
            "decision#1"
        ])
        XCTAssertEqual(doc.title, "本地 AI 知识库架构约束")
        XCTAssertEqual(doc.status, "active")
        XCTAssertEqual(doc.owner, "melonkid")
        XCTAssertEqual(doc.tags, ["bdm", "architecture", "local-first"])
        XCTAssertEqual(doc.updated, "2026-04-19")

        // Shorthand lookup
        XCTAssertEqual(doc.block(withID: "meta")?.id, "meta#0")
        XCTAssertEqual(doc.block(withID: "decision#1")?.index, 5)

        // Round-trip serialization
        let serialized = BDMSerializer.serialize(doc)
        XCTAssertEqual(serialized, source)

        let reparsed = BDMParser.parse(serialized, relativePath: "架构决策记录.md")
        XCTAssertEqual(reparsed.blocks, doc.blocks)
        XCTAssertEqual(reparsed.docHash, doc.docHash)
    }

    func testPlainMarkdownSubset() {
        let md = """
        # Pure Markdown Title

        Just a standard paragraph with **bold** and `code`.

        - Item 1
        - Item 2
        """ + "\n"

        let doc = BDMParser.parse(md, relativePath: "notes.md")
        XCTAssertEqual(doc.blocks.count, 1)
        XCTAssertEqual(doc.blocks[0].kind, .markdown)
        XCTAssertEqual(doc.blocks[0].id, "markdown#0")
        XCTAssertEqual(doc.title, "Pure Markdown Title")
        XCTAssertEqual(BDMSerializer.serialize(doc), md)
    }

    func testFencedCodeBlockProtectsTags() {
        let source = """
        ## 语法示例

        ```markdown
        <meta>
        title: 示例里的标签不应被拆成块
        </>
        ```

        <summary>
        真实摘要块
        ```text
        </>
        ```
        </>
        """ + "\n"

        let doc = BDMParser.parse(source)
        XCTAssertEqual(doc.blocks.count, 2)
        XCTAssertEqual(doc.blocks[0].id, "markdown#0")
        XCTAssertTrue(doc.blocks[0].content.contains("<meta>"))
        XCTAssertEqual(doc.blocks[1].id, "summary#0")
        XCTAssertTrue(doc.blocks[1].content.contains("</>"))
        XCTAssertFalse(doc.blocks[1].isUnclosed)
        XCTAssertEqual(BDMSerializer.serialize(doc), source)
    }

    func testUnclosedBlockAndOrphanClosingTag() {
        let source = """
        </>

        <open_questions>
        还没有写完闭标签
        """

        let doc = BDMParser.parse(source)
        XCTAssertEqual(doc.blocks.count, 2)
        XCTAssertEqual(doc.blocks[0].kind, .markdown)
        XCTAssertEqual(doc.blocks[0].content, "</>")
        XCTAssertEqual(doc.blocks[1].kind, .openQuestions)
        XCTAssertTrue(doc.blocks[1].isUnclosed)
    }

    func testKeyValueParsingAndRawPreservation() {
        let source = """
        <specs>
        存储格式: UTF-8 Markdown + BDM
        索引引擎：SQLite3 FTS5
        https://example.com/bare-url
        - 普通列表项不应被误判为键值
        port: 8080
        </>
        """ + "\n"

        let doc = BDMParser.parse(source)
        guard let specs = doc.block(withID: "specs#0") else {
            return XCTFail("Expected specs#0")
        }
        XCTAssertEqual(specs.keyValues.count, 3)
        XCTAssertEqual(specs.keyValues[0].key, "存储格式")
        XCTAssertEqual(specs.keyValues[0].value, "UTF-8 Markdown + BDM")
        XCTAssertEqual(specs.keyValues[1].key, "索引引擎")
        XCTAssertEqual(specs.keyValues[1].value, "SQLite3 FTS5")
        XCTAssertEqual(specs.keyValues[2].key, "port")
        XCTAssertEqual(specs.keyValues[2].value, "8080")
        // Raw content preserves all lines including bare URL and list item
        XCTAssertTrue(specs.content.contains("https://example.com/bare-url"))
        XCTAssertTrue(specs.content.contains("- 普通列表项不应被误判为键值"))
    }

    func testAtomicBlockUpdateAppendAndDelete() throws {
        let initial = """
        <meta>
        title: Test Doc
        </>

        <summary>
        Initial summary
        </>
        """ + "\n"

        let doc0 = BDMParser.parse(initial, relativePath: "test.md")

        // Update block
        let (doc1, updated) = try doc0.updatingBlock(id: "summary#0", content: "Updated summary")
        XCTAssertEqual(updated.id, "summary#0")
        XCTAssertEqual(updated.content, "Updated summary")
        XCTAssertNotEqual(doc1.docHash, doc0.docHash)

        // Append after meta#0
        let (doc2, appended) = try doc1.appendingBlock(
            tag: "discipline",
            content: "Never skip tests.",
            afterBlockID: "meta#0"
        )
        XCTAssertEqual(doc2.blocks.map(\.id), ["meta#0", "discipline#0", "summary#0"])
        XCTAssertEqual(appended.id, "discipline#0")

        // Append custom tag at end
        let (doc3, custom) = try doc2.appendingBlock(tag: "custom_note", content: "Hello custom")
        XCTAssertEqual(custom.kind, .custom)
        XCTAssertEqual(custom.id, "custom_note#0")
        XCTAssertEqual(doc3.blocks.count, 4)

        // Delete discipline#0
        let (doc4, deleted) = try doc3.deletingBlock(id: "discipline#0")
        XCTAssertEqual(deleted.id, "discipline#0")
        XCTAssertEqual(doc4.blocks.map(\.id), ["meta#0", "summary#0", "custom_note#0"])
    }
}
