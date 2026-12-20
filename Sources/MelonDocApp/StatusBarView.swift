import SwiftUI

struct StatusBarView: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            // Left: Workspace Switcher
            Menu {
                if !state.recentWorkspaceURLs.isEmpty {
                    Section("最近打开的知识库") {
                        ForEach(state.recentWorkspaceURLs, id: \.path) { url in
                            Button {
                                state.openWorkspace(url: url)
                            } label: {
                                if url.path == state.workspaceURL?.path {
                                    Label(url.lastPathComponent, systemImage: "checkmark")
                                } else {
                                    Text(url.lastPathComponent)
                                }
                            }
                        }
                    }
                    Divider()
                }
                Button("打开本地文件夹… (⌘O)") {
                    state.openWorkspacePanel()
                }
                if state.workspaceURL != nil {
                    Button("在 Finder 中打开空间目录") {
                        if let url = state.workspaceURL {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 11))
                        .foregroundStyle(MelonTheme.secondaryText)
                    Text(state.workspaceName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                state.revealCurrentInFinder()
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(MelonTheme.mutedText)
            }
            .buttonStyle(.plain)
            .help("在 Finder 中显示当前文档")

            if let toast = state.toastMessage {
                Text(toast)
                    .font(.system(size: 11))
                    .foregroundStyle(MelonTheme.tagSage)
                    .transition(.opacity)
            }

            Spacer()

            // Right: Theme switcher, MCP status dot, word count, Source ⌘E toggle
            Menu {
                ForEach(BDMThemeID.allCases) { id in
                    Button {
                        state.setTheme(id)
                    } label: {
                        if state.themeID == id {
                            Label(id.displayName, systemImage: "checkmark")
                        } else {
                            Text(id.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4.5) {
                    Circle()
                        .fill(state.themeID.swatchColor)
                        .frame(width: 7, height: 7)
                    Text(state.themeID.displayName)
                        .font(MelonTheme.statusFont)
                        .foregroundStyle(MelonTheme.secondaryText)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("切换渲染主题（暖纸浅绿 / 经典暖白 / 深邃夜墨）")

            Button {
                state.activeModal = .mcpIntegration
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(MelonTheme.tagSage)
                        .frame(width: 6.5, height: 6.5)
                    Text("MCP 已就绪")
                        .font(MelonTheme.statusFont)
                        .foregroundStyle(MelonTheme.secondaryText)
                }
            }
            .buttonStyle(.plain)
            .help("查看本地 MCP / CLI 接入配置")

            if let doc = state.currentDocument {
                Text("字 \(doc.wordCount)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(MelonTheme.mutedText)
                    .help("字符数：\(doc.characterCount) · 语义块：\(doc.blocks.count)")
            }

            Button {
                state.toggleSourceMode()
            } label: {
                HStack(spacing: 4) {
                    Text(state.isSourceMode ? "阅读" : "源码")
                        .font(.system(size: 11.5, weight: state.isSourceMode ? .semibold : .regular))
                    Text("⌘E")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(state.isSourceMode ? Color.white.opacity(0.85) : MelonTheme.mutedText)
                }
                .foregroundStyle(state.isSourceMode ? Color.white : MelonTheme.secondaryText)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(state.isSourceMode ? MelonTheme.tagSage : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .help("切换 BDM 源码模式 (⌘E)")
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(MelonTheme.statusBarBg)
    }
}
