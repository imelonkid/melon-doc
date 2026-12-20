import MelonDocCore
import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            sidebarTopControls

            if !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResultsList
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        conversationsSection
                        workspaceTreeSection
                        moreSection
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(width: 256)
        .background(MelonTheme.sidebarBg)
        .onChange(of: state.isSearchFocused) { _, focused in
            if focused {
                searchFieldFocused = true
            }
        }
    }

    // MARK: - Top Controls (Search + New Note)

    private var sidebarTopControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(MelonTheme.mutedText)
                    TextField("搜索知识库 (FTS5)…", text: $state.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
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
                                .font(.system(size: 12))
                                .foregroundStyle(MelonTheme.mutedText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.65))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(MelonTheme.hairline, lineWidth: 1)
                        )
                )

                Button {
                    state.activeModal = .newNote
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(MelonTheme.titleInk)
                        )
                }
                .buttonStyle(.plain)
                .help("新建 BDM 文档 (⌘N)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Search Results

    private var searchResultsList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("检索结果 (\(state.searchResults.count))")
                        .font(MelonTheme.sidebarSectionFont)
                        .foregroundStyle(MelonTheme.mutedText)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)

                if state.searchResults.isEmpty {
                    Text("未找到匹配的文档或语义块")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MelonTheme.mutedText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 12)
                } else {
                    ForEach(state.searchResults) { match in
                        Button {
                            state.selectDocument(
                                relativePath: match.relativePath,
                                recordHistory: true,
                                focusBlockID: match.blockID
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(match.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(MelonTheme.bodyCharcoal)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("<\(match.tag)>")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(MelonTheme.tagSage)
                                }
                                Text(match.snippet)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(MelonTheme.mutedText)
                                    .lineLimit(2)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        state.selectedRelativePath == match.relativePath
                                            ? MelonTheme.activePill
                                            : Color.clear
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Section: 对话

    private var conversationsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("对话")
                    .font(MelonTheme.sidebarSectionFont)
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button {
                    state.startNewAgentThread()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MelonTheme.mutedText)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("新建 Agent 维护对话")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 2)

            ForEach(state.agentThreads.prefix(4)) { thread in
                let isSelected = state.isAgentPanelVisible && state.selectedThreadID == thread.id
                Button {
                    state.selectAgentThread(thread)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MelonTheme.agentAccent)
                            .frame(width: 16)
                        Text(thread.title)
                            .font(MelonTheme.sidebarItemFont)
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(thread.relativeTimeLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(MelonTheme.mutedText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? MelonTheme.activePill : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Section: 访问空间

    private var workspaceTreeSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("访问空间")
                    .font(MelonTheme.sidebarSectionFont)
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button {
                    state.openWorkspacePanel()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                .buttonStyle(.plain)
                .help("打开其他本地知识库目录 (⌘O)")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 2)

            // Active workspace header row
            HStack(spacing: 7) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(MelonTheme.secondaryText)
                Text(state.workspaceName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                    .lineLimit(1)
                Spacer()
                if state.totalPendingCount > 0 {
                    Circle()
                        .fill(MelonTheme.tagSage)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)

            if state.nodes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前空间暂无文档")
                        .font(.system(size: 12))
                        .foregroundStyle(MelonTheme.mutedText)
                    Button("新建第一篇文档") {
                        state.activeModal = .newNote
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            } else {
                ForEach(state.nodes) { node in
                    WorkspaceNodeRow(node: node, depth: 0, state: state)
                }
            }
        }
    }

    // MARK: - Section: 更多

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("更多")
                .font(MelonTheme.sidebarSectionFont)
                .foregroundStyle(MelonTheme.mutedText)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)

            sidebarActionRow(
                icon: "link",
                title: "MCP / CLI 接入",
                badge: nil
            ) {
                state.activeModal = .mcpIntegration
            }

            sidebarActionRow(
                icon: "clock.arrow.circlepath",
                title: "变更历史",
                badge: state.totalPendingCount > 0 ? "\(state.totalPendingCount)" : nil
            ) {
                state.activeModal = .changeHistory
            }
        }
    }

    private func sidebarActionRow(
        icon: String,
        title: String,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .frame(width: 16)
                Text(title)
                    .font(MelonTheme.sidebarItemFont)
                    .foregroundStyle(MelonTheme.bodyCharcoal)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(MelonTheme.tagSage)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(MelonTheme.tagSage.opacity(0.13))
                        )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct WorkspaceNodeRow: View {
    let node: WorkspaceNode
    let depth: Int
    @ObservedObject var state: AppState
    @State private var isExpanded: Bool = true
    @State private var isHovered: Bool = false

    private var isSelected: Bool {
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
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(MelonTheme.mutedText)
                            .frame(width: 10)
                        Image(systemName: "folder")
                            .font(.system(size: 12.5))
                            .foregroundStyle(MelonTheme.secondaryText)
                        Text(node.name)
                            .font(MelonTheme.sidebarItemFont)
                            .foregroundStyle(MelonTheme.bodyCharcoal)
                            .lineLimit(1)
                        Spacer()
                        if node.pendingDiffCount > 0 {
                            Circle()
                                .fill(MelonTheme.tagSage)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.leading, CGFloat(8 + depth * 14))
                    .padding(.trailing, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHovered ? MelonTheme.hoverPill : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }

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
                HStack(spacing: 7) {
                    Image(systemName: node.isMarkdown ? "doc.text" : iconForAttachment(node.name))
                        .font(.system(size: 12.5))
                        .foregroundStyle(isSelected ? MelonTheme.titleInk : MelonTheme.secondaryText)
                        .frame(width: 15)
                    Text(displayTitle)
                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? MelonTheme.titleInk : MelonTheme.bodyCharcoal)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    if node.pendingDiffCount > 0 {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(MelonTheme.tagSage)
                                .frame(width: 6, height: 6)
                        }
                        .help("\(node.pendingDiffCount) 处待审阅变更")
                    }
                }
                .padding(.leading, CGFloat(10 + depth * 14))
                .padding(.trailing, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isSelected
                                ? MelonTheme.activePill
                                : (isHovered ? MelonTheme.hoverPill : Color.clear)
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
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
