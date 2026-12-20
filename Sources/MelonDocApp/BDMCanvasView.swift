import MelonDocCore
import SwiftUI

struct BDMCanvasView: View {
    @ObservedObject var state: AppState
    @State private var scrollTargetBlockID: String?

    var body: some View {
        VStack(spacing: 0) {
            topBreadcrumbBar
            Divider().overlay(MelonTheme.hairline)

            if let attachmentURL = state.selectedAttachmentURL {
                attachmentPreview(url: attachmentURL)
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

    // MARK: - Top Breadcrumb Bar

    private var topBreadcrumbBar: some View {
        HStack(spacing: 10) {
            if !state.isSidebarVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13.5))
                        .foregroundStyle(MelonTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("显示侧边栏")
            }

            HStack(spacing: 6) {
                Button { state.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(state.canGoBack ? MelonTheme.secondaryText : MelonTheme.mutedText.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoBack)

                Button { state.goForward() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(state.canGoForward ? MelonTheme.secondaryText : MelonTheme.mutedText.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!state.canGoForward)
            }

            HStack(spacing: 6) {
                Text(state.workspaceName)
                    .font(.system(size: 12.5))
                    .foregroundStyle(MelonTheme.mutedText)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(MelonTheme.mutedText.opacity(0.7))
                Text(state.currentDisplayFileName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineLimit(1)
            }

            Spacer()

            // Pending diff review badge
            if state.currentPendingCount > 0 {
                Menu {
                    Button("跳至第一处待审阅") {
                        if let first = state.currentReviewState?.pendingEntries.first {
                            scrollTargetBlockID = first.blockID
                            state.activeSectionBlockID = first.blockID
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
                    HStack(spacing: 5) {
                        Circle()
                            .fill(MelonTheme.tagSage)
                            .frame(width: 6, height: 6)
                        Text("\(state.currentPendingCount) 处待审阅")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MelonTheme.reviewBadgeText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MelonTheme.reviewBadgeBg)
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Toggle sidebar
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isSidebarVisible.toggle()
                }
            } label: {
                Image(systemName: "rectangle.lefthalf.inset.filled")
                    .font(.system(size: 13.5))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .help("切换左侧边栏")

            // Toggle Agent drawer
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    state.isAgentPanelVisible.toggle()
                }
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(state.isAgentPanelVisible ? Color.white : MelonTheme.agentAccent)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(state.isAgentPanelVisible ? MelonTheme.agentAccent : MelonTheme.agentAccent.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)
            .help("切换内置 Agent 助手 (⌘⇧A)")

            // More menu
            Menu {
                Button(state.isSourceMode ? "返回块级阅读视图 (⌘E)" : "切换源码模式 (⌘E)") {
                    state.toggleSourceMode()
                }
                Button("模拟 Agent 更新 <decision> 块") {
                    state.simulateAgentUpdateDecision()
                }
                Divider()
                if state.currentPendingCount > 0 {
                    Button("全部接受待审阅变更") {
                        state.acceptAllPending()
                    }
                    Button("全部还原待审阅变更") {
                        state.revertAllPending()
                    }
                    Divider()
                }
                Button("新建 BDM 文档 (⌘N)") {
                    state.activeModal = .newNote
                }
                Button("在 Finder 中显示") {
                    state.revealCurrentInFinder()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .frame(width: 26, height: 24)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(MelonTheme.paperBg)
    }

    // MARK: - Main Warm Paper Document Canvas

    private func documentCanvas(doc: BDMDocument) -> some View {
        let entries = state.currentReviewState?.entries ?? BDMBlockDiff.diff(baseline: doc, current: doc)

        return ZStack(alignment: .trailing) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 24) {
                        // Document Title
                        Text(doc.title)
                            .font(MelonTheme.titleFont)
                            .foregroundStyle(MelonTheme.titleInk)
                            .textSelection(.enabled)
                            .padding(.bottom, 4)

                        // Zero-indentation flush-left BDM & Markdown blocks
                        ForEach(entries) { entry in
                            BDMBlockView(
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
                    .frame(maxWidth: 740, alignment: .leading)
                    .padding(.horizontal, 52)
                    .padding(.top, 36)
                    .padding(.bottom, 80)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .onChange(of: scrollTargetBlockID) { _, target in
                    guard let target else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    scrollTargetBlockID = nil
                }
                .onChange(of: state.activeSectionBlockID) { _, target in
                    if let target, state.editingBlockID == nil {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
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
                    state.activeSectionBlockID = entry.blockID
                    scrollTargetBlockID = entry.blockID
                } label: {
                    Circle()
                        .fill(
                            isActive
                                ? MelonTheme.tagSage
                                : (hasDiff ? MelonTheme.keyAmber : Color(hex: 0xC8C7C0))
                        )
                        .frame(width: isActive ? 7.5 : 5.5, height: isActive ? 7.5 : 5.5)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("<\(entry.tag)> · \(entry.kind.displayName)")
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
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
                Button("完成并返回画布 (⌘E)") {
                    state.toggleSourceMode()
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

            BDMSourceEditorView(text: $state.sourceDraftText) {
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
            Text("选择或新建一篇 BDM 文档")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MelonTheme.bodyCharcoal)
            Text("本地 Markdown 目录即唯一事实源，支持 AI Agent 块级原子更新与人工审阅。")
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

// MARK: - Single BDM / Markdown Block View

private struct BDMBlockView: View {
    let entry: BlockDiffEntry
    let isEditing: Bool
    let onBeginEdit: () -> Void
    let onCommitEdit: (String) -> Void
    let onCancelEdit: () -> Void
    let onAccept: () -> Void
    let onRevert: () -> Void

    @State private var draftContent: String = ""
    @State private var isHovering: Bool = false
    @State private var showBaselineComparison: Bool = false

    private var displayBlock: BDMBlock? {
        entry.currentBlock ?? entry.baselineBlock
    }

    var body: some View {
        guard let block = displayBlock else {
            return AnyView(EmptyView())
        }

        return AnyView(
            VStack(alignment: .leading, spacing: 7) {
                // Header row: opening `<tag>` (for BDM blocks) + inline Diff review controls
                if block.isBDM || entry.hasChanges {
                    HStack(alignment: .center, spacing: 8) {
                        if block.isBDM {
                            Text(block.openingTag)
                                .font(MelonTheme.monoTagFont)
                                .foregroundStyle(entry.status == .deleted ? MelonTheme.deletedAccent : MelonTheme.tagSage)
                        } else if entry.hasChanges {
                            Text("<markdown>")
                                .font(MelonTheme.monoTagFont)
                                .foregroundStyle(MelonTheme.mutedText)
                        }

                        Spacer()

                        if entry.hasChanges {
                            diffActionControls
                        } else if isHovering && !isEditing {
                            Button {
                                startEditing(block)
                            } label: {
                                Text("编辑")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(MelonTheme.mutedText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(MelonTheme.activePill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Body area
                if isEditing {
                    inlineEditor(for: block)
                } else {
                    renderedBlockBody(for: block)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            startEditing(block)
                        }
                }

                // Optional baseline diff comparison drawer for modified blocks
                if entry.status == .modified && showBaselineComparison, let base = entry.baselineBlock {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("修改前基线内容：")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(MelonTheme.mutedText)
                        Text(base.content)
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

                // Closing `</>` tag for BDM blocks
                if block.isBDM {
                    Text(block.closingTag)
                        .font(MelonTheme.monoTagFont)
                        .foregroundStyle(entry.status == .deleted ? MelonTheme.deletedAccent : MelonTheme.tagSage)
                }
            }
            .onHover { isHovering = $0 }
        )
    }

    private func startEditing(_ block: BDMBlock) {
        draftContent = block.content
        onBeginEdit()
    }

    // MARK: - Block-Level Diff Review Controls

    private var diffStatusLabel: String {
        switch entry.status {
        case .modified: return "Agent 刚更新"
        case .added: return "Agent 新增"
        case .deleted: return "Agent 建议删除"
        case .unchanged: return ""
        }
    }

    private var diffActionControls: some View {
        HStack(spacing: 8) {
            Text(diffStatusLabel)
                .font(.system(size: 11.5))
                .foregroundStyle(MelonTheme.mutedText)

            if entry.status == .modified {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showBaselineComparison.toggle()
                    }
                } label: {
                    Text(showBaselineComparison ? "隐藏原稿" : "对比")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MelonTheme.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(MelonTheme.activePill.opacity(0.75))
                        )
                }
                .buttonStyle(.plain)
            }

            Button(action: onAccept) {
                Text("接受")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(MelonTheme.tagSage)
                    )
            }
            .buttonStyle(.plain)

            Button(action: onRevert) {
                Text("还原")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(MelonTheme.activePill)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Rendered Body

    @ViewBuilder
    private func renderedBlockBody(for block: BDMBlock) -> some View {
        let coreBody = Group {
            if block.kind.isHighlightBlock {
                // `<discipline>` warm light-gray #F3F2EC rounded highlight container, zero borders
                Text(block.content)
                    .font(MelonTheme.bodyFont)
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineSpacing(5.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MelonTheme.disciplineBg)
                    )
            } else if block.kind.isKeyValueBlock && !block.keyValues.isEmpty {
                keyValueGrid(block: block)
            } else if block.isMarkdown {
                MarkdownBlockContentView(markdown: block.content)
            } else {
                standardBDMTextBody(block.content)
            }
        }

        if entry.hasChanges {
            let accentColor = entry.status == .deleted ? MelonTheme.deletedAccent : MelonTheme.tagSage
            let tintColor = entry.status == .deleted ? MelonTheme.deletedTintBg : MelonTheme.diffTintBg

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

    /// Flush-left 2-column grid (152pt amber-brown `#9A5B13` monospace key + flexible `#242422` value)
    private func keyValueGrid(block: BDMBlock) -> some View {
        let lines = block.content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let kvByLine = Dictionary(uniqueKeysWithValues: block.keyValues.map { ($0.lineIndex, $0) })

        return VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(lines.enumerated()), id: \.offset) { idx, rawLine in
                if let kv = kvByLine[idx] {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(kv.key)
                            .font(MelonTheme.monoKeyFont)
                            .foregroundStyle(MelonTheme.keyAmber)
                            .frame(width: 152, alignment: .leading)
                            .textSelection(.enabled)
                        Text(kv.value)
                            .font(MelonTheme.bodyFont)
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineSpacing(4.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                } else if !rawLine.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(rawLine)
                        .font(MelonTheme.bodyFont)
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                        .lineSpacing(5)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func standardBDMTextBody(_ content: String) -> some View {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    Spacer().frame(height: 4)
                } else {
                    Text(inlineAttributed(line))
                        .font(MelonTheme.bodyFont)
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                        .lineSpacing(5.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Focused Inline Editor (#F2F1EA, zero layout jitter)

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
