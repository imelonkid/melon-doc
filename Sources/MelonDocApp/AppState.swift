import AppKit
import Foundation
import MelonDocCore
import SwiftUI

enum CanvasMode: String, CaseIterable, Identifiable {
    case reader = "阅读"
    case bdmEdit = "BDM 编辑"
    case source = "源码"

    var id: String { rawValue }
}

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

/// Serialized background actor owning all `WorkspaceStore` disk & SQLite FTS5 I/O
/// so `@MainActor` never blocks on file system or database operations.
private actor WorkspaceWorker {
    private var store: WorkspaceStore?

    struct OpenResult: Sendable {
        let rootURL: URL
        let nodes: [WorkspaceNode]
        let pendingReviews: [BlockReviewState]
        let initialPath: String?
        let initialDocument: BDMDocument?
        let initialReview: BlockReviewState?
    }

    struct TreeAndReviews: Sendable {
        let nodes: [WorkspaceNode]
        let pendingReviews: [BlockReviewState]
    }

    struct DocumentPayload: Sendable {
        let document: BDMDocument
        let reviewState: BlockReviewState
    }

    func openWorkspace(url: URL, includeAttachments: Bool) throws -> OpenResult {
        let newStore = try WorkspaceStore(rootURL: url)
        try newStore.ensureBaselinesForAllDocuments()
        try? newStore.rebuildSearchIndex()
        self.store = newStore

        let nodes = try newStore.scanTree(includeAttachments: includeAttachments)
        let pendingReviews = try newStore.allPendingReviews()

        let defaultCandidates = ["架构决策记录.md", "BDM 语法规范.md", "AGENTS.md"]
        let initialPath = defaultCandidates.first(where: { Self.pathExists($0, in: nodes) })
            ?? Self.firstMarkdownPath(in: nodes)

        var initialDoc: BDMDocument?
        var initialReview: BlockReviewState?
        if let initialPath {
            initialDoc = try? newStore.readDocument(relativePath: initialPath)
            initialReview = try? newStore.reviewState(for: initialPath)
        }

        return OpenResult(
            rootURL: newStore.rootURL,
            nodes: nodes,
            pendingReviews: pendingReviews,
            initialPath: initialPath,
            initialDocument: initialDoc,
            initialReview: initialReview
        )
    }

    func makeWatcher(latency: CFTimeInterval) -> DirectoryWatcher? {
        store?.makeWatcher(latency: latency)
    }

    func resolveSafeURL(relativePath: String) -> URL? {
        guard let store else { return nil }
        return try? store.resolveSafeURL(relativePath: relativePath)
    }

    func scanTreeAndReviews(includeAttachments: Bool) throws -> TreeAndReviews {
        guard let store else { return TreeAndReviews(nodes: [], pendingReviews: []) }
        let nodes = try store.scanTree(includeAttachments: includeAttachments)
        let reviews = try store.allPendingReviews()
        return TreeAndReviews(nodes: nodes, pendingReviews: reviews)
    }

    func readDocumentAndReview(relativePath: String) throws -> DocumentPayload {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let doc = try store.readDocument(relativePath: relativePath)
        let review = try store.reviewState(for: relativePath)
        return DocumentPayload(document: doc, reviewState: review)
    }

    func refreshExternalEvents(
        relativePaths: [String],
        currentPath: String?,
        includeAttachments: Bool
    ) throws -> (TreeAndReviews, DocumentPayload?) {
        guard let store else {
            return (TreeAndReviews(nodes: [], pendingReviews: []), nil)
        }
        for relPath in relativePaths where relPath.lowercased().hasSuffix(".md") {
            try? store.refreshSearchIndex(for: relPath)
        }
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        var currentPayload: DocumentPayload?
        if let currentPath,
           relativePaths.contains(currentPath) || relativePaths.contains(where: { $0.lowercased().hasSuffix(".md") })
        {
            currentPayload = try? readDocumentAndReview(relativePath: currentPath)
        }
        return (tree, currentPayload)
    }

    func createDocument(relativePath: String, content: String, includeAttachments: Bool) throws -> (DocumentPayload, TreeAndReviews) {
        guard let store else { throw WorkspaceError.invalidPath(relativePath) }
        let doc = try store.createDocument(relativePath: relativePath, content: content)
        let review = try store.reviewState(for: doc.relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (DocumentPayload(document: doc, reviewState: review), tree)
    }

    func updateBlock(
        relativePath: String,
        blockID: String,
        content: String,
        updateBaseline: Bool,
        includeAttachments: Bool
    ) throws -> (DocumentPayload, BDMBlock, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let (doc, block) = try store.updateBlock(
            relativePath: relativePath,
            blockID: blockID,
            content: content,
            updateBaseline: updateBaseline
        )
        let review = try store.reviewState(for: doc.relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (DocumentPayload(document: doc, reviewState: review), block, tree)
    }

    func appendBlock(
        relativePath: String,
        tag: String,
        content: String,
        updateBaseline: Bool,
        includeAttachments: Bool
    ) throws -> (DocumentPayload, BDMBlock, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let (doc, block) = try store.appendBlock(
            relativePath: relativePath,
            tag: tag,
            content: content,
            updateBaseline: updateBaseline
        )
        let review = try store.reviewState(for: doc.relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (DocumentPayload(document: doc, reviewState: review), block, tree)
    }

    func saveDocument(
        content: String,
        relativePath: String,
        updateBaseline: Bool,
        includeAttachments: Bool
    ) throws -> (DocumentPayload, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let doc = try store.saveDocument(content, relativePath: relativePath, updateBaseline: updateBaseline)
        let review = try store.reviewState(for: doc.relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (DocumentPayload(document: doc, reviewState: review), tree)
    }

    func acceptBlock(relativePath: String, blockID: String, includeAttachments: Bool) throws -> (BlockReviewState, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let next = try store.acceptBlock(relativePath: relativePath, blockID: blockID)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (next, tree)
    }

    func revertBlock(relativePath: String, blockID: String, includeAttachments: Bool) throws -> (BlockReviewState, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let next = try store.revertBlock(relativePath: relativePath, blockID: blockID)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (next, tree)
    }

    func acceptAll(relativePath: String, includeAttachments: Bool) throws -> (BlockReviewState, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let next = try store.acceptAllBlocks(relativePath: relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (next, tree)
    }

    func revertAll(relativePath: String, includeAttachments: Bool) throws -> (BlockReviewState, TreeAndReviews) {
        guard let store else { throw WorkspaceError.documentNotFound(relativePath) }
        let next = try store.revertAllBlocks(relativePath: relativePath)
        let tree = try scanTreeAndReviews(includeAttachments: includeAttachments)
        return (next, tree)
    }

    func search(query: String, limit: Int = 20) -> [SearchMatch] {
        guard let store else { return [] }
        return (try? store.search(query: query, limit: limit)) ?? []
    }

    private static func pathExists(_ relativePath: String, in nodes: [WorkspaceNode]) -> Bool {
        for node in nodes {
            if node.relativePath == relativePath { return true }
            if let children = node.children, pathExists(relativePath, in: children) {
                return true
            }
        }
        return false
    }

    private static func firstMarkdownPath(in nodes: [WorkspaceNode]) -> String? {
        for node in nodes {
            if !node.isDirectory && node.isMarkdown {
                return node.relativePath
            }
            if let children = node.children, let found = firstMarkdownPath(in: children) {
                return found
            }
        }
        return nil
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

    // MARK: - Editing & View Modes (Default: Clean Editorial Reader Mode)
    @Published var canvasMode: CanvasMode = .reader
    @Published var editingBlockID: String?
    @Published var sourceDraftText: String = ""
    @Published var activeSectionBlockID: String?
    @Published var explicitScrollTarget: (id: UUID, blockID: String)?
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

    private let worker = WorkspaceWorker()
    private var watcher: DirectoryWatcher?
    private var toastTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var watcherDebounceTask: Task<Void, Never>?
    private var pendingWatcherPaths: Set<String> = []
    private var suppressWatcherUntil: Date = .distantPast
    private var selectionGeneration: Int = 0
    private var workspaceGeneration: Int = 0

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

    var isSourceMode: Bool { canvasMode == .source }
    var isBDMEditMode: Bool { canvasMode == .bdmEdit }
    var isReaderMode: Bool { canvasMode == .reader }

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

    // MARK: - Mode Switching

    func setCanvasMode(_ newMode: CanvasMode) {
        guard newMode != canvasMode else { return }
        if canvasMode == .source {
            commitSourceModeIfNeeded()
        }
        editingBlockID = nil
        if newMode == .source {
            sourceDraftText = currentDocument?.rawText ?? ""
        }
        canvasMode = newMode
    }

    func toggleSourceMode() {
        if canvasMode == .source {
            setCanvasMode(.reader)
        } else {
            setCanvasMode(.source)
        }
    }

    func scrollToBlock(_ blockID: String) {
        activeSectionBlockID = blockID
        explicitScrollTarget = (UUID(), blockID)
    }

    // MARK: - Workspace Lifecycle (Off-Main-Thread)

    func openWorkspace(url: URL) {
        watcher?.stop()
        watcher = nil
        watcherDebounceTask?.cancel()
        pendingWatcherPaths.removeAll()

        workspaceGeneration += 1
        let gen = workspaceGeneration
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression(seconds: 1.0)

        Task {
            do {
                let result = try await worker.openWorkspace(url: url, includeAttachments: includeAttachments)
                guard gen == self.workspaceGeneration else { return }

                self.workspaceURL = result.rootURL
                self.workspaceName = self.friendlyWorkspaceName(for: result.rootURL)
                self.nodes = result.nodes
                self.allPendingReviews = result.pendingReviews
                self.editingBlockID = nil
                self.selectedAttachmentURL = nil
                self.navigationHistory = []
                self.historyIndex = -1
                self.lastErrorMessage = nil

                self.rememberWorkspace(result.rootURL)

                if let doc = result.initialDocument, let review = result.initialReview {
                    self.selectedRelativePath = doc.relativePath
                    self.currentDocument = doc
                    self.currentReviewState = review
                    self.sourceDraftText = doc.rawText
                    self.activeSectionBlockID = doc.blocks.first?.id
                    self.navigationHistory = [doc.relativePath]
                    self.historyIndex = 0
                } else {
                    self.selectedRelativePath = nil
                    self.currentDocument = nil
                    self.currentReviewState = nil
                    self.sourceDraftText = ""
                }

                await self.startDirectoryWatcher()
            } catch {
                guard gen == self.workspaceGeneration else { return }
                self.lastErrorMessage = error.localizedDescription
                self.showToast("打开空间失败：\(error.localizedDescription)")
            }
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

    private func startDirectoryWatcher() async {
        watcher?.stop()
        guard let newWatcher = await worker.makeWatcher(latency: 0.4) else { return }
        newWatcher.start { [weak self] event in
            Task { @MainActor [weak self] in
                self?.enqueueExternalFileEvents(event)
            }
        }
        self.watcher = newWatcher
    }

    private func enqueueExternalFileEvents(_ event: WorkspaceFileEvent) {
        guard Date() >= suppressWatcherUntil else { return }
        for path in event.relativePaths {
            pendingWatcherPaths.insert(path)
        }
        watcherDebounceTask?.cancel()
        watcherDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            let paths = Array(self.pendingWatcherPaths)
            self.pendingWatcherPaths.removeAll()
            guard !paths.isEmpty else { return }

            let currentPath = self.selectedRelativePath
            let canReloadCurrent = self.editingBlockID == nil && !self.isSourceMode
            let includeAttachments = self.showAttachmentsInTree

            do {
                let (tree, payload) = try await self.worker.refreshExternalEvents(
                    relativePaths: paths,
                    currentPath: canReloadCurrent ? currentPath : nil,
                    includeAttachments: includeAttachments
                )
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                if let payload, self.selectedRelativePath == payload.document.relativePath, canReloadCurrent {
                    self.currentDocument = payload.document
                    self.currentReviewState = payload.reviewState
                    self.sourceDraftText = payload.document.rawText
                }
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func markSelfWriteSuppression(seconds: TimeInterval = 0.8) {
        suppressWatcherUntil = max(suppressWatcherUntil, Date().addingTimeInterval(seconds))
    }

    // MARK: - Document Selection & Navigation

    func selectNode(_ node: WorkspaceNode) {
        guard !node.isDirectory else { return }
        if node.isMarkdown {
            selectDocument(relativePath: node.relativePath, recordHistory: true)
        } else {
            let relPath = node.relativePath
            Task {
                if let url = await worker.resolveSafeURL(relativePath: relPath) {
                    self.selectedRelativePath = nil
                    self.currentDocument = nil
                    self.currentReviewState = nil
                    self.editingBlockID = nil
                    self.selectedAttachmentURL = url
                }
            }
        }
    }

    func selectDocument(relativePath: String, recordHistory: Bool = true, focusBlockID: String? = nil) {
        if canvasMode == .source {
            commitSourceModeIfNeeded()
        }
        editingBlockID = nil
        selectedAttachmentURL = nil

        selectionGeneration += 1
        let gen = selectionGeneration

        Task {
            do {
                let payload = try await worker.readDocumentAndReview(relativePath: relativePath)
                guard gen == self.selectionGeneration else { return }

                self.selectedRelativePath = payload.document.relativePath
                self.currentDocument = payload.document
                self.currentReviewState = payload.reviewState
                self.sourceDraftText = payload.document.rawText
                self.activeSectionBlockID = focusBlockID ?? payload.document.blocks.first?.id
                self.lastErrorMessage = nil

                if let focusBlockID {
                    self.explicitScrollTarget = (UUID(), focusBlockID)
                }

                if recordHistory {
                    if self.historyIndex >= 0 && self.historyIndex < self.navigationHistory.count - 1 {
                        self.navigationHistory = Array(self.navigationHistory.prefix(self.historyIndex + 1))
                    }
                    if self.navigationHistory.last != payload.document.relativePath {
                        self.navigationHistory.append(payload.document.relativePath)
                        self.historyIndex = self.navigationHistory.count - 1
                    }
                }
            } catch {
                guard gen == self.selectionGeneration else { return }
                self.lastErrorMessage = error.localizedDescription
                self.showToast("读取文档失败：\(error.localizedDescription)")
            }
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

        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (payload, tree) = try await worker.createDocument(
                    relativePath: relPath,
                    content: template,
                    includeAttachments: includeAttachments
                )
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.selectedRelativePath = payload.document.relativePath
                self.currentDocument = payload.document
                self.currentReviewState = payload.reviewState
                self.sourceDraftText = payload.document.rawText
                self.activeSectionBlockID = payload.document.blocks.first?.id
                self.showToast("已新建文档 \(payload.document.relativePath)")
            } catch {
                self.showToast("新建失败：\(error.localizedDescription)")
            }
        }
    }

    func saveEditedBlock(blockID: String, newContent: String) {
        guard let path = selectedRelativePath else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (payload, _, tree) = try await worker.updateBlock(
                    relativePath: path,
                    blockID: blockID,
                    content: newContent,
                    updateBaseline: true,
                    includeAttachments: includeAttachments
                )
                self.currentDocument = payload.document
                self.sourceDraftText = payload.document.rawText
                self.currentReviewState = payload.reviewState
                self.editingBlockID = nil
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已保存 \(blockID)")
            } catch {
                self.showToast("保存块失败：\(error.localizedDescription)")
            }
        }
    }

    func commitSourceModeIfNeeded() {
        guard let path = selectedRelativePath, let currentDoc = currentDocument else { return }
        let draft = sourceDraftText
        guard draft != currentDoc.rawText else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (payload, tree) = try await worker.saveDocument(
                    content: draft,
                    relativePath: path,
                    updateBaseline: true,
                    includeAttachments: includeAttachments
                )
                if self.selectedRelativePath == path {
                    self.currentDocument = payload.document
                    self.currentReviewState = payload.reviewState
                }
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已保存源码修改")
            } catch {
                self.showToast("保存源码失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Block-Level Diff Review

    func acceptBlock(_ blockID: String, in relativePath: String? = nil) {
        guard let path = relativePath ?? selectedRelativePath else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (next, tree) = try await worker.acceptBlock(
                    relativePath: path,
                    blockID: blockID,
                    includeAttachments: includeAttachments
                )
                if path == self.selectedRelativePath {
                    self.currentReviewState = next
                    self.currentDocument = next.current
                    self.sourceDraftText = next.current.rawText
                }
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已接受块变更 \(blockID)")
            } catch {
                self.showToast("接受失败：\(error.localizedDescription)")
            }
        }
    }

    func revertBlock(_ blockID: String, in relativePath: String? = nil) {
        guard let path = relativePath ?? selectedRelativePath else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (next, tree) = try await worker.revertBlock(
                    relativePath: path,
                    blockID: blockID,
                    includeAttachments: includeAttachments
                )
                if path == self.selectedRelativePath {
                    self.currentReviewState = next
                    self.currentDocument = next.current
                    self.sourceDraftText = next.current.rawText
                }
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已还原块 \(blockID)")
            } catch {
                self.showToast("还原失败：\(error.localizedDescription)")
            }
        }
    }

    func acceptAllPending(in relativePath: String? = nil) {
        guard let path = relativePath ?? selectedRelativePath else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (next, tree) = try await worker.acceptAll(
                    relativePath: path,
                    includeAttachments: includeAttachments
                )
                if path == self.selectedRelativePath {
                    self.currentReviewState = next
                    self.currentDocument = next.current
                    self.sourceDraftText = next.current.rawText
                }
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已全部接受待审阅变更")
            } catch {
                self.showToast("操作失败：\(error.localizedDescription)")
            }
        }
    }

    func revertAllPending(in relativePath: String? = nil) {
        guard let path = relativePath ?? selectedRelativePath else { return }
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let (next, tree) = try await worker.revertAll(
                    relativePath: path,
                    includeAttachments: includeAttachments
                )
                if path == self.selectedRelativePath {
                    self.currentReviewState = next
                    self.currentDocument = next.current
                    self.sourceDraftText = next.current.rawText
                }
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.showToast("已全部还原至基线版本")
            } catch {
                self.showToast("操作失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Search (Debounced Async SQLite FTS5)

    func performSearch() {
        searchTask?.cancel()
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let matches = await worker.search(query: trimmed, limit: 20)
            guard !Task.isCancelled else { return }
            self.searchResults = matches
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
        guard let path = selectedRelativePath, let doc = currentDocument else {
            showToast("请先打开一篇文档")
            return
        }
        isAgentPanelVisible = true
        let targetBlock = doc.blocks.first(where: { $0.kind == .decision })
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        let updatedContent = """
        标题: ADR-001 原生阅读画布与 AI 块级协同
        结论: 默认呈现纯净阅读排版，按需切换 BDM 编辑或 ⌘E 源码模式；CLI / MCP 块级原子写入并进入 Diff 审阅。
        理由: 兼顾日常零干扰阅读体验与 AI Agent 精准维护能力，避免静默覆盖。
        """

        Task {
            do {
                let payload: WorkspaceWorker.DocumentPayload
                let blockID: String
                let tree: WorkspaceWorker.TreeAndReviews

                if let existing = targetBlock {
                    let res = try await worker.updateBlock(
                        relativePath: path,
                        blockID: existing.id,
                        content: updatedContent,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                } else {
                    let res = try await worker.appendBlock(
                        relativePath: path,
                        tag: "decision",
                        content: updatedContent,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                }

                self.currentDocument = payload.document
                self.sourceDraftText = payload.document.rawText
                self.currentReviewState = payload.reviewState
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.scrollToBlock(blockID)

                self.appendToActiveThread(
                    userText: "模拟 Agent 更新 <decision> 块",
                    assistantText: "已原子更新 `\(path)` 的 `\(blockID)` 块（保留基线快照）。请在画布中查看鼠尾草绿 Diff 标记并点击「接受」或「还原」。",
                    affectedPath: path,
                    affectedBlockID: blockID
                )
                self.showToast("Agent 已更新 \(blockID)，待审阅")
            } catch {
                self.showToast("模拟更新失败：\(error.localizedDescription)")
            }
        }
    }

    func simulateAgentAppendLog() {
        guard let path = selectedRelativePath, let doc = currentDocument else {
            showToast("请先打开一篇文档")
            return
        }
        isAgentPanelVisible = true

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = formatter.string(from: Date())
        let entryLine = "\(stamp): AI Agent 巡检完成，校验了 BDM 块结构并补充审阅记录。"
        let existingLog = doc.blocks.last(where: { $0.kind == .log })
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let payload: WorkspaceWorker.DocumentPayload
                let blockID: String
                let tree: WorkspaceWorker.TreeAndReviews

                if let logBlock = existingLog {
                    let merged = logBlock.content.isEmpty ? entryLine : "\(logBlock.content)\n\(entryLine)"
                    let res = try await worker.updateBlock(
                        relativePath: path,
                        blockID: logBlock.id,
                        content: merged,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                } else {
                    let res = try await worker.appendBlock(
                        relativePath: path,
                        tag: "log",
                        content: entryLine,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                }

                self.currentDocument = payload.document
                self.sourceDraftText = payload.document.rawText
                self.currentReviewState = payload.reviewState
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.scrollToBlock(blockID)

                self.appendToActiveThread(
                    userText: "补充 <log> 巡检记录",
                    assistantText: "已将最新巡检日志写入 `\(blockID)`，等待你的块级审阅。",
                    affectedPath: path,
                    affectedBlockID: blockID
                )
                self.showToast("Agent 已更新 \(blockID)")
            } catch {
                self.showToast("操作失败：\(error.localizedDescription)")
            }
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

        if prompt.localizedCaseInsensitiveContains("decision") || prompt.contains("决策") {
            simulateAgentUpdateDecision()
            return
        }
        if prompt.localizedCaseInsensitiveContains("log") || prompt.contains("日志") {
            simulateAgentAppendLog()
            return
        }

        guard let path = selectedRelativePath, let doc = currentDocument else {
            appendToActiveThread(
                userText: prompt,
                assistantText: "当前尚未打开文档。请先在左侧「访问空间」中选择一篇 `.md` 文档。"
            )
            return
        }

        let summaryBlock = doc.blocks.first(where: { $0.kind == .summary })
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let payload: WorkspaceWorker.DocumentPayload
                let blockID: String
                let tree: WorkspaceWorker.TreeAndReviews

                if let summaryBlock {
                    let updatedSummary = "\(summaryBlock.content)\n\n（Agent 维护补充：\(prompt)）"
                    let res = try await worker.updateBlock(
                        relativePath: path,
                        blockID: summaryBlock.id,
                        content: updatedSummary,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                } else {
                    let res = try await worker.appendBlock(
                        relativePath: path,
                        tag: "summary",
                        content: prompt,
                        updateBaseline: false,
                        includeAttachments: includeAttachments
                    )
                    payload = res.0
                    blockID = res.1.id
                    tree = res.2
                }

                self.currentDocument = payload.document
                self.sourceDraftText = payload.document.rawText
                self.currentReviewState = payload.reviewState
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                self.scrollToBlock(blockID)

                self.appendToActiveThread(
                    userText: prompt,
                    assistantText: "已按指令更新 `\(blockID)` 块。你可以直接在画布右上角点击「接受」或「还原」。",
                    affectedPath: path,
                    affectedBlockID: blockID
                )
            } catch {
                self.appendToActiveThread(
                    userText: prompt,
                    assistantText: "执行块级写入时出错：\(error.localizedDescription)"
                )
            }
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
                if let path = self.selectedRelativePath {
                    self.selectDocument(relativePath: path, recordHistory: false)
                }
            }
        }
    }

    // MARK: - Utilities

    func revealCurrentInFinder() {
        if let attachment = selectedAttachmentURL {
            NSWorkspace.shared.activateFileViewerSelecting([attachment])
            return
        }
        if let path = selectedRelativePath {
            Task {
                if let url = await worker.resolveSafeURL(relativePath: path) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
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
            title: "整理架构决策并更新摘要",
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
                AgentMessage(role: .user, text: "将外部资料提炼为结构化摘要与规格参数。"),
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

        let args = CommandLine.arguments
        if let flagIdx = args.firstIndex(of: "--workspace"), flagIdx + 1 < args.count {
            let candidate = URL(fileURLWithPath: args[flagIdx + 1]).standardizedFileURL
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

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

        return recentWorkspaceURLs.first
    }

    private func friendlyWorkspaceName(for url: URL) -> String {
        let name = url.lastPathComponent
        if name == "sample-space" {
            return "示例知识库"
        }
        return name
    }
}
