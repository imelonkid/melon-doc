import AppKit
import MelonDocCore
import SwiftUI

// MARK: - MCP / CLI Integration Sheet

struct MCPIntegrationSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var copiedConfig = false
    @State private var copiedCLI = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("MCP / CLI 接入")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(MelonTheme.titleInk)
                    Text("将以下配置添加到 Antigravity、Claude Code 或 Cursor，即可对当前知识库执行块级原子读写。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("MCP JSON 配置片段（stdio）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                    Spacer()
                    Button {
                        copyToPasteboard(state.mcpConfigJSON)
                        copiedConfig = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copiedConfig = false }
                    } label: {
                        Label(copiedConfig ? "已复制" : "一键复制 JSON", systemImage: copiedConfig ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MelonTheme.tagSage)
                    .controlSize(.small)
                }

                ScrollView {
                    Text(state.mcpConfigJSON)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(height: 150)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(MelonTheme.disciplineBg)
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("本地 CLI 路径与常用命令")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                    Spacer()
                    Button {
                        copyToPasteboard(cliExampleSnippet)
                        copiedCLI = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copiedCLI = false }
                    } label: {
                        Label(copiedCLI ? "已复制" : "复制命令", systemImage: copiedCLI ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text(cliExampleSnippet)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(MelonTheme.secondaryText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(MelonTheme.disciplineBg)
                    )
            }
        }
        .padding(22)
        .frame(width: 580)
        .background(MelonTheme.paperBg)
    }

    private var cliExampleSnippet: String {
        let space = state.workspaceURL?.path ?? "."
        let cli = state.detectedCLIPath
        return """
        \(cli) list --workspace "\(space)"
        \(cli) read-blocks 架构决策记录.md --workspace "\(space)"
        \(cli) update-block 架构决策记录.md --block decision#0 --content "结论: 更新内容" --workspace "\(space)"
        \(cli) mcp --workspace "\(space)"
        """
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Change History / Pending Diffs Sheet

struct ChangeHistorySheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("变更历史与待审阅队列")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(MelonTheme.titleInk)
                    Text("列出整个工作区中尚未确认的 Agent 块级变更（共 \(state.totalPendingCount) 处）。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if state.allPendingReviews.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(MelonTheme.tagSage)
                    Text("当前工作区所有语义块均已审阅同步")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(MelonTheme.bodyCharcoal)
                    Text("当外部 CLI / MCP Agent 或内置助手更新块时，变更会自动汇总于此。")
                        .font(.system(size: 12))
                        .foregroundStyle(MelonTheme.mutedText)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(state.allPendingReviews) { review in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Button {
                                        state.selectDocument(relativePath: review.relativePath, recordHistory: true)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "doc.text")
                                                .foregroundStyle(MelonTheme.tagSage)
                                            Text(review.relativePath)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(MelonTheme.titleInk)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button("全部接受") {
                                        state.acceptAllPending(in: review.relativePath)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(MelonTheme.tagSage)
                                    .controlSize(.mini)

                                    Button("全部还原") {
                                        state.revertAllPending(in: review.relativePath)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }

                                ForEach(review.pendingEntries) { entry in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("<\(entry.tag)>")
                                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                                            .foregroundStyle(MelonTheme.tagSage)
                                            .frame(width: 110, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("\(entry.blockID) · \(statusText(entry.status))")
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(MelonTheme.keyAmber)
                                            Text((entry.currentBlock ?? entry.baselineBlock)?.content ?? "")
                                                .font(.system(size: 12))
                                                .foregroundStyle(MelonTheme.secondaryText)
                                                .lineLimit(2)
                                        }

                                        Spacer()

                                        Button("接受") {
                                            state.acceptBlock(entry.blockID, in: review.relativePath)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)

                                        Button("还原") {
                                            state.revertBlock(entry.blockID, in: review.relativePath)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                    .padding(10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(MelonTheme.disciplineBg)
                                    )
                                }
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(MelonTheme.hairline, lineWidth: 1)
                                    )
                            )
                        }
                    }
                }
                .frame(minHeight: 240, maxHeight: 400)
            }
        }
        .padding(22)
        .frame(width: 600)
        .background(MelonTheme.paperBg)
    }

    private func statusText(_ status: BlockDiffStatus) -> String {
        switch status {
        case .added: return "新增"
        case .modified: return "已更新"
        case .deleted: return "已删除"
        case .unchanged: return "未变更"
        }
    }
}

// MARK: - New Note Sheet (⌘N)

struct NewNoteSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var fileName: String = ""
    @State private var title: String = ""
    @State private var tags: String = "bdm, note"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建 BDM 知识库文档")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(MelonTheme.titleInk)

            VStack(alignment: .leading, spacing: 6) {
                Text("文件名（支持子目录，如 notes/架构梳理.md）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                TextField("例如：新架构笔记.md", text: $fileName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("文档标题（写入 <meta> title）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                TextField("留空则自动使用文件名", text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("标签（逗号分隔）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MelonTheme.secondaryText)
                TextField("bdm, architecture", text: $tags)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("创建文档") {
                    state.createNewDocument(fileName: fileName, title: title, tags: tags)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(MelonTheme.tagSage)
                .disabled(fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 420)
        .background(MelonTheme.paperBg)
    }
}

// MARK: - AI Model & Streaming API Settings Sheet

struct AIModelSettingsSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bdmTheme) private var theme

    @State private var baseURL: String = ""
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var customCLICommand: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 模型与流式接口设置")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.titleInk)
                    Text("支持任意 OpenAI 兼容接口（SSE 流式输出），未配置时自动降级为本地 FTS5 检索与 BDM 块级维护。")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.mutedText)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("API Base URL")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                TextField("https://api.openai.com/v1", text: $baseURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("API Key（仅保存在本机 UserDefaults，不写入知识库）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                SecureField("sk-...", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("模型名称 (Model)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                TextField("gpt-4o-mini / claude-sonnet-4 / deepseek-chat", text: $model)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            Divider().overlay(theme.hairline)

            VStack(alignment: .leading, spacing: 5) {
                Text("或配置本地 CLI Agent 命令（可选，API Key 留空时生效）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                TextField("例如：claude -p \"$MELON_DOC_PROMPT\"", text: $customCLICommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            HStack {
                Button("恢复本地模式") {
                    apiKey = ""
                    customCLICommand = ""
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("保存配置") {
                    state.saveAISettings(AIModelSettings(
                        baseURL: baseURL,
                        apiKey: apiKey,
                        model: model,
                        customCLICommand: customCLICommand
                    ))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 500)
        .background(theme.paperBg)
        .onAppear {
            baseURL = state.aiSettings.baseURL
            apiKey = state.aiSettings.apiKey
            model = state.aiSettings.model
            customCLICommand = state.aiSettings.customCLICommand
        }
    }
}
