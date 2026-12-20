import MelonDocCore
import SwiftUI

// MARK: - Column 1: Primary Navigation & Level-1 Directories (Integrated Traffic-Light Chrome)

struct SidebarView: View {
    @ObservedObject var state: AppState
    @Environment(\.bdmTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            // Top 36pt Traffic-Light Row: native macOS red/yellow/green traffic lights sit on the left,
            // aligned on the exact same horizontal row as the right-aligned sidebar collapse button!
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.mutedText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("收起主导航栏 (⌘\\)")
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(theme.sidebarBg)

            // Fixed Brand Lockup below traffic lights (never scrolls or overlaps)
            VStack(alignment: .leading, spacing: 2) {
                Text("MELON · DOC")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.3)
                    .foregroundStyle(theme.mutedText)
                Text("Melon.")
                    .font(MelonTheme.brandSerifFont)
                    .foregroundStyle(theme.titleInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 10)
            .background(theme.sidebarBg)

            // Scrollable Primary Nav + Level-1 Folders
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    primaryNavSection
                    primaryCTAButton
                    level1FoldersSection
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }

            Divider().overlay(theme.hairline)
            bottomWorkspaceSwitcher
        }
        .frame(width: 188)
        .background(theme.sidebarBg)
    }

    private var primaryNavSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            navRow(
                icon: "bubble.left",
                title: "对话",
                isActive: state.mainPane == .chat,
                badge: nil
            ) {
                state.showChatPane()
                state.isSecondaryVisible = true
            }

            navRow(
                icon: "books.vertical",
                title: "全部文档",
                isActive: state.mainPane == .document && state.secondaryScope == .allDocuments,
                badge: nil
            ) {
                state.selectLevel1Scope(.allDocuments)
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

    private var primaryCTAButton: some View {
        Button {
            state.createNewChatSession()
            state.isSecondaryVisible = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                Text("新建对话")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .background(
                Capsule()
                    .fill(theme.accent)
                    .shadow(color: theme.accent.opacity(0.22), radius: 3, y: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var level1FoldersSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("访问空间")
                    .font(MelonTheme.eyebrowFont)
                    .tracking(0.8)
                    .foregroundStyle(theme.mutedText)
                Spacer()
                Button {
                    state.openWorkspacePanel()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.mutedText)
                }
                .buttonStyle(.plain)
                .help("切换本地知识库目录 (⌘O)")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)

            level1Row(
                icon: "doc.text",
                title: "根目录",
                isActive: state.mainPane == .document && state.secondaryScope == .rootDocuments,
                hasPending: state.rootFiles.contains { $0.pendingDiffCount > 0 }
            ) {
                state.selectLevel1Scope(.rootDocuments)
            }

            ForEach(state.level1Folders) { folder in
                let isSelected = state.mainPane == .document && state.secondaryScope == .folder(folder.relativePath)
                level1Row(
                    icon: isSelected ? "folder.fill" : "folder",
                    title: folder.name,
                    isActive: isSelected,
                    hasPending: folder.pendingDiffCount > 0
                ) {
                    state.selectLevel1Scope(.folder(folder.relativePath))
                }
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
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? theme.accent : theme.mutedText)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? theme.titleInk : theme.secondaryText)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.reviewBadgeText)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.reviewBadgeBg))
                }
                if isActive {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(theme.accent)
                        .frame(width: 2.5, height: 13)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? theme.activePill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func level1Row(
        icon: String,
        title: String,
        isActive: Bool,
        hasPending: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6.5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(isActive ? theme.accent : theme.spinePalette[2])
                    .frame(width: 13)
                Text(title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? theme.titleInk : theme.bodyInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if hasPending {
                    Circle()
                        .fill(theme.diffAccent)
                        .frame(width: 5, height: 5)
                }
                if isActive {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(theme.accent)
                        .frame(width: 2.5, height: 12)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? theme.activePill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bottomWorkspaceSwitcher: some View {
        Button {
            state.openWorkspacePanel()
        } label: {
            HStack(spacing: 7) {
                Text(String(state.workspaceName.prefix(1)).uppercased())
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .foregroundStyle(Color.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(theme.accent))

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.workspaceName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .lineLimit(1)
                    Text(state.totalPendingCount > 0 ? "\(state.totalPendingCount) 处待审阅" : "本地目录 · MCP")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.mutedText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(theme.mutedText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("切换本地知识库文件夹 (⌘O)")
    }
}

// MARK: - Column 2: Persistent Conversation List (in Chat Mode) or Max-2-Level Subfolders & Docs

struct SecondaryListView: View {
    @ObservedObject var state: AppState
    @Environment(\.bdmTheme) private var theme
    @FocusState private var searchFieldFocused: Bool

    @State private var renamingSessionID: UUID?
    @State private var renameDraft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            secondaryHeader
            compactSearchBar
            Divider().overlay(theme.hairline.opacity(0.6))

            if state.mainPane == .chat {
                persistentChatSessionsList
            } else if !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResultsList
            } else {
                scopedDocumentsList
            }
        }
        .frame(width: 218)
        .background(theme.sidebarBg.opacity(0.65))
        .onChange(of: state.isSearchFocused) { _, focused in
            if focused {
                searchFieldFocused = true
            }
        }
    }

    private var secondaryHeader: some View {
        HStack(spacing: 6) {
            if !state.isSidebarVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("展开主导航栏 (⌘\\)")
            }

            Text(state.mainPane == .chat ? "对话" : state.secondaryHeaderTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.titleInk)
                .lineLimit(1)

            Spacer()

            Button {
                if state.mainPane == .chat {
                    state.createNewChatSession()
                } else {
                    state.activeModal = .newNote
                }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(state.mainPane == .chat ? "新建对话" : "新建文档 (⌘N)")
        }
        .padding(.leading, state.isSidebarVisible ? 12 : 76)
        .padding(.trailing, 10)
        .frame(height: 44)
    }

    private var compactSearchBar: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.mutedText)

            if state.mainPane == .chat {
                TextField("搜索会话…", text: $state.chatSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.bodyInk)
                if !state.chatSearchQuery.isEmpty {
                    Button {
                        state.chatSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.mutedText)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                TextField("检索 FTS5…", text: $state.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.bodyInk)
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
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.mutedText)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(theme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                )
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    // MARK: - Persistent Chat Sessions List

    private var persistentChatSessionsList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                let sessions = state.filteredChatSessions
                if sessions.isEmpty {
                    Text("暂无匹配的对话会话")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedText)
                        .padding(10)
                } else {
                    ForEach(sessions) { session in
                        let isSelected = (state.activeChatSession?.id == session.id)
                        if renamingSessionID == session.id {
                            HStack(spacing: 4) {
                                TextField("会话标题", text: $renameDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                                    .onSubmit {
                                        state.renameChatSession(id: session.id, newTitle: renameDraft)
                                        renamingSessionID = nil
                                    }
                                Button("好") {
                                    state.renameChatSession(id: session.id, newTitle: renameDraft)
                                    renamingSessionID = nil
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                        } else {
                            Button {
                                state.selectChatSession(session)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(session.title)
                                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(isSelected ? theme.titleInk : theme.bodyInk)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(formatSessionTime(session.updatedAt))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(theme.mutedText)
                                    }

                                    Text(session.lastMessagePreview.isEmpty ? "空白对话" : session.lastMessagePreview)
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.mutedText)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? theme.activePill : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("重命名") {
                                    renameDraft = session.title
                                    renamingSessionID = session.id
                                }
                                Divider()
                                Button("删除会话", role: .destructive) {
                                    state.deleteChatSession(id: session.id)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    private func formatSessionTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return f.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天"
        }
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        return f.string(from: date)
    }

    // MARK: - Scoped Documents List (Max 2 Levels)

    private var scopedDocumentsList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                let items = state.scopedSecondaryNodes
                if items.isEmpty {
                    Text("该目录下暂无文档")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedText)
                        .padding(10)
                } else {
                    ForEach(items) { node in
                        SecondaryNodeRow(node: node, depth: 0, state: state)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    private var searchResultsList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 4) {
                Text("检索结果 (\(state.searchResults.count))")
                    .font(MelonTheme.eyebrowFont)
                    .foregroundStyle(theme.mutedText)
                    .padding(.horizontal, 4)
                    .padding(.top, 4)

                if state.searchResults.isEmpty {
                    Text("未找到匹配的文档或语义块")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedText)
                        .padding(6)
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
                                        .foregroundStyle(theme.bodyInk)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(match.blockID)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(theme.accentText)
                                }
                                Text(match.snippet)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(theme.mutedText)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(theme.cardBg)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
    }
}

private struct SecondaryNodeRow: View {
    let node: WorkspaceNode
    let depth: Int
    @ObservedObject var state: AppState
    @Environment(\.bdmTheme) private var theme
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
            VStack(alignment: .leading, spacing: 1.5) {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(theme.mutedText)
                            .frame(width: 10)
                        Image(systemName: isExpanded ? "folder.fill" : "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.spinePalette[2])
                        Text(node.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.bodyInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if node.pendingDiffCount > 0 {
                            Circle()
                                .fill(theme.diffAccent)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.leading, CGFloat(4 + depth * 11))
                    .padding(.trailing, 6)
                    .padding(.vertical, 3.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded, let children = node.children {
                    ForEach(children) { child in
                        SecondaryNodeRow(node: child, depth: depth + 1, state: state)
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
                        .foregroundStyle(isSelected ? theme.accent : theme.mutedText)
                        .frame(width: 12)
                    Text(displayTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? theme.titleInk : theme.bodyInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    if node.pendingDiffCount > 0 {
                        Circle()
                            .fill(theme.diffAccent)
                            .frame(width: 5, height: 5)
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(theme.accent)
                            .frame(width: 2.5, height: 12)
                    }
                }
                .padding(.leading, CGFloat(10 + depth * 11))
                .padding(.trailing, 6)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? theme.activePill : Color.clear)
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
