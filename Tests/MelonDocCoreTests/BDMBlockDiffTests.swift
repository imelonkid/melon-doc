import XCTest
@testable import MelonDocCore

final class BDMBlockDiffTests: XCTestCase {
    func testDiffStatusesAndAcceptRevert() throws {
        let baselineText = """
        <meta>
        title: Diff Test
        </>

        <summary>
        Original summary
        </>

        <discipline>
        Keep it simple.
        </>
        """ + "\n"

        let currentText = """
        <meta>
        title: Diff Test
        </>

        <summary>
        Agent updated summary
        </>

        <log>
        2026-04-19: Agent appended log
        </>
        """ + "\n"

        let baseline = BDMParser.parse(baselineText, relativePath: "diff.md")
        let current = BDMParser.parse(currentText, relativePath: "diff.md")

        let state = BlockReviewState(relativePath: "diff.md", baseline: baseline, current: current)
        XCTAssertEqual(state.pendingCount, 3)
        XCTAssertEqual(state.entry(for: "meta#0")?.status, .unchanged)
        XCTAssertEqual(state.entry(for: "summary#0")?.status, .modified)
        XCTAssertEqual(state.entry(for: "discipline#0")?.status, .deleted)
        XCTAssertEqual(state.entry(for: "log#0")?.status, .added)

        // Accept modified summary#0 -> updates baseline, leaving 2 pending diffs
        let afterAcceptSummary = try state.accepting(blockID: "summary#0")
        XCTAssertEqual(afterAcceptSummary.pendingCount, 2)
        XCTAssertEqual(afterAcceptSummary.entry(for: "summary#0")?.status, .unchanged)
        XCTAssertEqual(afterAcceptSummary.baseline.block(withID: "summary#0")?.content, "Agent updated summary")

        // Revert deleted discipline#0 -> restores discipline#0 in current, leaving 1 pending diff (log#0)
        let afterRevertDeleted = try afterAcceptSummary.reverting(blockID: "discipline#0")
        XCTAssertEqual(afterRevertDeleted.pendingCount, 1)
        XCTAssertEqual(afterRevertDeleted.entry(for: "discipline#0")?.status, .unchanged)
        XCTAssertEqual(afterRevertDeleted.current.block(withID: "discipline#0")?.content, "Keep it simple.")

        // Revert added log#0 -> removes log#0 from current, 0 pending diffs
        let afterRevertAdded = try afterRevertDeleted.reverting(blockID: "log#0")
        XCTAssertEqual(afterRevertAdded.pendingCount, 0)
        XCTAssertNil(afterRevertAdded.current.block(withID: "log#0"))
    }

    func testAcceptAddedAndDeletedBlocks() throws {
        let baseline = BDMParser.parse("""
        <meta>
        title: A
        </>

        <pitfalls>
        Old pitfall
        </>
        """ + "\n", relativePath: "a.md")

        let current = BDMParser.parse("""
        <meta>
        title: A
        </>

        <sources>
        New source
        </>
        """ + "\n", relativePath: "a.md")

        var state = BlockReviewState(relativePath: "a.md", baseline: baseline, current: current)
        XCTAssertEqual(state.pendingCount, 2)

        state = try state.accepting(blockID: "pitfalls#0")
        XCTAssertEqual(state.pendingCount, 1)
        XCTAssertNil(state.baseline.block(withID: "pitfalls#0"))

        state = try state.accepting(blockID: "sources#0")
        XCTAssertEqual(state.pendingCount, 0)
        XCTAssertEqual(state.baseline.block(withID: "sources#0")?.content, "New source")
    }
}
