import MelonDocCore
import SwiftUI

struct MainChatView: View {
    @ObservedObject var state: AppState
    @State private var showCLIConfig: Bool = false
    @State private var cliCommandDraft: String = ""

    private var dateEyebrow: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE · MMM d"
        return "\(formatter.string(from: Date()).uppercased()) · \(state.workspaceName.uppercased())"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Subtle top utility strip when sidebar is collapsed or CLI config is toggled
            if !state.isSidebarVisible || showCLIConfig {
                topUtilityStrip
                Divider().overlay(MelonTheme.hairline)
            }

            // Pinned Compact Editorial Header + Floating White AI Chat Input Bar
            VStack(alignment: .leading, spacing: 11) {
                editorialHeader
                floatingChatInputBar
                quickActionRow
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(MelonTheme.paperBg)

            Divider().overlay(MelonTheme.hairline.opacity(0.7))

            // Scrollable Content: Continuing Card, Conversation Thread, Notebooks Grid
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        continuingCard

                        if let thread = state.activeThread, !thread.messages.isEmpty {
                            conversationSection(thread: thread)
                        }

                        notebooksGridSection
                    }
                    .frame(maxWidth: 820, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .background(MelonTheme.paperBg)
                .onChange(of: state.activeThread?.messages.count) { _, _ in
                    if let lastID = state.activeThread?.messages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .background(MelonTheme.paperBg)
        .onAppear {
            cliCommandDraft = state.customAgentCommand
        }
    }

    // MARK: - Top Utility Strip (when sidebar collapsed or CLI config open)

    private var topUtilityStrip: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !state.isSidebarVisible {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            state.isSidebarVisible = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 12.5))
                            Text("展开侧边栏")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(MelonTheme.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(MelonTheme.activePill)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("展开侧边栏 (⌘\\)")
                }

                if showCLIConfig {
                    Text("本地 CLI Agent:")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MelonTheme.mutedText)
                    TextField("留空使用内置知识库检索（如 claude -p \"$MELON_DOC_PROMPT\"）", text: $cliCommandDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    Button("保存") {
                        state.saveCustomAgentCommand(cliCommandDraft)
                        state.showToast("已保存本地 Agent 命令")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(MelonTheme.sidebarBg)
        }
    }

    // MARK: - Editorial Header (Compact)

    private var editorialHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateEyebrow)
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.3)
                    .foregroundStyle(MelonTheme.mutedText)
                Text("AI 知识库对话.")
                    .font(.system(size: 24, weight: .bold, design: .serif))
                    .foregroundStyle(MelonTheme.titleInk)
            }

            Spacer()

            HStack(spacing: 8) {
                if state.totalPendingCount > 0 {
                    Button {
                        state.activeModal = .changeHistory
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(MelonTheme.diffAccent)
                                .frame(width: 5.5, height: 5.5)
                            Text("\(state.totalPendingCount) 处待审阅")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(MelonTheme.reviewBadgeText)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(MelonTheme.reviewBadgeBg))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showCLIConfig.toggle()
                } label: {
                    Image(systemName: "terminal")
                        .font(.system(size: 12))
                        .foregroundStyle(showCLIConfig ? MelonTheme.accentTeal : MelonTheme.mutedText)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(MelonTheme.cardBg)
                                .overlay(Circle().stroke(MelonTheme.hairline, lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
                .help("配置外部 CLI Agent 命令")

                Button {
                    state.openCurrentOrFirstDocument()
                } label: {
                    Text("M")
                        .font(.system(size: 12.5, weight: .bold, design: .serif))
                        .foregroundStyle(Color.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(MelonTheme.accentTeal))
                }
                .buttonStyle(.plain)
                .help("打开当前文档阅读视图")
            }
        }
    }

    // MARK: - Floating White AI Chat Input Bar

    private var floatingChatInputBar: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(MelonTheme.accentTeal)
                .frame(width: 2, height: 18)

            TextField("向 AI Agent 提问、检索文档或下达块级维护指令…", text: $state.agentInputText)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, design: .serif))
                .foregroundStyle(MelonTheme.bodyCharcoal)
                .onSubmit {
                    state.sendAgentInstruction()
                }

            Button {
                state.sendAgentInstruction()
            } label: {
                Image(systemName: state.isAgentRunning ? "ellipsis" : "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(MelonTheme.accentTeal)
                            .shadow(color: MelonTheme.accentTeal.opacity(0.25), radius: 3, y: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(state.agentInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isAgentRunning)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(MelonTheme.inputBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(MelonTheme.hairline, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.045), radius: 8, y: 2)
        )
    }

    // MARK: - Quick Action Chips

    private var quickActionRow: some View {
        HStack(spacing: 7) {
            quickChip(icon: "checklist", title: "总结空间待审阅变更") {
                state.runQuickSummaryPendingChanges()
            }
            quickChip(icon: "magnifyingglass", title: "检索架构决策") {
                state.runQuickSearchArchitectureDecisions()
            }
            quickChip(icon: "wand.and.stars", title: "模拟 Agent 更新文档块") {
                state.simulateAgentUpdateDecision(switchToDocument: false)
            }
            Spacer()
        }
    }

    private func quickChip(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                    .foregroundStyle(MelonTheme.accentTeal)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(MelonTheme.cardBg)
                    .overlay(Capsule().stroke(MelonTheme.hairline, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Continuing / Pending Diff Paper Card (Compact Snap AI Ruled Card)

    private var continuingCard: some View {
        let firstPendingReview = state.allPendingReviews.first
        let firstPendingEntry = firstPendingReview?.pendingEntries.first

        return VStack(alignment: .leading, spacing: 6) {
            Text(firstPendingReview != nil ? "CONTINUING · PENDING REVIEW" : "CONTINUING")
                .font(MelonTheme.eyebrowFont)
                .tracking(1.3)
                .foregroundStyle(MelonTheme.mutedText)

            ZStack(alignment: .topLeading) {
                // Subtle horizontal ruled paper lines
                VStack(spacing: 21) {
                    ForEach(0..<4, id: \.self) { _ in
                        Rectangle()
                            .fill(MelonTheme.hairline.opacity(0.55))
                            .frame(height: 0.75)
                    }
                }
                .padding(.top, 34)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(firstPendingReview != nil ? "AGENT UPDATE · 待审阅" : "KNOWLEDGE BASE · READY")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(firstPendingReview != nil ? MelonTheme.reviewBadgeText : MelonTheme.accentGreenText)
                        Image(systemName: firstPendingReview != nil ? "checkmark.seal.fill" : "sparkles")
                            .font(.system(size: 10))
                            .foregroundStyle(firstPendingReview != nil ? MelonTheme.diffAccent : MelonTheme.accentTeal)
                        Spacer()
                        Text(firstPendingReview?.relativePath ?? (state.currentDocument?.relativePath ?? "本地空间"))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(MelonTheme.mutedText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(MelonTheme.disciplineBg)
                            )
                    }

                    if let review = firstPendingReview, let entry = firstPendingEntry {
                        Text(review.current.title)
                            .font(.system(size: 15, weight: .bold, design: .serif))
                            .foregroundStyle(MelonTheme.titleInk)

                        HStack(alignment: .top, spacing: 8) {
                            Text("DIFF.")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(MelonTheme.mutedText)
                                .padding(.top, 2)
                            Text((entry.currentBlock ?? entry.baselineBlock)?.content ?? "")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(MelonTheme.accentGreenText)
                                .lineLimit(2)
                                .lineSpacing(3)
                        }

                        HStack(spacing: 7) {
                            Button("接受变更") {
                                state.acceptBlock(entry.blockID, in: review.relativePath)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(MelonTheme.accentTeal))

                            Button("还原") {
                                state.revertBlock(entry.blockID, in: review.relativePath)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(MelonTheme.secondaryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(MelonTheme.activePill))

                            Spacer()

                            Button {
                                state.selectDocument(
                                    relativePath: review.relativePath,
                                    recordHistory: true,
                                    focusBlockID: entry.blockID
                                )
                            } label: {
                                HStack(spacing: 3) {
                                    Text("打开文档审阅")
                                        .font(.system(size: 11.5, weight: .medium))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10))
                                }
                                .foregroundStyle(MelonTheme.accentTeal)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 2)
                    } else if let doc = state.currentDocument {
                        Text(doc.title)
                            .font(.system(size: 15, weight: .bold, design: .serif))
                            .foregroundStyle(MelonTheme.titleInk)

                        let summaryText = doc.blocks.first(where: { $0.kind == .summary })?.content
                            ?? doc.blocks.first?.content
                            ?? "本地 Markdown 目录即唯一事实源，支持 AI Agent 按块读写与人工 Diff 审阅。"

                        HStack(alignment: .top, spacing: 8) {
                            Text("NOTE.")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(MelonTheme.mutedText)
                                .padding(.top, 2)
                            Text(summaryText)
                                .font(.system(size: 12.5))
                                .foregroundStyle(MelonTheme.accentTeal)
                                .lineLimit(2)
                                .lineSpacing(3)
                        }

                        HStack {
                            Spacer()
                            Button {
                                state.openCurrentOrFirstDocument()
                            } label: {
                                HStack(spacing: 3) {
                                    Text("继续阅读")
                                        .font(.system(size: 11.5, weight: .medium))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10))
                                }
                                .foregroundStyle(MelonTheme.accentTeal)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(MelonTheme.cardBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(MelonTheme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.035), radius: 6, y: 2)
            )
        }
    }

    // MARK: - Compact Conversation Thread

    private func conversationSection(thread: AgentThread) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("CONVERSATION · \(thread.title)")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.1)
                    .foregroundStyle(MelonTheme.mutedText)
                    .lineLimit(1)
                Spacer()
                if state.isAgentRunning {
                    ProgressView().controlSize(.mini)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(thread.messages) { msg in
                    VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 4) {
                        Text(msg.text)
                            .font(.system(size: 12.5))
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .frame(maxWidth: msg.role == .user ? 520 : .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(msg.role == .user ? MelonTheme.activePill : MelonTheme.cardBg)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(MelonTheme.hairline, lineWidth: msg.role == .user ? 0 : 1)
                                    )
                            )

                        if !msg.references.isEmpty {
                            HStack(spacing: 7) {
                                ForEach(msg.references.prefix(3)) { ref in
                                    Button {
                                        state.selectDocument(
                                            relativePath: ref.relativePath,
                                            recordHistory: true,
                                            focusBlockID: ref.blockID
                                        )
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: ref.isPendingDiff ? "doc.badge.clock" : "doc.text")
                                                .font(.system(size: 11))
                                                .foregroundStyle(MelonTheme.accentTeal)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(ref.title)
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(MelonTheme.titleInk)
                                                    .lineLimit(1)
                                                Text(ref.snippet)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(MelonTheme.mutedText)
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 2)
                                            Image(systemName: "arrow.right")
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(MelonTheme.accentTeal)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(ref.isPendingDiff ? MelonTheme.diffTintBg : MelonTheme.cardBg)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                        .stroke(
                                                            ref.isPendingDiff ? MelonTheme.accentTeal.opacity(0.3) : MelonTheme.hairline,
                                                            lineWidth: 1
                                                        )
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
                    .id(msg.id)
                }
            }
        }
    }

    // MARK: - Compact Notebooks Grid (Colored Left Spine + Faint Serif Watermark)

    private var notebooksGridSection: some View {
        let items = notebookItems()
        let rows: [[(Int, NotebookCardItem)]] = stride(from: 0, to: items.count, by: 3).map { start in
            let end = min(start + 3, items.count)
            return (start..<end).map { ($0, items[$0]) }
        }

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Notebooks")
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundStyle(MelonTheme.titleInk)
                Spacer()
                Button {
                    state.openCurrentOrFirstDocument()
                } label: {
                    HStack(spacing: 3) {
                        Text("知识库")
                            .font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(MelonTheme.accentTeal)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 9) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.1.id) { idx, item in
                            notebookCard(idx: idx, item: item)
                        }
                        if row.count < 3 {
                            ForEach(0..<(3 - row.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
    }

    private func notebookCard(idx: Int, item: NotebookCardItem) -> some View {
        let spineColor = spineColorForIndex(idx)
        return Button {
            state.selectDocument(relativePath: item.targetPath, recordHistory: true)
        } label: {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(spineColor)
                    .frame(width: 3.5)

                ZStack(alignment: .trailing) {
                    Text(item.watermark)
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(spineColor.opacity(0.16))
                        .padding(.trailing, 10)

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(item.title)
                            .font(MelonTheme.cardTitleSerifFont)
                            .foregroundStyle(MelonTheme.titleInk)
                            .lineLimit(1)
                        Text(item.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(MelonTheme.mutedText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(MelonTheme.cardBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(MelonTheme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.025), radius: 4, y: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private struct NotebookCardItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let watermark: String
        let targetPath: String
    }

    private func notebookItems() -> [NotebookCardItem] {
        var result: [NotebookCardItem] = []
        for node in state.nodes {
            if node.isDirectory {
                let count = countMarkdownNodes(node.children ?? [])
                if let firstTarget = firstMarkdownTarget(in: node.children ?? []) {
                    result.append(NotebookCardItem(
                        id: node.relativePath,
                        title: node.name,
                        subtitle: "\(count) 篇文档 · 多级目录",
                        watermark: String(node.name.prefix(1)).uppercased(),
                        targetPath: firstTarget
                    ))
                }
            } else if node.isMarkdown {
                let clean = node.name.hasSuffix(".md") ? String(node.name.dropLast(3)) : node.name
                result.append(NotebookCardItem(
                    id: node.relativePath,
                    title: clean,
                    subtitle: node.pendingDiffCount > 0 ? "\(node.pendingDiffCount) 处待审阅" : "Markdown · BDM",
                    watermark: String(clean.prefix(1)).uppercased(),
                    targetPath: node.relativePath
                ))
            }
        }
        return Array(result.prefix(6))
    }

    private func countMarkdownNodes(_ list: [WorkspaceNode]) -> Int {
        var total = 0
        for item in list {
            if item.isDirectory {
                total += countMarkdownNodes(item.children ?? [])
            } else if item.isMarkdown {
                total += 1
            }
        }
        return total
    }

    private func firstMarkdownTarget(in list: [WorkspaceNode]) -> String? {
        for item in list {
            if !item.isDirectory && item.isMarkdown { return item.relativePath }
            if let children = item.children, let found = firstMarkdownTarget(in: children) { return found }
        }
        return nil
    }

    private func spineColorForIndex(_ index: Int) -> Color {
        let palette = [
            MelonTheme.spineTeal,
            MelonTheme.spineTerracotta,
            MelonTheme.spineAmber,
            MelonTheme.spineSlate
        ]
        return palette[index % palette.count]
    }
}
