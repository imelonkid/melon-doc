import AppKit
import Foundation
import MelonDocCore
import SwiftUI

enum ActiveModal: Identifiable, Equatable {
    case mcpIntegration
    case changeHistory
    case newNote

    var id: String {
        switch self {
        case .mcpIntegration: return "mcp"
        case .changeHistory: return "history"
        case .newNote: return "newNote"
        }
    }
}

struct AgentMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
        case system
    }

    let id: UUID
    let role: Role
    let text: String
    let timestamp: Date
    let affectedPath: String?
    let affectedBlockID: String?

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        timestamp: Date = Date(),
        affectedPath: String? = nil,
        affectedBlockID: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.affectedPath = affectedPath
        self.affectedBlockID = affectedBlockID
    }
}

struct AgentThread: Identifiable, Equatable {
    let id: UUID
    var title: String
    var relativeTimeLabel: String
    var messages: [AgentMessage]

    init(
        id: UUID = UUID(),
        title: String,
        relativeTimeLabel: String = "刚刚",
        messages: [AgentMessage] = []
    ) {
        self.id = id
        self.title = title
        self.relativeTimeLabel = relativeTimeLabel
        self.messages = messages
    }
}

@MainActor
final class AppState: ObservableObject {
    // MARK: - Workspace & Documents
    @Published var workspaceURL: URL?
    @Published var workspaceName: String = "未选择空间"
    @Published var recentWorkspaceURLs: [URL] = []
    @Published var nodes: [WorkspaceNode] = []
    @Published var selectedRelativePath: String?
    @Published var selectedAttachmentURL: URL?
    @Published var currentDocument: BDMDocument?
    @Published var currentReviewState: BlockReviewState?
    @Published var allPendingReviews: [BlockReviewState] = []

    // MARK: - Navigation History
    @Published var navigationHistory: [String] = []
    @Published var historyIndex: Int = -1

    // MARK: - Editing & View Modes
    @Published var editingBlockID: String?
    @Published var isSourceMode: Bool = false
    @Published var sourceDraftText: String = ""
    @Published var activeSectionBlockID: String?
    @Published var isSidebarVisible: Bool = true
    @Published var isAgentPanelVisible: Bool = false
    @Published var showAttachmentsInTree: Bool = true
    @Published var activeModal: ActiveModal?

    // MARK: - Search
    @Published var searchQuery: String = ""
    @Published var searchResults: [SearchMatch] = []
    @Published var isSearchFocused: Bool = false

    // MARK: - Agent Panel
    @Published var agentThreads: [AgentThread] = []
    @Published var selectedThreadID: UUID?
    @Published var agentInputText: String = ""
    @Published var customAgentCommand: String = ""
    @Published var isAgentRunning: Bool = false

    // MARK: - Status / Feedback
    @Published var toastMessage: String?
    @Published var lastErrorMessage: String?

    private var store: WorkspaceStore?
    private var watcher: DirectoryWatcher?
    private var toastTask: Task<Void, Never>?
    private let recentWorkspacesKey = "cn.melonkid.melondoc.recentWorkspaces"
    private let customAgentCommandKey = "cn.melonkid.melondoc.customAgentCommand"

    init() {
        loadPreferences()
        seedDefaultThreads()
        if let initial = resolveInitialWorkspaceURL() {
            openWorkspace(url: initial)
        }
    }

    // MARK: - Computed Helpers

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex >= 0 && historyIndex < navigationHistory.count - 1 }

    var currentPendingCount: Int {
        currentReviewState?.pendingCount ?? 0
    }

    var totalPendingCount: Int {
        allPendingReviews.reduce(0) { $0 + $1.pendingCount }
    }

    var currentDisplayFileName: String {
        if let doc = currentDocument {
            let fileName = (doc.relativePath as NSString).lastPathComponent
            return fileName.hasSuffix(".md") ? String(fileName.dropLast(3)) : fileName
        }
        if let attachment = selectedAttachmentURL {
            return attachment.lastPathComponent
        }
        return "未选择文档"
    }

    var activeThread: AgentThread? {
        get {
            guard let id = selectedThreadID else { return agentThreads.first }
            return agentThreads.first(where: { $0.id == id }) ?? agentThreads.first
        }
        set {
            guard let newValue, let idx = agentThreads.firstIndex(where: { $0.id == newValue.id }) else { return }
            agentThreads[idx] = newValue
        }
    }

    var detectedCLIPath: String {
        let fm = FileManager.default
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let sibling = execDir.appendingPathComponent("melon-doc")
            if fm.isExecutableFile(atPath: sibling.path) {
                return sibling.path
            }
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        for rel in [".build/debug/melon-doc", ".build/release/melon-doc"] {
            let candidate = cwd.appendingPathComponent(rel)
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate.path
            }
        }
        return "/usr/local/bin/melon-doc"
    }

    var mcpConfigJSON: String {
        let spacePath = workspaceURL?.path ?? "/path/to/your/knowledge-base"
        return """
        {
          "mcpServers": {
            "melon-doc": {
              "command": "\(detectedCLIPath)",
              "args": [
                "mcp",
                "--workspace",
                "\(spacePath)"
              ]
            }
          }
        }
        """
    }

    // MARK: - Workspace Lifecycle

    func openWorkspace(url: URL) {
        watcher?.stop()
        watcher = nil

        do {
            let newStore = try WorkspaceStore(rootURL: url)
            try newStore.ensureBaselinesForAllDocuments()
            try? newStore.rebuildSearchIndex()

            self.store = newStore
            self.workspaceURL = newStore.rootURL
            self.workspaceName = friendlyWorkspaceName(for: newStore.rootURL)
            self.editingBlockID = nil
            self.isSourceMode = false
            self.selectedAttachmentURL = nil
            self.navigationHistory = []
            self.historyIndex = -1
            self.lastErrorMessage = nil

            rememberWorkspace(newStore.rootURL)
            reloadWorkspaceTreeAndReviews()

            // Pick a great default document
            let defaultCandidates = ["架构决策记录.md", "BDM 语法规范.md", "AGENTS.md"]
            if let preferred = defaultCandidates.first(where: { pathExistsInNodes($0, nodes: nodes) }) {
                selectDocument(relativePath: preferred, recordHistory: true)
            } else if let firstMD = firstMarkdownRelativePath(in: nodes) {
                selectDocument(relativePath: firstMD, recordHistory: true)
            } else {
                selectedRelativePath = nil
                currentDocument = nil
                currentReviewState = nil
            }

            startDirectoryWatcher(for: newStore)
        } catch {
            lastErrorMessage = error.localizedDescription
            showToast("打开空间失败：\(error.localizedDescription)")
        }
    }

    func openWorkspacePanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开知识库目录"
        panel.message = "选择一个包含 Markdown / BDM 文档的本地文件夹作为知识库空间"
        if panel.runModal() == .OK, let url = panel.url {
            openWorkspace(url: url)
        }
    }

    func reloadWorkspaceTreeAndReviews() {
        guard let store else { return }
        do {
            self.nodes = try store.scanTree(includeAttachments: showAttachmentsInTree)
            self.allPendingReviews = try store.allPendingReviews()
        } catch {
            self.lastErrorMessage = error.localizedDescription
        }
    }

    private func startDirectoryWatcher(for store: WorkspaceStore) {
        let newWatcher = store.makeWatcher(latency: 0.3)
        newWatcher.start { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleExternalFileEvents(event)
            }
        }
        self.watcher = newWatcher
    }

    private func handleExternalFileEvents(_ event: WorkspaceFileEvent) {
        guard let store else { return }
        for relPath in event.relativePaths where relPath.lowercased().hasSuffix(".md") {
            try? store.refreshSearchIndex(for: relPath)
        }
        reloadWorkspaceTreeAndReviews()

        if let currentPath = selectedRelativePath,
           event.relativePaths.contains(currentPath) || event.relativePaths.contains(where: { $0.hasSuffix(".md") })
        {
            if editingBlockID == nil && !isSourceMode {
                reloadCurrentDocument()
            }
        }
    }

    // MARK: - Document Selection & Navigation

    func selectNode(_ node: WorkspaceNode) {
        guard !node.isDirectory else { return }
        if node.isMarkdown {
            selectDocument(relativePath: node.relativePath, recordHistory: true)
        } else if let store, let url = try? store.resolveSafeURL(relativePath: node.relativePath) {
            selectedRelativePath = nil
            currentDocument = nil
            currentReviewState = nil
            editingBlockID = nil
            isSourceMode = false
            selectedAttachmentURL = url
        }
    }

    func selectDocument(relativePath: String, recordHistory: Bool = true, focusBlockID: String? = nil) {
        guard let store else { return }
        if isSourceMode {
            commitSourceModeIfNeeded()
        }
        editingBlockID = nil
        selectedAttachmentURL = nil

        do {
            let doc = try store.readDocument(relativePath: relativePath)
            let review = try store.reviewState(for: relativePath)
            self.selectedRelativePath = doc.relativePath
            self.currentDocument = doc
            self.currentReviewState = review
            self.sourceDraftText = doc.rawText
            self.activeSectionBlockID = focusBlockID ?? doc.blocks.first?.id
            self.lastErrorMessage = nil

            if recordHistory {
                if historyIndex >= 0 && historyIndex < navigationHistory.count - 1 {
                    navigationHistory = Array(navigationHistory.prefix(historyIndex + 1))
                }
                if navigationHistory.last != doc.relativePath {
                    navigationHistory.append(doc.relativePath)
                    historyIndex = navigationHistory.count - 1
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
            showToast("读取文档失败：\(error.localizedDescription)")
        }
    }

    func reloadCurrentDocument() {
        guard let path = selectedRelativePath, let store else { return }
        do {
            let doc = try store.readDocument(relativePath: path)
            let review = try store.reviewState(for: path)
            self.currentDocument = doc
            self.currentReviewState = review
            if !isSourceMode {
                self.sourceDraftText = doc.rawText
            }
        } catch {
            self.lastErrorMessage = error.localizedDescription
        }
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        selectDocument(relativePath: navigationHistory[historyIndex], recordHistory: false)
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        selectDocument(relativePath: navigationHistory[historyIndex], recordHistory: false)
    }

    // MARK: - Create / Edit / Source Mode

    func createNewDocument(fileName: String, title: String, tags: String) {
        guard let store else { return }
        let cleanedName = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty else { return }
        let relPath = cleanedName.lowercased().hasSuffix(".md") ? cleanedName : "\(cleanedName).md"

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        let resolvedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (cleanedName as NSString).deletingPathExtension
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTags = tags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "note, bdm"
            : tags.trimmingCharacters(in: .whitespacesAndNewlines)

        let template = """
        <meta>
        title: \(resolvedTitle)
        status: draft
        tags: \(resolvedTags)
        updated: \(today)
        </>

        <summary>
        在此概述本文档的核心背景与结论，后续可交由 AI Agent 按块持续维护。
        </>

        <discipline>
        所有修改均保留本地纯文本 .md 为唯一事实源；Agent 变更将进入块级 Diff 审阅队列。
        </>

        <decision>
        结论: 待补充
        理由: 待补充
        </>
        """

        do {
            let doc = try store.createDocument(relativePath: relPath, content: template)
            reloadWorkspaceTreeAndReviews()
            selectDocument(relativePath: doc.relativePath, recordHistory: true)
            showToast("已新建文档 \(doc.relativePath)")
        } catch {
            showToast("新建失败：\(error.localizedDescription)")
        }
    }

    func saveEditedBlock(blockID: String, newContent: String) {
        guard let store, let path = selectedRelativePath else { return }
        do {
            // Human direct edit updates baseline so it doesn't show as an unreviewed Agent diff
            let (updatedDoc, _) = try store.updateBlock(
                relativePath: path,
                blockID: blockID,
                content: newContent,
                updateBaseline: true
            )
            self.currentDocument = updatedDoc
            self.sourceDraftText = updatedDoc.rawText
            self.currentReviewState = try store.reviewState(for: path)
            self.editingBlockID = nil
            reloadWorkspaceTreeAndReviews()
            showToast("已保存 \(blockID)")
        } catch {
            showToast("保存块失败：\(error.localizedDescription)")
        }
    }

    func toggleSourceMode() {
        if isSourceMode {
            commitSourceModeIfNeeded()
            isSourceMode = false
        } else {
            editingBlockID = nil
            sourceDraftText = currentDocument?.rawText ?? ""
            isSourceMode = true
        }
    }

    func commitSourceModeIfNeeded() {
        guard let store, let path = selectedRelativePath, let currentDoc = currentDocument else { return }
        guard sourceDraftText != currentDoc.rawText else { return }
        do {
            let saved = try store.saveDocument(sourceDraftText, relativePath: path, updateBaseline: true)
            self.currentDocument = saved
            self.currentReviewState = try store.reviewState(for: path)
            reloadWorkspaceTreeAndReviews()
            showToast("已保存源码修改")
        } catch {
            showToast("保存源码失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Block-Level Diff Review

    func acceptBlock(_ blockID: String, in relativePath: String? = nil) {
        guard let store, let path = relativePath ?? selectedRelativePath else { return }
        do {
            let next = try store.acceptBlock(relativePath: path, blockID: blockID)
            if path == selectedRelativePath {
                currentReviewState = next
                currentDocument = next.current
                sourceDraftText = next.current.rawText
            }
            reloadWorkspaceTreeAndReviews()
            showToast("已接受块变更 \(blockID)")
        } catch {
            showToast("接受失败：\(error.localizedDescription)")
        }
    }

    func revertBlock(_ blockID: String, in relativePath: String? = nil) {
        guard let store, let path = relativePath ?? selectedRelativePath else { return }
        do {
            let next = try store.revertBlock(relativePath: path, blockID: blockID)
            if path == selectedRelativePath {
                currentReviewState = next
                currentDocument = next.current
                sourceDraftText = next.current.rawText
            }
            reloadWorkspaceTreeAndReviews()
            showToast("已还原块 \(blockID)")
        } catch {
            showToast("还原失败：\(error.localizedDescription)")
        }
    }

    func acceptAllPending(in relativePath: String? = nil) {
        guard let store, let path = relativePath ?? selectedRelativePath else { return }
        do {
            let next = try store.acceptAllBlocks(relativePath: path)
            if path == selectedRelativePath {
                currentReviewState = next
                currentDocument = next.current
                sourceDraftText = next.current.rawText
            }
            reloadWorkspaceTreeAndReviews()
            showToast("已全部接受待审阅变更")
        } catch {
            showToast("操作失败：\(error.localizedDescription)")
        }
    }

    func revertAllPending(in relativePath: String? = nil) {
        guard let store, let path = relativePath ?? selectedRelativePath else { return }
        do {
            let next = try store.revertAllBlocks(relativePath: path)
            if path == selectedRelativePath {
                currentReviewState = next
                currentDocument = next.current
                sourceDraftText = next.current.rawText
            }
            reloadWorkspaceTreeAndReviews()
            showToast("已全部还原至基线版本")
        } catch {
            showToast("操作失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Search (SQLite FTS5)

    func performSearch() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let store else {
            searchResults = []
            return
        }
        do {
            searchResults = try store.search(query: trimmed, limit: 20)
        } catch {
            searchResults = []
        }
    }

    // MARK: - Built-in Agent Panel & Live Diff Demo

    func startNewAgentThread() {
        let thread = AgentThread(
            title: "新知识库维护对话",
            relativeTimeLabel: "刚刚",
            messages: [
                AgentMessage(
                    role: .assistant,
                    text: "你好！你可以输入维护指令，或点击下方快捷操作测试 BDM 块级原子更新与 Diff 审阅流程。"
                )
            ]
        )
        agentThreads.insert(thread, at: 0)
        selectedThreadID = thread.id
        isAgentPanelVisible = true
    }

    func selectAgentThread(_ thread: AgentThread) {
        selectedThreadID = thread.id
        isAgentPanelVisible = true
    }

    func simulateAgentUpdateDecision() {
        guard let store, let path = selectedRelativePath, let doc = currentDocument else {
            showToast("请先打开一篇文档")
            return
        }
        isAgentPanelVisible = true

        let targetBlock = doc.blocks.first(where: { $0.kind == .decision })
        let updatedContent: String
        let blockID: String

        do {
            if let existing = targetBlock {
                blockID = existing.id
                updatedContent = """
                编辑器方案: 原生块级阅读画布 + 单块聚焦编辑 / ⌘E 源码模式（三色语法高亮）
                Agent 接入: 内置对话面板 + 本地 CLI / MCP 块级原子写入与 Diff 审阅
                """
                let (nextDoc, _) = try store.updateBlock(
                    relativePath: path,
                    blockID: existing.id,
                    content: updatedContent,
                    updateBaseline: false
                )
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
            } else {
                updatedContent = """
                编辑器方案: 原生块级阅读画布 + 单块聚焦编辑 / ⌘E 源码模式
                Agent 接入: 内置对话面板 + 本地 CLI / MCP 块级原子写入
                """
                let (nextDoc, appended) = try store.appendBlock(
                    relativePath: path,
                    tag: "decision",
                    content: updatedContent,
                    updateBaseline: false
                )
                blockID = appended.id
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
            }

            currentReviewState = try store.reviewState(for: path)
            activeSectionBlockID = blockID
            reloadWorkspaceTreeAndReviews()

            appendToActiveThread(
                userText: "模拟 Agent 更新 <decision> 块",
                assistantText: "已原子更新 `\(path)` 的 `\(blockID)` 块（保留基线快照）。请在右侧画布中查看鼠尾草绿 Diff 标记并点击「接受」或「还原」。",
                affectedPath: path,
                affectedBlockID: blockID
            )
            showToast("Agent 已更新 \(blockID)，待审阅")
        } catch {
            showToast("模拟更新失败：\(error.localizedDescription)")
        }
    }

    func simulateAgentAppendLog() {
        guard let store, let path = selectedRelativePath, let doc = currentDocument else {
            showToast("请先打开一篇文档")
            return
        }
        isAgentPanelVisible = true

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = formatter.string(from: Date())
        let entryLine = "\(stamp): AI Agent 巡检完成，校验了 BDM 块结构并补充审阅记录。"

        do {
            let blockID: String
            if let logBlock = doc.blocks.last(where: { $0.kind == .log }) {
                let merged = logBlock.content.isEmpty ? entryLine : "\(logBlock.content)\n\(entryLine)"
                let (nextDoc, updated) = try store.updateBlock(
                    relativePath: path,
                    blockID: logBlock.id,
                    content: merged,
                    updateBaseline: false
                )
                blockID = updated.id
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
            } else {
                let (nextDoc, appended) = try store.appendBlock(
                    relativePath: path,
                    tag: "log",
                    content: entryLine,
                    updateBaseline: false
                )
                blockID = appended.id
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
            }

            currentReviewState = try store.reviewState(for: path)
            activeSectionBlockID = blockID
            reloadWorkspaceTreeAndReviews()

            appendToActiveThread(
                userText: "补充 <log> 巡检记录",
                assistantText: "已将最新巡检日志写入 `\(blockID)`，等待你的块级审阅。",
                affectedPath: path,
                affectedBlockID: blockID
            )
            showToast("Agent 已更新 \(blockID)")
        } catch {
            showToast("操作失败：\(error.localizedDescription)")
        }
    }

    func sendAgentInstruction() {
        let prompt = agentInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        agentInputText = ""

        let trimmedCmd = customAgentCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCmd.isEmpty {
            runCustomAgentCLI(command: trimmedCmd, prompt: prompt)
            return
        }

        // Built-in local BDM maintenance assistant
        if prompt.localizedCaseInsensitiveContains("decision") || prompt.contains("决策") {
            simulateAgentUpdateDecision()
            return
        }
        if prompt.localizedCaseInsensitiveContains("log") || prompt.contains("日志") {
            simulateAgentAppendLog()
            return
        }

        guard let store, let path = selectedRelativePath, let doc = currentDocument else {
            appendToActiveThread(
                userText: prompt,
                assistantText: "当前尚未打开文档。请先在左侧「访问空间」中选择一篇 `.md` 文档。"
            )
            return
        }

        do {
            if let summaryBlock = doc.blocks.first(where: { $0.kind == .summary }) {
                let updatedSummary = "\(summaryBlock.content)\n\n（Agent 维护补充：\(prompt)）"
                let (nextDoc, updated) = try store.updateBlock(
                    relativePath: path,
                    blockID: summaryBlock.id,
                    content: updatedSummary,
                    updateBaseline: false
                )
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
                currentReviewState = try store.reviewState(for: path)
                activeSectionBlockID = updated.id
                reloadWorkspaceTreeAndReviews()

                appendToActiveThread(
                    userText: prompt,
                    assistantText: "已按指令更新 `\(updated.id)` 块。你可以直接在画布右上角点击「接受」或「还原」。",
                    affectedPath: path,
                    affectedBlockID: updated.id
                )
            } else {
                let (nextDoc, appended) = try store.appendBlock(
                    relativePath: path,
                    tag: "summary",
                    content: prompt,
                    updateBaseline: false
                )
                currentDocument = nextDoc
                sourceDraftText = nextDoc.rawText
                currentReviewState = try store.reviewState(for: path)
                activeSectionBlockID = appended.id
                reloadWorkspaceTreeAndReviews()

                appendToActiveThread(
                    userText: prompt,
                    assistantText: "已追加新的 `\(appended.id)` 块，等待你的块级审阅。",
                    affectedPath: path,
                    affectedBlockID: appended.id
                )
            }
        } catch {
            appendToActiveThread(
                userText: prompt,
                assistantText: "执行块级写入时出错：\(error.localizedDescription)"
            )
        }
    }

    func saveCustomAgentCommand(_ cmd: String) {
        customAgentCommand = cmd
        UserDefaults.standard.set(cmd, forKey: customAgentCommandKey)
    }

    private func runCustomAgentCLI(command: String, prompt: String) {
        guard let workspacePath = workspaceURL?.path else { return }
        let currentRelPath = selectedRelativePath ?? ""
        isAgentRunning = true

        appendMessageToActiveThread(AgentMessage(role: .user, text: prompt))

        Task.detached { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            var env = ProcessInfo.processInfo.environment
            env["MELON_DOC_WORKSPACE"] = workspacePath
            env["MELON_DOC_FILE"] = currentRelPath
            env["MELON_DOC_PROMPT"] = prompt
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let outputText: String
            do {
                try process.run()
                process.waitUntilExit()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""
                let combined = [stdout, stderr]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                outputText = combined.isEmpty ? "命令已退出（status \(process.terminationStatus)）。" : combined
            } catch {
                outputText = "无法启动本地 Agent 命令：\(error.localizedDescription)"
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isAgentRunning = false
                self.appendMessageToActiveThread(AgentMessage(role: .assistant, text: outputText))
                self.reloadWorkspaceTreeAndReviews()
                self.reloadCurrentDocument()
            }
        }
    }

    // MARK: - Utilities

    func revealCurrentInFinder() {
        if let attachment = selectedAttachmentURL {
            NSWorkspace.shared.activateFileViewerSelecting([attachment])
            return
        }
        if let store, let path = selectedRelativePath, let url = try? store.resolveSafeURL(relativePath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if let workspaceURL {
            NSWorkspace.shared.open(workspaceURL)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    // MARK: - Private Helpers

    private func appendToActiveThread(
        userText: String,
        assistantText: String,
        affectedPath: String? = nil,
        affectedBlockID: String? = nil
    ) {
        appendMessageToActiveThread(AgentMessage(role: .user, text: userText))
        appendMessageToActiveThread(
            AgentMessage(
                role: .assistant,
                text: assistantText,
                affectedPath: affectedPath,
                affectedBlockID: affectedBlockID
            )
        )
    }

    private func appendMessageToActiveThread(_ message: AgentMessage) {
        if selectedThreadID == nil, let first = agentThreads.first {
            selectedThreadID = first.id
        }
        if agentThreads.isEmpty {
            let created = AgentThread(title: String(message.text.prefix(24)), messages: [message])
            agentThreads.append(created)
            selectedThreadID = created.id
            return
        }
        guard let id = selectedThreadID,
              let idx = agentThreads.firstIndex(where: { $0.id == id })
        else { return }
        if agentThreads[idx].title == "新知识库维护对话" && message.role == .user {
            agentThreads[idx].title = String(message.text.prefix(24))
        }
        agentThreads[idx].relativeTimeLabel = "刚刚"
        agentThreads[idx].messages.append(message)
    }

    private func seedDefaultThreads() {
        let t1 = AgentThread(
            title: "整理架构决策并更新 <summary>",
            relativeTimeLabel: "2m",
            messages: [
                AgentMessage(role: .user, text: "帮我检查当前文档中的架构决策，并确认是否符合本地纯文本唯一事实源原则。"),
                AgentMessage(role: .assistant, text: "已检查 `架构决策记录.md`，当前包含 ADR-001 至 ADR-003。点击下方「模拟 Agent 更新 <decision> 块」可实时体验块级 Diff 审阅。")
            ]
        )
        let t2 = AgentThread(
            title: "提取 PDF 要点写入知识库",
            relativeTimeLabel: "1h",
            messages: [
                AgentMessage(role: .user, text: "将外部资料提炼为 BDM `<summary>` 与 `<specs>` 语义块。"),
                AgentMessage(role: .assistant, text: "已就绪。你也可以通过左侧「更多 → MCP / CLI 接入」让外部 Agent 直接读写本空间。")
            ]
        )
        agentThreads = [t1, t2]
        selectedThreadID = t1.id
    }

    private func loadPreferences() {
        customAgentCommand = UserDefaults.standard.string(forKey: customAgentCommandKey) ?? ""
        if let paths = UserDefaults.standard.stringArray(forKey: recentWorkspacesKey) {
            let fm = FileManager.default
            recentWorkspaceURLs = paths
                .map { URL(fileURLWithPath: $0) }
                .filter { fm.fileExists(atPath: $0.path) }
        }
    }

    private func rememberWorkspace(_ url: URL) {
        var list = recentWorkspaceURLs.filter { $0.standardizedFileURL.path != url.standardizedFileURL.path }
        list.insert(url, at: 0)
        if list.count > 8 {
            list = Array(list.prefix(8))
        }
        recentWorkspaceURLs = list
        UserDefaults.standard.set(list.map(\.path), forKey: recentWorkspacesKey)
    }

    private func resolveInitialWorkspaceURL() -> URL? {
        let fm = FileManager.default

        // 1. Check command-line argument `--workspace <path>` if provided
        let args = CommandLine.arguments
        if let flagIdx = args.firstIndex(of: "--workspace"), flagIdx + 1 < args.count {
            let candidate = URL(fileURLWithPath: args[flagIdx + 1]).standardizedFileURL
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        // 2. Look for `examples/sample-space` relative to CWD or executable's ancestor directories
        var searchBases: [URL] = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        if let execURL = Bundle.main.executableURL {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<6 {
                searchBases.append(dir)
                dir = dir.deletingLastPathComponent()
            }
        }
        for base in searchBases {
            let sample = base.appendingPathComponent("examples/sample-space", isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: sample.path, isDirectory: &isDir), isDir.boolValue {
                return sample.standardizedFileURL
            }
        }

        // 3. Fallback to most recent workspace
        return recentWorkspaceURLs.first
    }

    private func friendlyWorkspaceName(for url: URL) -> String {
        let name = url.lastPathComponent
        if name == "sample-space" {
            return "示例知识库"
        }
        return name
    }

    private func pathExistsInNodes(_ relativePath: String, nodes: [WorkspaceNode]) -> Bool {
        for node in nodes {
            if node.relativePath == relativePath { return true }
            if let children = node.children, pathExistsInNodes(relativePath, nodes: children) {
                return true
            }
        }
        return false
    }

    private func firstMarkdownRelativePath(in nodes: [WorkspaceNode]) -> String? {
        for node in nodes {
            if !node.isDirectory && node.isMarkdown {
                return node.relativePath
            }
            if let children = node.children, let found = firstMarkdownRelativePath(in: children) {
                return found
            }
        }
        return nil
    }
}
