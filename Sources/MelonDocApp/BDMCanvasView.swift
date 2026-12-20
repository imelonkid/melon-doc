import MelonDocCore
import SwiftUI

struct BDMCanvasView: View {
    @ObservedObject var state: AppState
    @Environment(\.bdmTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            topBreadcrumbBar
            Divider().overlay(MelonTheme.hairline)

            if let attachmentURL = state.selectedAttachmentURL {
                attachmentPreview(url: attachmentURL)
            } else if state.isSplitPreviewMode, let doc = state.livePreviewDocument {
                splitSourceAndPreviewCanvas(doc: doc)
            } else if state.isSourceMode {
                sourceModeCanvas
            } else if let doc = state.currentDocument {
                documentCanvas(doc: doc)
            } else {
                emptyWorkspaceView
            }
        }
        .background(MelonTheme.paperBg)
    }

    // MARK: - Top Breadcrumb Bar + Mode Switcher

    private var topBreadcrumbBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isSidebarVisible.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(state.isSidebarVisible ? "收起主导航栏 (⌘\\)" : "展开主导航栏 (⌘\\)")

            if !state.isSecondaryVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSecondaryVisible = true
                    }
                } label: {
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 12))
                        .foregroundStyle(MelonTheme.secondaryText)
                        .frame(width: 22, height: 24)
                }
                .buttonStyle(.plain)
                .help("展开二级目录栏")
            }

            HStack(spacing: 5) {
                Button { state.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(state.canGoBack ? MelonTheme.secondaryText : MelonTheme.mutedText.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoBack)

                Button { state.goForward() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(state.canGoForward ? MelonTheme.secondaryText : MelonTheme.mutedText.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoForward)
            }

            HStack(spacing: 5) {
                Text(state.workspaceName)
                    .font(.system(size: 12))
                    .foregroundStyle(MelonTheme.mutedText)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(MelonTheme.mutedText.opacity(0.7))
                Text(state.currentDisplayFileName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineLimit(1)
            }

            Spacer()

            // Pending diff review badge
            if state.currentPendingCount > 0 {
                Menu {
                    Button("跳至第一处待审阅") {
                        if let first = state.currentReviewState?.pendingEntries.first {
                            state.scrollToBlock(first.blockID)
                        }
                    }
                    Divider()
                    Button("全部接受 (\(state.currentPendingCount))") {
                        state.acceptAllPending()
                    }
                    Button("全部还原") {
                        state.revertAllPending()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(MelonTheme.diffAccent)
                            .frame(width: 5.5, height: 5.5)
                        Text("\(state.currentPendingCount) 处待审阅")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(MelonTheme.reviewBadgeText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(MelonTheme.reviewBadgeBg)
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Segmented mode switcher: 阅读（默认） | BDM 编辑 | 源码
            if state.currentDocument != nil && state.selectedAttachmentURL == nil {
                modeSwitcherControl
            }

            // Split Mode toggle: Left Source | Right Live Preview
            if state.currentDocument != nil && state.selectedAttachmentURL == nil {
                Button {
                    state.toggleSplitPreviewMode()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "rectangle.split.2x1")
                            .font(.system(size: 11))
                        Text("分屏")
                            .font(.system(size: 11.5, weight: state.isSplitPreviewMode ? .semibold : .medium))
                    }
                    .foregroundStyle(state.isSplitPreviewMode ? Color.white : MelonTheme.secondaryText)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(state.isSplitPreviewMode ? theme.accent : MelonTheme.activePill.opacity(0.85))
                    )
                }
                .buttonStyle(.plain)
                .help("左侧源码 / 右侧实时预览分屏 (⌘⇧S)")
            }

            // Back to full AI Chat entry
            Button {
                state.showChatPane()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                    Text("对话")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(MelonTheme.agentAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(MelonTheme.agentAccent.opacity(0.11))
                )
            }
            .buttonStyle(.plain)
            .help("返回 AI 对话入口 (⌘0)")

            // Side-by-side split Agent drawer toggle
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isAgentPanelVisible.toggle()
                }
            } label: {
                Image(systemName: "rectangle.righthalf.inset.filled")
                    .font(.system(size: 13))
                    .foregroundStyle(state.isAgentPanelVisible ? MelonTheme.tagSage : MelonTheme.secondaryText)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("分屏打开右侧 Agent 面板 (⌘⇧A)")

            // More menu
            Menu {
                Button("阅读模式 (⌘1)") { state.setCanvasMode(.reader) }
                Button("BDM 块级编辑模式 (⌘2)") { state.setCanvasMode(.bdmEdit) }
                Button("源码模式 (⌘E)") { state.setCanvasMode(.source) }
                Divider()
                Button("模拟 Agent 更新 <decision> 块") {
                    state.simulateAgentUpdateDecision()
                }
                if state.currentPendingCount > 0 {
                    Divider()
                    Button("全部接受待审阅变更") {
                        state.acceptAllPending()
                    }
                    Button("全部还原待审阅变更") {
                        state.revertAllPending()
                    }
                }
                Divider()
                Button("新建文档 (⌘N)") {
                    state.activeModal = .newNote
                }
                Button("在 Finder 中显示") {
                    state.revealCurrentInFinder()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.leading, (!state.isSidebarVisible && !state.isSecondaryVisible) ? 78 : 14)
        .padding(.trailing, 14)
        .frame(height: 38)
        .background(MelonTheme.paperBg)
    }

    private var modeSwitcherControl: some View {
        HStack(spacing: 2) {
            ForEach(CanvasMode.allCases) { mode in
                let isSelected = state.canvasMode == mode
                Button {
                    state.setCanvasMode(mode)
                } label: {
                    Text(mode.rawValue)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? MelonTheme.titleInk : MelonTheme.mutedText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? theme.cardBg : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 1, y: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(MelonTheme.activePill.opacity(0.85))
        )
    }

    // MARK: - Main Warm Paper Document Canvas

    private func documentCanvas(doc: BDMDocument) -> some View {
        let entries = state.currentReviewState?.entries ?? BDMBlockDiff.diff(baseline: doc, current: doc)

        return Group {
            if state.isReaderMode && theme.id == .editorialMagazine {
                BDMMagazineDocumentView(
                    doc: doc,
                    entries: entries,
                    workspaceRootURL: state.workspaceURL,
                    onPreviewFile: { state.quickLookModalURL = $0 },
                    onAccept: { state.acceptBlock($0) },
                    onRevert: { state.revertBlock($0) }
                )
            } else {
                standardDocumentCanvas(doc: doc, entries: entries)
            }
        }
    }

    private func standardDocumentCanvas(doc: BDMDocument, entries: [BlockDiffEntry]) -> some View {
        ZStack(alignment: .trailing) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: state.isReaderMode ? 0 : 13) {
                        // Document Title
                        Text(doc.title)
                            .font(MelonTheme.titleFont)
                            .foregroundStyle(MelonTheme.titleInk)
                            .textSelection(.enabled)
                            .padding(.bottom, state.isReaderMode ? 8 : 0)

                        if state.isReaderMode {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                let prevKind = idx > 0 ? entries[idx - 1].kind : nil
                                let needsDivider = idx > 0 && prevKind != .meta && !entry.hasChanges && !(idx > 0 && entries[idx - 1].hasChanges)
                                if needsDivider {
                                    Divider()
                                        .overlay(MelonTheme.hairline)
                                        .padding(.vertical, 2)
                                }
                                ReaderBlockView(
                                    entry: entry,
                                    workspaceRootURL: state.workspaceURL,
                                    onPreviewFile: { state.quickLookModalURL = $0 },
                                    onAccept: { state.acceptBlock(entry.blockID) },
                                    onRevert: { state.revertBlock(entry.blockID) }
                                )
                                .id(entry.blockID)
                            }
                        } else {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                if idx > 0 {
                                    Divider()
                                        .overlay(theme.hairline.opacity(0.85))
                                        .padding(.vertical, 2)
                                }
                                BDMEditBlockView(
                                    entry: entry,
                                    isEditing: state.editingBlockID == entry.blockID,
                                    onBeginEdit: {
                                        guard entry.status != .deleted else { return }
                                        state.editingBlockID = entry.blockID
                                        state.activeSectionBlockID = entry.blockID
                                    },
                                    onCommitEdit: { newContent in
                                        state.saveEditedBlock(blockID: entry.blockID, newContent: newContent)
                                    },
                                    onCancelEdit: {
                                        state.editingBlockID = nil
                                    },
                                    onAccept: {
                                        state.acceptBlock(entry.blockID)
                                    },
                                    onRevert: {
                                        state.revertBlock(entry.blockID)
                                    }
                                )
                                .id(entry.blockID)
                            }
                        }
                    }
                    .frame(maxWidth: 840, alignment: .leading)
                    .padding(.horizontal, 36)
                    .padding(.top, 20)
                    .padding(.bottom, 48)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .onChange(of: state.explicitScrollTarget?.id) { _, _ in
                    guard let target = state.explicitScrollTarget?.blockID else { return }
                    proxy.scrollTo(target, anchor: .top)
                }
            }

            // Right-edge vertical section navigation dots
            if entries.count > 1 {
                sectionNavigationDots(entries: entries)
                    .padding(.trailing, 18)
            }
        }
    }

    private func sectionNavigationDots(entries: [BlockDiffEntry]) -> some View {
        VStack(spacing: 10) {
            ForEach(entries) { entry in
                let isActive = state.activeSectionBlockID == entry.blockID
                let hasDiff = entry.hasChanges
                Button {
                    state.scrollToBlock(entry.blockID)
                } label: {
                    Circle()
                        .fill(
                            isActive
                                ? MelonTheme.accentTeal
                                : (hasDiff ? MelonTheme.diffAccent : Color(hex: 0xC8C7C0))
                        )
                        .frame(width: isActive ? 7.5 : 5.5, height: isActive ? 7.5 : 5.5)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(state.isReaderMode ? entry.kind.displayName : "<\(entry.tag)> · \(entry.kind.displayName)")
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
    }

    // MARK: - Split Mode Canvas: Left BDM Source | Right Live Rendered Preview

    private func splitSourceAndPreviewCanvas(doc: BDMDocument) -> some View {
        let entries: [BlockDiffEntry] = {
            if let review = state.currentReviewState, doc.rawText == review.current.rawText {
                return review.entries
            }
            return BDMBlockDiff.diff(baseline: state.currentReviewState?.baseline ?? doc, current: doc)
        }()

        return HStack(spacing: 0) {
            // Left: Live 3-Color BDM Source Editor
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("BDM / Markdown 源码")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.accentText)
                    Spacer()
                    Text("实时预览 · 自动保存")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.mutedText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(theme.sidebarBg.opacity(0.7))

                Divider().overlay(theme.hairline)

                BDMSourceEditorView(text: $state.sourceDraftText, theme: theme) {
                    state.commitSourceModeIfNeeded()
                }
            }
            .frame(minWidth: 320, maxWidth: .infinity)

            Divider().overlay(theme.hairline)

            // Right: Live Rendered Preview (follows active theme!)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                    Text("实时预览 · \(state.themeID.displayName)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                    Spacer()
                    Button("退出分屏") {
                        state.toggleSplitPreviewMode()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.accentText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(theme.sidebarBg.opacity(0.7))

                Divider().overlay(theme.hairline)

                if theme.id == .editorialMagazine {
                    BDMMagazineDocumentView(
                        doc: doc,
                        entries: entries,
                        workspaceRootURL: state.workspaceURL,
                        onPreviewFile: { state.quickLookModalURL = $0 },
                        onAccept: { state.acceptBlock($0) },
                        onRevert: { state.revertBlock($0) }
                    )
                } else {
                    standardDocumentCanvas(doc: doc, entries: entries)
                }
            }
            .frame(minWidth: 360, maxWidth: .infinity)
        }
    }

    // MARK: - Source Mode Canvas (⌘E)

    private var sourceModeCanvas: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("BDM / Markdown 源码模式")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(MelonTheme.tagSage)
                Text("三色实时语法高亮 · 自动保存")
                    .font(.system(size: 11.5))
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button("返回阅读模式 (⌘E)") {
                    state.setCanvasMode(.reader)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(MelonTheme.tagSage)
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(MelonTheme.disciplineBg)

            Divider().overlay(MelonTheme.hairline)

            BDMSourceEditorView(text: $state.sourceDraftText, theme: theme) {
                state.commitSourceModeIfNeeded()
            }
        }
    }

    // MARK: - QuickLook Attachment Preview

    private func attachmentPreview(url: URL) -> some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "paperclip")
                    .foregroundStyle(MelonTheme.secondaryText)
                Text(url.lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                Spacer()
                Button("在 Finder 中显示") {
                    state.revealCurrentInFinder()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(MelonTheme.disciplineBg)

            Divider().overlay(MelonTheme.hairline)

            QuickLookPreviewView(url: url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Empty State

    private var emptyWorkspaceView: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(MelonTheme.mutedText)
            Text("选择或新建一篇知识库文档")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MelonTheme.bodyCharcoal)
            Text("本地 Markdown 目录即唯一事实源，默认纯净阅读体验，支持 AI Agent 块级更新与人工审阅。")
                .font(.system(size: 13))
                .foregroundStyle(MelonTheme.mutedText)
            HStack(spacing: 10) {
                Button("打开本地目录") {
                    state.openWorkspacePanel()
                }
                .buttonStyle(.bordered)
                Button("新建文档 (⌘N)") {
                    state.activeModal = .newNote
                }
                .buttonStyle(.borderedProminent)
                .tint(MelonTheme.tagSage)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 1. Clean Borderless Editorial Reader Block View (Default Mode — Zero Raw BDM Tags)

private struct ReaderBlockView: View {
    let entry: BlockDiffEntry
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void
    let onAccept: () -> Void
    let onRevert: () -> Void

    @State private var isHovering: Bool = false
    @State private var showBaselineComparison: Bool = false

    private static let forceHoverPreview: Bool = CommandLine.arguments.contains("--preview-hover")

    private var displayBlock: BDMBlock? {
        entry.currentBlock ?? entry.baselineBlock
    }

    private var showFloatingReviewBar: Bool {
        entry.hasChanges && (isHovering || showBaselineComparison || Self.forceHoverPreview)
    }

    var body: some View {
        if let block = displayBlock {
            VStack(alignment: .leading, spacing: 6) {
                readerBodyWithDiffWrapper(block: block)

                if entry.status == .modified && showBaselineComparison, let base = entry.baselineBlock {
                    BaselineComparisonDrawer(baselineContent: base.content)
                        .padding(.top, 2)
                }
            }
            .padding(.vertical, block.kind == .meta ? 4 : (entry.hasChanges ? 6 : 11))
            .onHover { hovering in
                guard entry.hasChanges else { return }
                isHovering = hovering
            }
        }
    }

    @ViewBuilder
    private func readerBodyWithDiffWrapper(block: BDMBlock) -> some View {
        if entry.hasChanges {
            let accentColor = entry.status == .deleted ? MelonTheme.deletedAccent : MelonTheme.diffAccent
            let tintColor = entry.status == .deleted ? MelonTheme.deletedTintBg : MelonTheme.diffTintBg

            HStack(spacing: 0) {
                Rectangle()
                    .fill(accentColor)
                    .frame(width: 3)
                readerSemanticContent(for: block)
                    .padding(.leading, 13)
                    .padding(.trailing, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(entry.status == .deleted ? 0.65 : 1.0)
            }
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tintColor)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) {
                DiffActionControlsView(
                    entry: entry,
                    showBaselineComparison: $showBaselineComparison,
                    onAccept: onAccept,
                    onRevert: onRevert
                )
                .padding(.top, 9)
                .padding(.trailing, 12)
                .opacity(showFloatingReviewBar ? 1.0 : 0.0)
                .allowsHitTesting(showFloatingReviewBar)
                .animation(.easeInOut(duration: 0.14), value: showFloatingReviewBar)
            }
        } else {
            readerSemanticContent(for: block)
        }
    }

    @ViewBuilder
    private func readerSemanticContent(for block: BDMBlock) -> some View {
        switch block.kind {
        case .meta:
            readerMetaBar(block: block)

        case .summary:
            Text(editorialAttributed(block.content))
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(MelonTheme.secondaryText)
                .lineSpacing(4.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

        case .discipline:
            HStack(alignment: .top, spacing: 0) {
                Rectangle()
                    .fill(MelonTheme.accentTeal.opacity(0.7))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(block.disciplineLabel ?? "核心纪律")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MelonTheme.accentGreenText)
                    Text(editorialAttributed(block.disciplineBody))
                        .font(MelonTheme.bodyFont)
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(MelonTheme.disciplineBg)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .decision:
            readerDecisionRow(block: block)

        case .specs, .io:
            readerSpecSection(block: block)

        case .pitfalls, .sources, .openQuestions, .log, .custom:
            readerTitledSection(block: block)

        case .media:
            if let media = block.media {
                BDMMediaBlockView(
                    item: media,
                    workspaceRootURL: workspaceRootURL,
                    onPreviewFile: onPreviewFile
                )
            } else {
                readerTitledSection(block: block)
            }

        case .gallery:
            if let gallery = block.gallery {
                BDMGalleryBlockView(
                    spec: gallery,
                    workspaceRootURL: workspaceRootURL,
                    onPreviewFile: onPreviewFile
                )
            } else {
                readerTitledSection(block: block)
            }

        case .layout:
            if let layout = block.layout {
                BDMLayoutBlockView(
                    spec: layout,
                    workspaceRootURL: workspaceRootURL,
                    onPreviewFile: onPreviewFile
                )
            } else {
                readerTitledSection(block: block)
            }

        case .markdown:
            MarkdownBlockContentView(markdown: block.content)
        }
    }

    /// Subtle metadata chip/pill row for `<meta>` (no raw tags)
    private func readerMetaBar(block: BDMBlock) -> some View {
        let map = Dictionary(uniqueKeysWithValues: block.keyValues.map { ($0.key.lowercased(), $0.value) })
        let status = map["status"] ?? map["状态"]
        let owner = map["owner"] ?? map["负责人"]
        let updated = map["updated"] ?? map["更新日期"] ?? map["更新时间"]
        let rawTags = map["tags"] ?? map["标签"] ?? ""
        let tags = rawTags
            .components(separatedBy: CharacterSet(charactersIn: ",，"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let knownKeys: Set<String> = ["title", "标题", "status", "状态", "owner", "负责人", "updated", "更新日期", "更新时间", "tags", "标签"]
        let extraPairs = block.keyValues.filter { !knownKeys.contains($0.key.lowercased()) }

        return VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if let status, !status.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(MelonTheme.accentTeal)
                                .frame(width: 5.5, height: 5.5)
                            Text(status)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(MelonTheme.accentGreenText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule().fill(MelonTheme.accentTealSoft)
                        )
                    }

                    if let owner, !owner.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "person")
                                .font(.system(size: 10.5))
                            Text(owner)
                                .font(.system(size: 12))
                        }
                        .foregroundStyle(MelonTheme.mutedText)
                    }

                    if let updated, !updated.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 10.5))
                            Text(updated)
                                .font(.system(size: 12))
                        }
                        .foregroundStyle(MelonTheme.mutedText)
                    }

                    if !tags.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(MelonTheme.secondaryText)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(MelonTheme.disciplineBg)
                                    )
                            }
                        }
                    }
                }
            }

            if !extraPairs.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(extraPairs) { kv in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(kv.key)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(MelonTheme.mutedText)
                                .frame(width: 92, alignment: .leading)
                            Text(kv.value)
                                .font(.system(size: 13))
                                .foregroundStyle(MelonTheme.bodyCharcoal)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    /// Clean borderless 2-column editorial layout for `<decision>` / `@decision`
    private func readerDecisionRow(block: BDMBlock) -> some View {
        let titleKV = block.keyValues.first(where: {
            let k = $0.key.lowercased()
            return k == "标题" || k == "title"
        })
        let otherKVs = block.keyValues.filter { $0.id != titleKV?.id }
        let headerCodeAndTitle = block.decisionCodeAndTitle
        let parsedTitle: (prefix: String?, title: String)? = {
            if let ct = headerCodeAndTitle {
                return (ct.code, ct.title)
            }
            if let titleKV {
                return splitDecisionTitle(titleKV.value)
            }
            return nil
        }()
        let leftColumnWidth: CGFloat = 92

        return VStack(alignment: .leading, spacing: 6) {
            if let parsedTitle {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(parsedTitle.prefix ?? "决策")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(MelonTheme.accentGreenText)
                        .frame(width: leftColumnWidth, alignment: .leading)
                        .textSelection(.enabled)

                    Text(parsedTitle.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(MelonTheme.titleInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.bottom, 1)
            }

            if !otherKVs.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(otherKVs) { kv in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(kv.key)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(MelonTheme.mutedText)
                                .frame(width: leftColumnWidth, alignment: .leading)
                            Text(editorialAttributed(kv.value))
                                .font(MelonTheme.bodyFont)
                                .foregroundStyle(MelonTheme.bodyCharcoal)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                }
            } else if parsedTitle == nil {
                Text(editorialAttributed(block.content))
                    .font(MelonTheme.bodyFont)
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
    }

    private func splitDecisionTitle(_ raw: String) -> (prefix: String?, title: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spaceIdx = trimmed.firstIndex(of: " ") else {
            return (nil, trimmed)
        }
        let head = String(trimmed[..<spaceIdx])
        let rest = String(trimmed[trimmed.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
        // Match IDs like ADR-001, RFC-12, DEC-03
        let isCodePrefix = head.contains("-") && head.count <= 14 && head.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        if isCodePrefix && !rest.isEmpty {
            return (head, rest)
        }
        return (nil, trimmed)
    }

    /// Clean borderless 2-column specification section for `<specs>` and `<io>`
    private func readerSpecSection(block: BDMBlock) -> some View {
        let title = block.kind == .specs ? "规格参数" : "输入输出"
        return VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(MelonTheme.titleInk)

            if !block.keyValues.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(block.keyValues) { kv in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(kv.key)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(MelonTheme.mutedText)
                                .frame(width: 112, alignment: .leading)
                                .textSelection(.enabled)
                            Text(editorialAttributed(kv.value))
                                .font(MelonTheme.bodyFont)
                                .foregroundStyle(MelonTheme.bodyCharcoal)
                                .lineSpacing(3.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                }
            } else {
                Text(editorialAttributed(block.content))
                    .font(MelonTheme.bodyFont)
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
    }

    /// Clean section heading + compact items for `<pitfalls>`, `<sources>`, `<open_questions>`, `<log>`, `<custom>`
    private func readerTitledSection(block: BDMBlock) -> some View {
        let heading: String = {
            switch block.kind {
            case .pitfalls: return "避坑清单"
            case .sources: return "参考来源"
            case .openQuestions: return "待决问题"
            case .log: return "变更日志"
            default: return block.tag.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }()

        let lines = block.content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        return VStack(alignment: .leading, spacing: 7) {
            Text(heading)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(MelonTheme.titleInk)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("•")
                                .font(MelonTheme.bodyFont)
                                .foregroundStyle(MelonTheme.mutedText)
                            Text(editorialAttributed(String(trimmed.dropFirst(2))))
                                .font(MelonTheme.bodyFont)
                                .foregroundStyle(MelonTheme.bodyCharcoal)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    } else {
                        Text(editorialAttributed(trimmed))
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }
}

// MARK: - 2. BDM v2.0 Structured Edit Block View (Restrained 4-Color Morandi Tag Pills)

private struct BDMEditBlockView: View {
    let entry: BlockDiffEntry
    let isEditing: Bool
    let onBeginEdit: () -> Void
    let onCommitEdit: (String) -> Void
    let onCancelEdit: () -> Void
    let onAccept: () -> Void
    let onRevert: () -> Void

    @Environment(\.bdmTheme) private var theme
    @State private var draftContent: String = ""
    @State private var showBaselineComparison: Bool = false

    private var displayBlock: BDMBlock? {
        entry.currentBlock ?? entry.baselineBlock
    }

    var body: some View {
        if let block = displayBlock {
            let pillStyle = theme.tagPillStyle(for: block.kind)
            let isV1 = (block.syntaxVersion == .v1)
            let pillLabel: String = {
                if block.isMarkdown {
                    return isV1 ? "<markdown>" : "@md"
                }
                return isV1 ? "<\(block.tag)>" : "@\(block.tag)"
            }()

            VStack(alignment: .leading, spacing: 8) {
                // Header row: Restrained Morandi Tag Pill + muted inline headerArg + Diff/Edit controls
                HStack(alignment: .center, spacing: 8) {
                    Text(pillLabel)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(entry.status == .deleted ? theme.deletedAccent : pillStyle.fg)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(entry.status == .deleted ? theme.deletedTintBg : pillStyle.bg)
                        )

                    if let arg = block.headerArg, !arg.isEmpty {
                        Text(arg)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.mutedText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .textSelection(.enabled)
                    }

                    Spacer()

                    if entry.hasChanges {
                        DiffActionControlsView(
                            entry: entry,
                            showBaselineComparison: $showBaselineComparison,
                            onAccept: onAccept,
                            onRevert: onRevert
                        )
                    } else if !isEditing {
                        Button {
                            draftContent = block.content
                            onBeginEdit()
                        } label: {
                            Text("编辑")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.mutedText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(theme.activePill.opacity(0.75))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Body area
                if isEditing {
                    inlineEditor(for: block)
                } else {
                    renderedBlockBody(for: block)
                }

                if entry.status == .modified && showBaselineComparison, let base = entry.baselineBlock {
                    BaselineComparisonDrawer(baselineContent: base.content)
                }

                // Only render legacy `</>` for v1 blocks (zero closing tags for v2!)
                if isV1 && block.isBDM {
                    Text("</>")
                        .font(MelonTheme.monoTagFont)
                        .foregroundStyle(entry.status == .deleted ? theme.deletedAccent : pillStyle.fg)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func renderedBlockBody(for block: BDMBlock) -> some View {
        let coreBody = Group {
            if block.kind.isHighlightBlock {
                Text(block.disciplineBody)
                    .font(MelonTheme.bodyFont)
                    .foregroundStyle(theme.bodyInk)
                    .lineSpacing(4.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.disciplineBg)
                    )
            } else if block.isMarkdown {
                MarkdownBlockContentView(markdown: block.content)
            } else {
                v2StructuredBody(block.content)
            }
        }

        if entry.hasChanges {
            let accentColor = entry.status == .deleted ? theme.deletedAccent : theme.diffAccent
            let tintColor = entry.status == .deleted ? theme.deletedTintBg : theme.diffTintBg

            HStack(spacing: 0) {
                Rectangle()
                    .fill(accentColor)
                    .frame(width: 3)
                coreBody
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(entry.status == .deleted ? 0.65 : 1.0)
            }
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tintColor)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            coreBody
        }
    }

    /// Renders BDM v2.0 block lines uniformly:
    /// - `--- [dropcap | badge | title]` as a quiet light-gray section strip
    /// - `key: value` / `键名：值` in a flush-left 2-column grid with restrained warm amber keys across ALL blocks
    /// - Direct prose lines cleanly in charcoal body ink
    private func v2StructuredBody(_ content: String) -> some View {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        return VStack(alignment: .leading, spacing: 5.5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, rawLine in
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    Spacer().frame(height: 3)
                } else if trimmed == "---" || trimmed.hasPrefix("--- ") {
                    let dividerLabel = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    HStack(spacing: 8) {
                        Text("---")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.mutedText)
                        if !dividerLabel.isEmpty {
                            Text(dividerLabel)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(theme.disciplineBg)
                    )
                    .padding(.vertical, 2)
                } else if let kv = parseCompactKeyValue(trimmed) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(kv.key)
                            .font(MelonTheme.monoKeyFont)
                            .foregroundStyle(theme.keyColor)
                            .frame(width: 120, alignment: .leading)
                            .textSelection(.enabled)
                        Text(kv.value)
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(theme.bodyInk)
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                } else {
                    Text(inlineAttributed(rawLine))
                        .font(MelonTheme.bodyFont)
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(4.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func parseCompactKeyValue(_ trimmed: String) -> (key: String, value: String)? {
        guard !trimmed.hasPrefix("- "), !trimmed.hasPrefix("* "), !trimmed.hasPrefix("#") else {
            return nil
        }
        let colonIdx = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" })
        guard let colonIdx else { return nil }
        let key = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
        let value = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !key.contains("，"), !key.contains("。") else { return nil }
        let isPureASCIIKey = key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        if isPureASCIIKey {
            guard key.count <= 16 else { return nil }
        } else {
            guard key.count <= 6 else { return nil }
        }
        return (key, value)
    }

    private func inlineEditor(for block: BDMBlock) -> some View {
        let lineCount = max(3, draftContent.split(separator: "\n", omittingEmptySubsequences: false).count + 1)
        let editorHeight = min(360, CGFloat(lineCount) * 22 + 18)

        return VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $draftContent)
                .font(.system(size: 13.5, design: block.kind.isKeyValueBlock ? .monospaced : .default))
                .foregroundStyle(MelonTheme.bodyCharcoal)
                .scrollContentBackground(.hidden)
                .frame(minHeight: editorHeight)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(MelonTheme.focusedEditBg)
                )

            HStack(spacing: 8) {
                Text("正在编辑 \(block.id)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button("取消") {
                    onCancelEdit()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(MelonTheme.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)

                Button("保存 (⌘↩)") {
                    onCommitEdit(draftContent)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(MelonTheme.tagSage)
                )
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }
}

// MARK: - Shared Diff Controls & Baseline Drawer

private struct DiffActionControlsView: View {
    let entry: BlockDiffEntry
    @Binding var showBaselineComparison: Bool
    let onAccept: () -> Void
    let onRevert: () -> Void

    private var statusLabel: String {
        switch entry.status {
        case .modified: return "Agent 刚更新"
        case .added: return "Agent 新增"
        case .deleted: return "Agent 建议删除"
        case .unchanged: return ""
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(statusLabel)
                .font(.system(size: 11.5))
                .foregroundStyle(MelonTheme.mutedText)

            Rectangle()
                .fill(MelonTheme.hairline)
                .frame(width: 1, height: 11)

            if entry.status == .modified {
                Button {
                    showBaselineComparison.toggle()
                } label: {
                    Text(showBaselineComparison ? "隐藏原稿" : "对比")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(MelonTheme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                }
                .buttonStyle(.plain)
            }

            Button(action: onAccept) {
                Text("接受")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MelonTheme.accentTeal)
                    )
            }
            .buttonStyle(.plain)

            Button(action: onRevert) {
                Text("还原")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(MelonTheme.diffTintBg.opacity(0.95))
        )
    }
}

private struct BaselineComparisonDrawer: View {
    let baselineContent: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("修改前基线内容：")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MelonTheme.mutedText)
            Text(baselineContent)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(MelonTheme.secondaryText)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(MelonTheme.disciplineBg)
        )
    }
}

// MARK: - Standard Markdown Block Renderer

private struct MarkdownBlockContentView: View {
    let markdown: String

    private enum MDElement {
        case heading(level: Int, text: String)
        case codeBlock(lang: String, code: String)
        case quote(String)
        case bullet(String)
        case paragraph(String)
    }

    var body: some View {
        let elements = parseElements(markdown)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(elements.enumerated()), id: \.offset) { _, element in
                switch element {
                case .heading(let level, let text):
                    Text(inlineAttributed(text))
                        .font(.system(size: headingSize(level), weight: .semibold))
                        .foregroundStyle(MelonTheme.titleInk)
                        .padding(.top, level <= 2 ? 6 : 2)
                        .textSelection(.enabled)

                case .codeBlock(_, let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .textSelection(.enabled)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MelonTheme.disciplineBg)
                    )

                case .quote(let text):
                    HStack(spacing: 10) {
                        Rectangle()
                            .fill(MelonTheme.hairline)
                            .frame(width: 3)
                        Text(inlineAttributed(text))
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(MelonTheme.secondaryText)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                    }

                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(MelonTheme.mutedText)
                        Text(inlineAttributed(text))
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }

                case .paragraph(let text):
                    Text(inlineAttributed(text))
                        .font(MelonTheme.bodyFont)
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                        .lineSpacing(5.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 22
        case 2: return 18
        case 3: return 15.5
        default: return 14.5
        }
    }

    private func parseElements(_ text: String) -> [MDElement] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var result: [MDElement] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }
                result.append(.codeBlock(lang: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" })
                let rest = String(trimmed.dropFirst(hashes.count)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty && hashes.count <= 6 {
                    result.append(.heading(level: hashes.count, text: rest))
                    i += 1
                    continue
                }
            }

            if trimmed.hasPrefix("> ") {
                result.append(.quote(String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                result.append(.bullet(String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            result.append(.paragraph(line))
            i += 1
        }
        return result
    }
}

private func inlineAttributed(_ raw: String) -> AttributedString {
    if let parsed = try? AttributedString(
        markdown: raw,
        options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    ) {
        return parsed
    }
    return AttributedString(raw)
}

/// Editorial inline typography helper that highlights backtick code spans and common technical tokens
/// (e.g. `.md`, `expectedDocHash`, `rename`) with a subtle warm-gray monospace pill background.
private func editorialAttributed(_ raw: String) -> AttributedString {
    var processed = raw
    // Auto-wrap bare technical tokens like `.md`, `expectedDocHash`, `rename` if not already backticked
    let autoCodeTokens = [".md", "expectedDocHash", "rename"]
    for token in autoCodeTokens {
        let wrapped = "`\(token)`"
        if processed.contains(token) && !processed.contains(wrapped) {
            processed = processed.replacingOccurrences(of: token, with: wrapped)
        }
    }

    var attributed = inlineAttributed(processed)
    for run in attributed.runs {
        if run.inlinePresentationIntent?.contains(.code) == true {
            attributed[run.range].font = .system(size: 12.5, design: .monospaced)
            attributed[run.range].backgroundColor = MelonTheme.inlineCodeBg
            attributed[run.range].foregroundColor = MelonTheme.bodyCharcoal
        }
    }
    return attributed
}
