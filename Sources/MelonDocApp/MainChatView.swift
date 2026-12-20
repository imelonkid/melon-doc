import AppKit
import MelonDocCore
import SwiftUI

/// True Standard Top-Middle-Bottom AI Chat Workspace matching the redesigned mockup,
/// backed by persistent `ChatStore` sessions, OpenAI-compatible SSE streaming, and local BDM v2.0 maintenance.
struct MainChatView: View {
    @ObservedObject var state: AppState
    @Environment(\.bdmTheme) private var theme

    @State private var rolePromptDraft: String = ""
    @State private var newTopicTitleDraft: String = ""
    @State private var isAddingTopic: Bool = false

    private var needsTrafficLightLeadingInset: Bool {
        !state.isSidebarVisible && !state.isSecondaryVisible
    }

    var body: some View {
        HStack(spacing: 0) {
            // Center Standard Top-Middle-Bottom Chat Stage
            VStack(spacing: 0) {
                chatTopHeader
                Divider().overlay(theme.hairline)

                // Middle Scrolling Message Stream
                chatMessageStream

                // Bottom Fixed Multi-Line Composer
                bottomComposer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.paperBg)

            // Collapsible Right Context Rail (~224pt)
            if state.isChatContextRailVisible {
                Divider().overlay(theme.hairline)
                rightContextRail
                    .transition(.move(edge: .trailing))
            }
        }
        .background(theme.paperBg)
        .onAppear {
            rolePromptDraft = state.activeChatSession?.rolePrompt ?? ""
        }
        .onChange(of: state.selectedSessionID) { _, _ in
            rolePromptDraft = state.activeChatSession?.rolePrompt ?? ""
        }
    }

    // MARK: - Top Header

    private var chatTopHeader: some View {
        HStack(spacing: 10) {
            if !state.isSidebarVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("展开主导航栏 (⌘\\)")
            }

            if !state.isSecondaryVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSecondaryVisible = true
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 24)
                }
                .buttonStyle(.plain)
                .help("展开会话列表")
            }

            // Soft-green Spark Avatar
            ZStack {
                Circle()
                    .fill(theme.accentSoft)
                    .frame(width: 28, height: 28)
                Image(systemName: "sparkles")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accentText)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 7) {
                    Text(state.activeChatSession?.title ?? "知识库维护助手")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .lineLimit(1)

                    Button {
                        state.activeModal = .aiModelSettings
                    } label: {
                        Text(state.aiSettings.displayBadge)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(theme.accentSoft)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("配置 OpenAI 兼容模型或本地 CLI Agent")
                }

                Text("已挂载本地知识库 · \(state.allMarkdownPaths.count) 篇文档")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.mutedText)
            }

            Spacer()

            // Right utility icons: Context Rail Toggle + AI Model Settings Gear
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isChatContextRailVisible.toggle()
                }
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 13.5))
                    .foregroundStyle(state.isChatContextRailVisible ? theme.accentText : theme.secondaryText)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("切换右侧上下文栏")

            Button {
                state.activeModal = .aiModelSettings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("AI 模型与流式接口设置")
        }
        .padding(.leading, needsTrafficLightLeadingInset ? 78 : 16)
        .padding(.trailing, 14)
        .frame(height: 50)
        .background(theme.paperBg)
    }

    // MARK: - Middle Scrolling Message Stream

    private var chatMessageStream: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                let messages = state.activeChatSession?.messages ?? []
                VStack(alignment: .leading, spacing: 18) {
                    if messages.isEmpty {
                        emptyChatPrompt
                    } else {
                        ForEach(messages) { msg in
                            chatBubbleRow(msg)
                                .id(msg.id)
                        }
                    }

                    if state.isAgentRunning && (messages.last?.role != .assistant || (messages.last?.content.isEmpty ?? true)) {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在思考与检索知识库…")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.mutedText)
                        }
                        .padding(.leading, 38)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: state.activeChatSession?.messages.count) { _, _ in
                if let lastID = state.activeChatSession?.messages.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    private var emptyChatPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("开始与本地知识库对话")
                .font(.system(size: 17, weight: .semibold, design: .serif))
                .foregroundStyle(theme.titleInk)
            Text("可直接提问检索 FTS5 索引，下达 BDM v2.0 块级更新指令，或点击右上角 ⚙️ 接入 OpenAI 兼容流式大模型。")
                .font(.system(size: 12.5))
                .foregroundStyle(theme.mutedText)
                .lineSpacing(4)

            HStack(spacing: 8) {
                starterChip("帮我检查架构决策记录，更新 ADR-002 结论")
                starterChip("检索布鲁姆 2 西格玛效应核心结论")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                )
        )
    }

    private func starterChip(_ text: String) -> some View {
        Button {
            state.agentInputText = text
            state.sendPersistentChatMessage()
        } label: {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.accentText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.accentSoft)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Message Bubbles (User Right / Assistant Left + Inline Diff Cards)

    @ViewBuilder
    private func chatBubbleRow(_ msg: ChatMessage) -> some View {
        if msg.role == .user {
            HStack(alignment: .top, spacing: 10) {
                Spacer(minLength: 60)

                Text(msg.content)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.bodyInk)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.accentSoft)
                    )

                ZStack {
                    Circle()
                        .fill(theme.activePill)
                        .frame(width: 28, height: 28)
                    Image(systemName: "person.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                }
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentSoft)
                        .frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                }
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 5) {
                    Text(formatTimestamp(msg.timestamp))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.mutedText)

                    VStack(alignment: .leading, spacing: 10) {
                        ChatMarkdownContentView(markdown: msg.content)

                        // Inline Pale-Pink Pending Block Diff Cards
                        ForEach(msg.diffRefs) { ref in
                            inlineDiffReviewCard(ref: ref)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(theme.cardBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(theme.hairline, lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.025), radius: 5, y: 1.5)
                    )
                }
            }
        }
    }

    private func inlineDiffReviewCard(ref: ChatBlockDiffRef) -> some View {
        let isPending = state.allPendingReviews.contains { review in
            review.relativePath == ref.relativePath
                && review.pendingEntries.contains(where: { $0.blockID == ref.blockID })
        }

        return HStack(spacing: 0) {
            Rectangle()
                .fill(isPending ? theme.diffAccent : theme.accent)
                .frame(width: 3)

            HStack(spacing: 8) {
                Text("\(isPending ? "待审阅" : "已同步") · \(ref.relativePath) · @\(ref.blockID)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(isPending ? theme.reviewBadgeText : theme.accentText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                Button("查看文档") {
                    state.selectDocument(
                        relativePath: ref.relativePath,
                        recordHistory: true,
                        focusBlockID: ref.blockID
                    )
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(theme.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                )

                if isPending {
                    Button("接受") {
                        state.acceptBlock(ref.blockID, in: ref.relativePath)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(theme.accent)
                    )

                    Button("还原") {
                        state.revertBlock(ref.blockID, in: ref.relativePath)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(theme.activePill)
                    )
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isPending ? theme.diffTintBg : theme.accentSoft.opacity(0.6))
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    // MARK: - Bottom Fixed Multi-Line Composer

    private var bottomComposer: some View {
        let mounted = state.activeChatSession?.mountedDocs ?? []

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // Top Mini-Toolbar
                HStack(spacing: 7) {
                    Button {
                        state.activeModal = .aiModelSettings
                    } label: {
                        Image(systemName: "cpu")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("模型配置")

                    // Mounted document chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(mounted, id: \.self) { docPath in
                                HStack(spacing: 4) {
                                    Text("@\((docPath as NSString).lastPathComponent)")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(theme.accentText)
                                    Button {
                                        state.unmountDocumentInActiveChat(docPath)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(theme.accentText.opacity(0.75))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(theme.accentSoft)
                                )
                            }

                            Menu {
                                ForEach(state.allMarkdownPaths, id: \.self) { path in
                                    Button(path) {
                                        state.mountDocumentInActiveChat(path)
                                    }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "at")
                                        .font(.system(size: 10.5, weight: .medium))
                                    Text("引用文档")
                                        .font(.system(size: 11))
                                }
                                .foregroundStyle(theme.mutedText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }

                    Spacer()

                    Button {
                        state.clearCurrentChatMessages()
                    } label: {
                        Image(systemName: "eraser")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.mutedText)
                    }
                    .buttonStyle(.plain)
                    .help("清空当前对话消息")
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 6)

                Divider().overlay(theme.hairline.opacity(0.7))

                // Multi-line AppKit NSTextView Composer (`Enter` sends, `⇧Enter` newline)
                ChatComposerEditor(
                    text: $state.agentInputText,
                    placeholder: "输入消息，使用 @ 引用知识库文档…",
                    theme: theme,
                    onSubmit: {
                        if !state.isAgentRunning {
                            state.sendPersistentChatMessage()
                        }
                    }
                )
                .frame(minHeight: 46, maxHeight: 96)
                .padding(.horizontal, 10)
                .padding(.top, 6)

                // Bottom Footer: Shortcut hint + Send/Stop button
                HStack(spacing: 10) {
                    Spacer()
                    Text("Enter 发送 · ⇧Enter 换行")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.mutedText)

                    if state.isAgentRunning {
                        Button("停止") {
                            state.stopStreamingChat()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(theme.deletedAccent)
                        )
                    } else {
                        Button("发送") {
                            state.sendPersistentChatMessage()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(theme.accent)
                        )
                        .disabled(state.agentInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(state.agentInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1.0)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(theme.inputBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.035), radius: 6, y: 2)
            )
            .frame(maxWidth: 780)
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(theme.paperBg)
    }

    // MARK: - Collapsible Right Context Rail (~224pt)

    private var rightContextRail: some View {
        let session = state.activeChatSession

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // 1. Role Prompt
                VStack(alignment: .leading, spacing: 6) {
                    Text("角色设定 (Role Prompt)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)

                    TextEditor(text: $rolePromptDraft)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryText)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 68, maxHeight: 110)
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(theme.cardBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(theme.hairline, lineWidth: 1)
                                )
                        )
                        .onChange(of: rolePromptDraft) { _, newValue in
                            if newValue != state.activeChatSession?.rolePrompt {
                                state.updateActiveRolePrompt(newValue)
                            }
                        }
                }

                // 2. Mounted Context Docs
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("挂载上下文")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.titleInk)
                        Spacer()
                        Menu {
                            ForEach(state.allMarkdownPaths, id: \.self) { path in
                                Button(path) {
                                    state.mountDocumentInActiveChat(path)
                                }
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.accentText)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    let mounted = session?.mountedDocs ?? []
                    if mounted.isEmpty {
                        Text("点击 + 挂载知识库文档")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.mutedText)
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(mounted, id: \.self) { path in
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.mutedText)
                                    Button {
                                        state.selectDocument(relativePath: path, recordHistory: true)
                                    } label: {
                                        Text((path as NSString).lastPathComponent)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(theme.bodyInk)
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Button {
                                        state.unmountDocumentInActiveChat(path)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9))
                                            .foregroundStyle(theme.mutedText)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(theme.cardBg)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(theme.hairline, lineWidth: 1)
                                        )
                                )
                            }
                        }
                    }
                }

                // 3. Topics List
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("话题列表")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.titleInk)
                        Spacer()
                        Button {
                            isAddingTopic.toggle()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.accentText)
                        }
                        .buttonStyle(.plain)
                        .help("将当前消息存为话题快照")
                    }

                    if isAddingTopic {
                        HStack(spacing: 4) {
                            TextField("话题名称…", text: $newTopicTitleDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                            Button("保存") {
                                state.saveCurrentMessagesAsTopic(title: newTopicTitleDraft)
                                newTopicTitleDraft = ""
                                isAddingTopic = false
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    let topics = session?.topics ?? []
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(topics) { topic in
                            Button {
                                state.switchToTopic(topic)
                            } label: {
                                HStack {
                                    Text(topic.title)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.bodyInk)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(topic.messages.count)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(theme.mutedText)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(topic.id == topics.first?.id ? theme.activePill : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 16)
        }
        .frame(width: 224)
        .background(theme.sidebarBg.opacity(0.55))
    }

    private func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

// MARK: - Rich Markdown Renderer for Chat Assistant Bubbles (with Copyable Code Blocks)

private struct ChatMarkdownContentView: View {
    let markdown: String
    @Environment(\.bdmTheme) private var theme

    private enum Segment {
        case text(String)
        case code(lang: String, content: String)
    }

    var body: some View {
        let segments = parseSegments(markdown)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                switch seg {
                case .text(let block):
                    let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, rawLine in
                            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                            if trimmed.isEmpty {
                                EmptyView()
                            } else {
                                Text(renderChatInlineMarkdown(trimmed, theme: theme))
                                    .font(.system(size: 13))
                                    .foregroundStyle(theme.bodyInk)
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                case .code(_, let code):
                    ChatCodeBlockCard(code: code)
                }
            }
        }
    }

    private func parseSegments(_ raw: String) -> [Segment] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var segments: [Segment] = []
        var textBuf: [String] = []
        var i = 0

        func flushText() {
            let joined = textBuf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                segments.append(.text(joined))
            }
            textBuf.removeAll()
        }

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flushText()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }
                segments.append(.code(lang: lang, content: codeLines.joined(separator: "\n")))
                continue
            }
            textBuf.append(lines[i])
            i += 1
        }
        flushText()
        return segments
    }
}

private struct ChatCodeBlockCard: View {
    let code: String
    @Environment(\.bdmTheme) private var theme
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.bodyInk)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .padding(.trailing, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(theme.disciplineBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
            )

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5))
                    .foregroundStyle(copied ? theme.accentText : theme.mutedText)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .help("复制代码")
        }
    }
}

private func renderChatInlineMarkdown(_ raw: String, theme: BDMTheme) -> AttributedString {
    var attributed: AttributedString
    if let parsed = try? AttributedString(
        markdown: raw,
        options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    ) {
        attributed = parsed
    } else {
        attributed = AttributedString(raw)
    }
    for run in attributed.runs {
        if run.inlinePresentationIntent?.contains(.code) == true {
            attributed[run.range].font = .system(size: 12, design: .monospaced)
            attributed[run.range].backgroundColor = theme.inlineCodeBg
            attributed[run.range].foregroundColor = theme.bodyInk
        }
    }
    return attributed
}
