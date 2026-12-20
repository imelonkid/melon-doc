import Foundation

/// Diff status of an individual block relative to its baseline snapshot.
public enum BlockDiffStatus: String, Codable, Sendable, Equatable, Hashable {
    case unchanged
    case added
    case modified
    case deleted
}

/// A single block-level diff entry comparing baseline snapshot vs. current disk content.
public struct BlockDiffEntry: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { blockID }
    public let blockID: String
    public let status: BlockDiffStatus
    public let tag: String
    public let kind: BDMBlockKind
    public let baselineBlock: BDMBlock?
    public let currentBlock: BDMBlock?
    public let orderIndex: Int

    public init(
        blockID: String,
        status: BlockDiffStatus,
        tag: String,
        kind: BDMBlockKind,
        baselineBlock: BDMBlock?,
        currentBlock: BDMBlock?,
        orderIndex: Int
    ) {
        self.blockID = blockID
        self.status = status
        self.tag = tag
        self.kind = kind
        self.baselineBlock = baselineBlock
        self.currentBlock = currentBlock
        self.orderIndex = orderIndex
    }

    public var hasChanges: Bool {
        status != .unchanged
    }
}

/// Computes block-level diffs between a baseline `BDMDocument` and the current `BDMDocument`.
public enum BDMBlockDiff {
    /// Computes ordered block-level diff entries.
    /// - Parameters:
    ///   - baseline: The saved baseline snapshot document. If `nil` and `treatNilBaselineAsUnchanged` is true,
    ///     all current blocks are reported as `.unchanged`. If false, all current blocks are `.added`.
    ///   - current: The current document on disk.
    ///   - treatNilBaselineAsUnchanged: Controls behavior when no baseline snapshot exists yet.
    public static func diff(
        baseline: BDMDocument?,
        current: BDMDocument,
        treatNilBaselineAsUnchanged: Bool = true
    ) -> [BlockDiffEntry] {
        guard let baseline else {
            let status: BlockDiffStatus = treatNilBaselineAsUnchanged ? .unchanged : .added
            return current.blocks.enumerated().map { idx, block in
                BlockDiffEntry(
                    blockID: block.id,
                    status: status,
                    tag: block.tag,
                    kind: block.kind,
                    baselineBlock: treatNilBaselineAsUnchanged ? block : nil,
                    currentBlock: block,
                    orderIndex: idx
                )
            }
        }

        let baselineByID = Dictionary(uniqueKeysWithValues: baseline.blocks.map { ($0.id, $0) })
        let currentIDs = Set(current.blocks.map { $0.id })

        // Collect deleted baseline blocks keyed by the ID of the preceding surviving baseline block
        // (or nil if deleted before the first surviving block).
        var deletedAfter: [String?: [BDMBlock]] = [:]
        var lastSurvivingID: String? = nil
        for baseBlock in baseline.blocks {
            if currentIDs.contains(baseBlock.id) {
                lastSurvivingID = baseBlock.id
            } else {
                deletedAfter[lastSurvivingID, default: []].append(baseBlock)
            }
        }

        var entries: [BlockDiffEntry] = []

        func appendDeleted(after anchorID: String?) {
            guard let deletedBlocks = deletedAfter[anchorID] else { return }
            for del in deletedBlocks {
                entries.append(BlockDiffEntry(
                    blockID: del.id,
                    status: .deleted,
                    tag: del.tag,
                    kind: del.kind,
                    baselineBlock: del,
                    currentBlock: nil,
                    orderIndex: entries.count
                ))
            }
        }

        // Emit any blocks deleted before the first surviving block
        appendDeleted(after: nil)

        for curr in current.blocks {
            if let base = baselineByID[curr.id] {
                let status: BlockDiffStatus = (
                    base.content == curr.content
                    && base.tag == curr.tag
                    && base.headerArg == curr.headerArg
                )
                    ? .unchanged
                    : .modified
                entries.append(BlockDiffEntry(
                    blockID: curr.id,
                    status: status,
                    tag: curr.tag,
                    kind: curr.kind,
                    baselineBlock: base,
                    currentBlock: curr,
                    orderIndex: entries.count
                ))
                appendDeleted(after: curr.id)
            } else {
                entries.append(BlockDiffEntry(
                    blockID: curr.id,
                    status: .added,
                    tag: curr.tag,
                    kind: curr.kind,
                    baselineBlock: nil,
                    currentBlock: curr,
                    orderIndex: entries.count
                ))
            }
        }

        return entries
    }
}

/// Holds the diff review state for a single document and provides immutable per-block accept/revert transitions.
public struct BlockReviewState: Codable, Sendable, Equatable, Identifiable {
    public var id: String { relativePath }
    public let relativePath: String
    public let baseline: BDMDocument
    public let current: BDMDocument
    public let entries: [BlockDiffEntry]

    public init(relativePath: String, baseline: BDMDocument, current: BDMDocument) {
        self.relativePath = relativePath
        self.baseline = baseline
        self.current = current
        self.entries = BDMBlockDiff.diff(baseline: baseline, current: current, treatNilBaselineAsUnchanged: false)
    }

    public var pendingEntries: [BlockDiffEntry] {
        entries.filter { $0.hasChanges }
    }

    public var pendingCount: Int {
        pendingEntries.count
    }

    public var hasPendingChanges: Bool {
        pendingCount > 0
    }

    public func entry(for blockID: String) -> BlockDiffEntry? {
        if let exact = entries.first(where: { $0.blockID == blockID }) {
            return exact
        }
        if !blockID.contains("#") {
            let candidate = "\(blockID)#0"
            return entries.first(where: { $0.blockID == candidate })
        }
        return nil
    }

    /// Accepts a single block's change by updating `baseline` to match `current` for that block.
    public func accepting(blockID: String) throws -> BlockReviewState {
        guard let target = entry(for: blockID) else {
            throw WorkspaceError.blockNotFound(blockID)
        }
        guard target.hasChanges else { return self }

        var newBaselineBlocks = baseline.blocks
        switch target.status {
        case .unchanged:
            return self
        case .modified:
            guard let currBlock = target.currentBlock,
                  let idx = newBaselineBlocks.firstIndex(where: { $0.id == target.blockID })
            else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            newBaselineBlocks[idx] = currBlock
        case .added:
            guard let currBlock = target.currentBlock else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            let insertIdx = insertionIndex(for: currBlock, in: newBaselineBlocks, referenceOrder: current.blocks)
            newBaselineBlocks.insert(currBlock, at: insertIdx)
        case .deleted:
            guard let idx = newBaselineBlocks.firstIndex(where: { $0.id == target.blockID }) else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            newBaselineBlocks.remove(at: idx)
        }

        let serialized = BDMSerializer.serialize(blocks: newBaselineBlocks)
        let newBaseline = BDMParser.parse(serialized, relativePath: relativePath)
        return BlockReviewState(relativePath: relativePath, baseline: newBaseline, current: current)
    }

    /// Reverts a single block's change by updating `current` to match `baseline` for that block.
    public func reverting(blockID: String) throws -> BlockReviewState {
        guard let target = entry(for: blockID) else {
            throw WorkspaceError.blockNotFound(blockID)
        }
        guard target.hasChanges else { return self }

        var newCurrentBlocks = current.blocks
        switch target.status {
        case .unchanged:
            return self
        case .modified:
            guard let baseBlock = target.baselineBlock,
                  let idx = newCurrentBlocks.firstIndex(where: { $0.id == target.blockID })
            else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            newCurrentBlocks[idx] = baseBlock
        case .added:
            guard let idx = newCurrentBlocks.firstIndex(where: { $0.id == target.blockID }) else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            newCurrentBlocks.remove(at: idx)
        case .deleted:
            guard let baseBlock = target.baselineBlock else {
                throw WorkspaceError.blockNotFound(blockID)
            }
            let insertIdx = insertionIndex(for: baseBlock, in: newCurrentBlocks, referenceOrder: baseline.blocks)
            newCurrentBlocks.insert(baseBlock, at: insertIdx)
        }

        let serialized = BDMSerializer.serialize(blocks: newCurrentBlocks)
        let newCurrent = BDMParser.parse(serialized, relativePath: relativePath)
        return BlockReviewState(relativePath: relativePath, baseline: baseline, current: newCurrent)
    }

    /// Accepts all pending changes (baseline becomes current).
    public func acceptingAll() -> BlockReviewState {
        BlockReviewState(relativePath: relativePath, baseline: current, current: current)
    }

    /// Reverts all pending changes (current becomes baseline).
    public func revertingAll() -> BlockReviewState {
        BlockReviewState(relativePath: relativePath, baseline: baseline, current: baseline)
    }

    /// Finds the best insertion index in `targetBlocks` using the predecessor in `referenceOrder`.
    private func insertionIndex(
        for block: BDMBlock,
        in targetBlocks: [BDMBlock],
        referenceOrder: [BDMBlock]
    ) -> Int {
        guard let refIdx = referenceOrder.firstIndex(where: { $0.id == block.id }) else {
            return targetBlocks.count
        }
        // Walk backwards in referenceOrder to find the nearest preceding block that exists in targetBlocks
        if refIdx > 0 {
            for i in stride(from: refIdx - 1, through: 0, by: -1) {
                let prevID = referenceOrder[i].id
                if let targetIdx = targetBlocks.firstIndex(where: { $0.id == prevID }) {
                    return targetIdx + 1
                }
            }
        }
        return 0
    }
}
