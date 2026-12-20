import AppKit
import SwiftUI

struct MelonDocRootView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Column 1: Primary Navigation & Level-1 Directories
                if state.isSidebarVisible {
                    SidebarView(state: state)
                    Divider().overlay(state.theme.hairline)
                }

                // Column 2: Secondary List (Recent Chats or Max-2-Level Subfolders & Docs)
                if state.isSecondaryVisible {
                    SecondaryListView(state: state)
                    Divider().overlay(state.theme.hairline)
                }

                // Column 3: Content Pane (AI Chat or Single-Page Document / Left-Source Right-Preview Split)
                if state.mainPane == .chat {
                    MainChatView(state: state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    BDMCanvasView(state: state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if state.isAgentPanelVisible {
                        Divider().overlay(state.theme.hairline)
                        AgentPanelView(state: state)
                            .transition(.move(edge: .trailing))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(MelonTheme.hairline)
            StatusBarView(state: state)
        }
        .background(state.theme.paperBg)
        .background(WindowChromeConfigurator(backgroundColor: state.theme.nsPaperBg))
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.bdmTheme, state.theme)
        .preferredColorScheme(state.theme.colorScheme)
        .id(state.themeID)
        .sheet(item: $state.activeModal) { modal in
            switch modal {
            case .mcpIntegration:
                MCPIntegrationSheet(state: state)
                    .environment(\.bdmTheme, state.theme)
            case .changeHistory:
                ChangeHistorySheet(state: state)
                    .environment(\.bdmTheme, state.theme)
            case .newNote:
                NewNoteSheet(state: state)
                    .environment(\.bdmTheme, state.theme)
            case .aiModelSettings:
                AIModelSettingsSheet(state: state)
                    .environment(\.bdmTheme, state.theme)
            }
        }
        .sheet(isPresented: Binding(
            get: { state.quickLookModalURL != nil },
            set: { if !$0 { state.quickLookModalURL = nil } }
        )) {
            if let url = state.quickLookModalURL {
                VStack(spacing: 0) {
                    HStack {
                        Image(systemName: "photo")
                            .foregroundStyle(state.theme.accentText)
                        Text(url.lastPathComponent)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(state.theme.titleInk)
                        Spacer()
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("关闭") {
                            state.quickLookModalURL = nil
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(state.theme.sidebarBg)
                    Divider().overlay(state.theme.hairline)
                    QuickLookPreviewView(url: url)
                        .frame(minWidth: 720, minHeight: 500)
                }
                .background(state.theme.paperBg)
            }
        }
    }
}

/// Configures the hosting macOS `NSWindow` so the native traffic lights sit seamlessly inside
/// the warm cream sidebar without a separate gray titlebar above the app.
private struct WindowChromeConfigurator: NSViewRepresentable {
    let backgroundColor: NSColor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            Self.configure(view.window, backgroundColor: backgroundColor)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            Self.configure(nsView.window, backgroundColor: backgroundColor)
        }
    }

    static func configure(_ window: NSWindow?, backgroundColor: NSColor) {
        guard let window else { return }
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbar = nil
        window.backgroundColor = backgroundColor
        window.isMovableByWindowBackground = false
        window.standardWindowButton(.closeButton)?.superview?.wantsLayer = true
    }
}

final class MelonDocAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            if let window = NSApp.windows.first {
                WindowChromeConfigurator.configure(window, backgroundColor: MelonTheme.nsPaperBg)
            }
        }

        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--capture-ui"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let window = NSApp.windows.first(where: { $0.frame.width > 400 }) ?? NSApp.windows.first {
                    WindowChromeConfigurator.configure(window, backgroundColor: MelonTheme.nsPaperBg)
                    Self.captureWindow(window, to: outPath)
                }
                NSApp.terminate(nil)
            }
        }
    }

    private static func captureWindow(_ window: NSWindow, to path: String) {
        // Capture the full NSThemeFrame (contentView.superview) so native macOS traffic lights are included!
        guard let targetView = window.contentView?.superview ?? window.contentView else { return }
        targetView.layoutSubtreeIfNeeded()
        let bounds = targetView.bounds
        guard let rep = targetView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        targetView.cacheDisplay(in: bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct MelonDocApp: App {
    @NSApplicationDelegateAdaptor(MelonDocAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("MelonDoc") {
            MelonDocRootView(state: state)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1260, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建 BDM 文档…") {
                    state.activeModal = .newNote
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("打开本地知识库…") {
                    state.openWorkspacePanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandMenu("知识库") {
                Button("AI 对话入口") {
                    state.showChatPane()
                }
                .keyboardShortcut("0", modifiers: .command)

                Button(state.isSidebarVisible ? "收起左侧边栏" : "展开左侧边栏") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("切换左侧边栏（备用快捷键）") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Divider()

                Button("阅读模式（默认）") {
                    state.openCurrentOrFirstDocument()
                    state.setCanvasMode(.reader)
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("BDM 块级编辑模式") {
                    state.openCurrentOrFirstDocument()
                    state.setCanvasMode(.bdmEdit)
                }
                .keyboardShortcut("2", modifiers: .command)

                Button(state.isSourceMode ? "返回阅读模式" : "切换 BDM 源码模式") {
                    state.toggleSourceMode()
                }
                .keyboardShortcut("e", modifiers: .command)

                Button(state.isSplitPreviewMode ? "退出源码/预览分屏" : "左侧源码 / 右侧实时预览分屏") {
                    state.toggleSplitPreviewMode()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("聚焦全文检索") {
                    state.isSidebarVisible = true
                    state.isSearchFocused = true
                }
                .keyboardShortcut("f", modifiers: .command)

                Divider()

                Menu("切换渲染主题") {
                    ForEach(BDMThemeID.allCases) { id in
                        Button(id.displayName) {
                            state.setTheme(id)
                        }
                    }
                }

                Divider()

                Button("切换内置 Agent 面板") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.isAgentPanelVisible.toggle()
                    }
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("模拟 Agent 更新 <decision> 块") {
                    state.simulateAgentUpdateDecision()
                }

                Divider()

                Button("MCP / CLI 接入配置…") {
                    state.activeModal = .mcpIntegration
                }

                Button("变更历史与待审阅队列…") {
                    state.activeModal = .changeHistory
                }
            }
        }
    }
}
