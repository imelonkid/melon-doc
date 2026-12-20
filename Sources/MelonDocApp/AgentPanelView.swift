import SwiftUI

struct AgentPanelView: View {
    @ObservedObject var state: AppState
    @State private var showCLIConfig: Bool = false
    @State private var cliCommandDraft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            panelHeader
            Divider().overlay(MelonTheme.hairline)

            // Quick demo / maintenance action chips
            quickActionsBar
            Divider().overlay(MelonTheme.hairline)

            if showCLIConfig {
                customCLIConfigSection
                Divider().overlay(MelonTheme.hairline)
            }

            // Conversation messages
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if let thread = state.activeThread {
                            ForEach(thread.messages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        if state.isAgentRunning {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在执行本地 Agent 命令…")
                                    .font(.system(size: 12))
                                    .foregroundStyle(MelonTheme.mutedText)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(14)
                }
                .onChange(of: state.activeThread?.messages.count) { _, _ in
                    if let lastID = state.activeThread?.messages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            Divider().overlay(MelonTheme.hairline)

            // Input composer
            composerBar
        }
        .frame(width: 320)
        .background(MelonTheme.panelBg)
        .onAppear {
            cliCommandDraft = state.customAgentCommand
        }
    }

    private var panelHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MelonTheme.agentAccent)
            Text(state.activeThread?.title ?? "Agent 维护助手")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MelonTheme.titleInk)
                .lineLimit(1)
            Spacer()
            Button {
                showCLIConfig.toggle()
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 12))
                    .foregroundStyle(showCLIConfig ? MelonTheme.tagSage : MelonTheme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("配置自定义本地 Agent CLI 命令")

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.isAgentPanelVisible = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MelonTheme.mutedText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private var quickActionsBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("快捷块级维护（生成待审阅 Diff）")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MelonTheme.mutedText)

            HStack(spacing: 6) {
                Button {
                    state.simulateAgentUpdateDecision()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11))
                        Text("模拟 Agent 更新 <decision>")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(MelonTheme.tagSage)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(MelonTheme.tagSage.opacity(0.11))
                    )
                }
                .buttonStyle(.plain)

                Button {
                    state.simulateAgentAppendLog()
                } label: {
                    Text("补充 <log>")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(MelonTheme.secondaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(MelonTheme.activePill)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var customCLIConfigSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("自定义本地 CLI Agent 命令（留空则使用内置模拟）")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MelonTheme.mutedText)
            TextField("例如：claude -p \"$MELON_DOC_PROMPT\"", text: $cliCommandDraft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
            HStack {
                Text("注入 MELON_DOC_WORKSPACE / FILE / PROMPT")
                    .font(.system(size: 10.5))
                    .foregroundStyle(MelonTheme.mutedText)
                Spacer()
                Button("保存") {
                    state.saveCustomAgentCommand(cliCommandDraft)
                    state.showToast("已保存本地 Agent 命令")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(MelonTheme.disciplineBg)
    }

    private func messageBubble(_ msg: AgentMessage) -> some View {
        VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 5) {
            Text(msg.role == .user ? "你" : "Melon Agent")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(MelonTheme.mutedText)

            Text(msg.text)
                .font(.system(size: 12.5))
                .foregroundStyle(MelonTheme.bodyCharcoal)
                .lineSpacing(4)
                .textSelection(.enabled)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(msg.role == .user ? MelonTheme.activePill : Color.white.opacity(0.85))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(MelonTheme.hairline, lineWidth: msg.role == .user ? 0 : 1)
                        )
                )

            if let path = msg.affectedPath, let blockID = msg.affectedBlockID {
                Button {
                    state.selectDocument(relativePath: path, recordHistory: true, focusBlockID: blockID)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 10))
                        Text("定位到 \(blockID)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(MelonTheme.tagSage)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var composerBar: some View {
        HStack(spacing: 8) {
            TextField("输入维护指令，例如：更新 <decision>…", text: $state.agentInputText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(MelonTheme.bodyCharcoal)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.85))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(MelonTheme.hairline, lineWidth: 1)
                        )
                )
                .onSubmit {
                    state.sendAgentInstruction()
                }

            Button {
                state.sendAgentInstruction()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(MelonTheme.tagSage)
                    )
            }
            .buttonStyle(.plain)
            .disabled(state.agentInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isAgentRunning)
        }
        .padding(12)
    }
}
