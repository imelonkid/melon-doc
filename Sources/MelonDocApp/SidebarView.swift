import MelonDocCore
import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: brand header + right-aligned collapse toggle
            sidebarHeader

            // Compact Search
            compactSearchBar

            if !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResultsList
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 11) {
                        primaryNavSection
                        primaryCTAButton
                        recentThreadsSection
                        workspaceTreeSection
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
            }

            Divider().overlay(MelonTheme.hairline)
            bottomWorkspaceSwitcher
        }
        .frame(width: 228)
        .background(MelonTheme.sidebarBg)
        .onChange(of: state.isSearchFocused) { _, focused in
            if focused {
                searchFieldFocused = true
            }
        }
    }

    // MARK: - Brand Header + Collapse Toggle

    private var sidebarHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("MELON · DOC")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.4)
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(MelonTheme.mutedText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("收起侧边栏 (⌘\\)")
            }

            Text("Melon.")
                .font(MelonTheme.brandSerifFont)
                .foregroundStyle(MelonTheme.titleInk)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: - Compact Search Bar

    private var compactSearchBar: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MelonTheme.mutedText)
            TextField("搜索知识库…", text: $state.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(MelonTheme.bodyCharcoal)
                .focused($searchFieldFocused)
                .onChange(of: state.searchQuery) { _, _ in
                    state.performSearch()
                }
            if !state.searchQuery.isEmpty {
                Button {
                    state.searchQuery = ""
                    state.searchResults = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(MelonTheme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(MelonTheme.hairline, lineWidth: 1)
                )
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: - Primary Nav (Snap AI style with right-edge teal indicator)

    private var primaryNavSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            navRow(
                icon: "sparkles",
                title: "对话",
                isActive: state.mainPane == .chat,
                badge: nil
            ) {
                state.showChatPane()
            }

            navRow(
                icon: "books.vertical",
                title: "知识库",
                isActive: state.mainPane == .document,
                badge: nil
            ) {
                state.openCurrentOrFirstDocument()
            }

            navRow(
                icon: "clock.arrow.circlepath",
                title: "变更历史",
                isActive: false,
                badge: state.totalPendingCount > 0 ? "\(state.totalPendingCount)" : nil
            ) {
                state.activeModal = .changeHistory
            }

            navRow(
                icon: "link",
                title: "MCP 接入",
                isActive: false,
                badge: nil
            ) {
                state.activeModal = .mcpIntegration
            }
        }
    }

    private func navRow(
        icon: String,
        title: String,
        isActive: Bool,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? MelonTheme.accentTeal : MelonTheme.mutedText)
                    .frame(width: 15)
                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .regular, design: .serif))
                    .foregroundStyle(isActive ? MelonTheme.titleInk : MelonTheme.secondaryText)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(MelonTheme.accentTeal)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(MelonTheme.accentTealSoft))
                }
                if isActive {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(MelonTheme.accentTeal)
                        .frame(width: 2.5, height: 14)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isActive ? MelonTheme.activePill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Full-Width Deep Teal Pill CTA Button

    private var primaryCTAButton: some View {
        Button {
            state.startNewAgentThread()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .bold))
                Text("新建对话")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(MelonTheme.accentTeal)
                    .shadow(color: MelonTheme.accentTeal.opacity(0.22), radius: 4, y: 2)
            )
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    // MARK: - Recent Conversations

    private var recentThreadsSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("RECENT CHATS")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.1)
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
            }
            .padding(.horizontal, 4)

            ForEach(state.agentThreads.prefix(3)) { thread in
                let isSelected = state.mainPane == .chat && state.selectedThreadID == thread.id
                Button {
                    state.selectAgentThread(thread)
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isSelected ? MelonTheme.accentTeal : MelonTheme.mutedText.opacity(0.4))
                            .frame(width: 4.5, height: 4.5)
                        Text(thread.title)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? MelonTheme.titleInk : MelonTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(thread.relativeTimeLabel)
                            .font(.system(size: 10))
                            .foregroundStyle(MelonTheme.mutedText)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isSelected ? MelonTheme.activePill.opacity(0.7) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Compact 3-Level Workspace Directory Tree

    private var workspaceTreeSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("访问空间")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(0.8)
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button {
                    state.activeModal = .newNote
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 11))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                .buttonStyle(.plain)
                .help("新建文档 (⌘N)")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 1)

            if state.nodes.isEmpty {
                Text("当前空间暂无文档")
                    .font(.system(size: 11.5))
                    .foregroundStyle(MelonTheme.mutedText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            } else {
                ForEach(state.nodes) { node in
                    WorkspaceNodeRow(node: node, depth: 0, state: state)
                }
            }
        }
    }

    // MARK: - Search Results

    private var searchResultsList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 4) {
                Text("检索结果 (\(state.searchResults.count))")
                    .font(MelonTheme.eyebrowFont)
                    .foregroundStyle(MelonTheme.mutedText)
                    .padding(.horizontal, 6)
                    .padding(.top, 2)

                if state.searchResults.isEmpty {
                    Text("未找到匹配的文档或语义块")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MelonTheme.mutedText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                } else {
                    ForEach(state.searchResults) { match in
                        Button {
                            state.selectDocument(
                                relativePath: match.relativePath,
                                recordHistory: true,
                                focusBlockID: match.blockID
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(match.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(MelonTheme.bodyCharcoal)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(match.blockID)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(MelonTheme.accentTeal)
                                }
                                Text(match.snippet)
                                    .font(.system(size: 11))
                                    .foregroundStyle(MelonTheme.mutedText)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(MelonTheme.cardBg)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Bottom Workspace Switcher (Snap AI circular monogram footer)

    private var bottomWorkspaceSwitcher: some View {
        Button {
            state.openWorkspacePanel()
        } label: {
            HStack(spacing: 8) {
                Text(String(state.workspaceName.prefix(1)).uppercased())
                    .font(.system(size: 11.5, weight: .bold, design: .serif))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(MelonTheme.accentTeal))

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.workspaceName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MelonTheme.titleInk)
                        .lineLimit(1)
                    Text(state.totalPendingCount > 0 ? "\(state.totalPendingCount) 处待审阅" : "本地目录 · MCP 就绪")
                        .font(.system(size: 10))
                        .foregroundStyle(MelonTheme.mutedText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(MelonTheme.mutedText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("切换本地知识库文件夹 (⌘O)")
    }
}

private struct WorkspaceNodeRow: View {
    let node: WorkspaceNode
    let depth: Int
    @ObservedObject var state: AppState
    @State private var isExpanded: Bool = true

    private var isSelected: Bool {
        guard state.mainPane == .document else { return false }
        if node.isMarkdown {
            return state.selectedRelativePath == node.relativePath
        }
        if let attachment = state.selectedAttachmentURL {
            return attachment.lastPathComponent == node.name
        }
        return false
    }

    private var displayTitle: String {
        if node.isMarkdown && node.name.lowercased().hasSuffix(".md") {
            return String(node.name.dropLast(3))
        }
        return node.name
    }

    var body: some View {
        if node.isDirectory {
            VStack(alignment: .leading, spacing: 1) {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(MelonTheme.mutedText)
                            .frame(width: 10)
                        Image(systemName: isExpanded ? "folder.fill" : "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(MelonTheme.spineAmber)
                        Text(node.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if node.pendingDiffCount > 0 {
                            Circle()
                                .fill(MelonTheme.accentTeal)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.leading, CGFloat(4 + depth * 12))
                    .padding(.trailing, 6)
                    .padding(.vertical, 3.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded, let children = node.children {
                    ForEach(children) { child in
                        WorkspaceNodeRow(node: child, depth: depth + 1, state: state)
                    }
                }
            }
        } else {
            Button {
                state.selectNode(node)
            } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: node.isMarkdown ? "doc.text" : iconForAttachment(node.name))
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? MelonTheme.accentTeal : MelonTheme.mutedText)
                        .frame(width: 12)
                    Text(displayTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? MelonTheme.titleInk : MelonTheme.bodyCharcoal)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    if node.pendingDiffCount > 0 {
                        Circle()
                            .fill(MelonTheme.accentTeal)
                            .frame(width: 5, height: 5)
                            .help("\(node.pendingDiffCount) 处待审阅变更")
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(MelonTheme.accentTeal)
                            .frame(width: 2.5, height: 12)
                    }
                }
                .padding(.leading, CGFloat(12 + depth * 12))
                .padding(.trailing, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? MelonTheme.activePill : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func iconForAttachment(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".pdf") { return "doc.richtext" }
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".webp") {
            return "photo"
        }
        return "paperclip"
    }
}
