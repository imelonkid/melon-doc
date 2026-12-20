import AppKit
import Foundation
import MelonDocCore
import SwiftUI

enum MainPane: Equatable {
    case chat
    case document
}

enum SecondaryScope: Equatable, Hashable {
    case allDocuments
    case rootDocuments
    case folder(String) // Level-1 folder relativePath
}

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
    case aiModelSettings

    var id: String {
        switch self {
        case .mcpIntegration: return "mcp"
        case .changeHistory: return "history"
        case .newNote: return "newNote"
        case .aiModelSettings: return "aiModelSettings"
        }
    }
}

struct AgentDocumentRef: Identifiable, Equatable {
    let id: String
    let relativePath: String
    let title: String
    let blockID: String?
    let badge: String?
    let snippet: String
    let isPendingDiff: Bool

    init(
        relativePath: String,
        title: String,
        blockID: String? = nil,
        badge: String? = nil,
        snippet: String = "",
        isPendingDiff: Bool = false
    ) {
        self.id = "\(relativePath)::\(blockID ?? "doc")::\(badge ?? "")"
        self.relativePath = relativePath
        self.title = title
        self.blockID = blockID
        self.badge = badge
        self.snippet = snippet
        self.isPendingDiff = isPendingDiff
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
    let references: [AgentDocumentRef]

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        timestamp: Date = Date(),
        affectedPath: String? = nil,
        affectedBlockID: String? = nil,
        references: [AgentDocumentRef] = []
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.affectedPath = affectedPath
        self.affectedBlockID = affectedBlockID
        self.references = references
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
    private var chatStore: ChatStore?

    struct OpenResult: Sendable {
        let rootURL: URL
        let nodes: [WorkspaceNode]
        let pendingReviews: [BlockReviewState]
        let allMarkdownPaths: [String]
        let chatSessions: [ChatSession]
        let initialPath: String?
        let initialDocument: BDMDocument?
        let initialReview: BlockReviewState?
    }

    struct TreeAndReviews: Sendable {
        let nodes: [WorkspaceNode]
        let pendingReviews: [BlockReviewState]
        let allMarkdownPaths: [String]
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

        let newChatStore = try ChatStore(workspaceRootURL: newStore.rootURL)
        self.chatStore = newChatStore

        let nodes = try newStore.scanTree(includeAttachments: includeAttachments, maxDepth: 2)
        let pendingReviews = try newStore.allPendingReviews()
        let mdPaths = Self.collectMarkdownPaths(in: nodes)
        let sessions = (try? newChatStore.createDefaultSessionsIfEmpty(sampleDocPaths: mdPaths)) ?? []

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
            allMarkdownPaths: mdPaths,
            chatSessions: sessions,
            initialPath: initialPath,
            initialDocument: initialDoc,
            initialReview: initialReview
        )
    }

    func saveChatSession(_ session: ChatSession) {
        try? chatStore?.saveSession(session)
    }

    func deleteChatSession(id: UUID) {
        try? chatStore?.deleteSession(id: id)
    }

    func readMountedDocsContent(paths: [String]) -> [(path: String, content: String)] {
        guard let store else { return [] }
        var result: [(String, String)] = []
        for path in paths {
            if let doc = try? store.readDocument(relativePath: path) {
                result.append((path, doc.rawText))
            }
        }
        return result
    }

    func makeWatcher(latency: CFTimeInterval) -> DirectoryWatcher? {
        store?.makeWatcher(latency: latency)
    }

    func resolveSafeURL(relativePath: String) -> URL? {
        guard let store else { return nil }
        return try? store.resolveSafeURL(relativePath: relativePath)
    }

    func scanTreeAndReviews(includeAttachments: Bool) throws -> TreeAndReviews {
        guard let store else { return TreeAndReviews(nodes: [], pendingReviews: [], allMarkdownPaths: []) }
        let nodes = try store.scanTree(includeAttachments: includeAttachments, maxDepth: 2)
        let reviews = try store.allPendingReviews()
        return TreeAndReviews(nodes: nodes, pendingReviews: reviews, allMarkdownPaths: Self.collectMarkdownPaths(in: nodes))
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
            return (TreeAndReviews(nodes: [], pendingReviews: [], allMarkdownPaths: []), nil)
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

    private static func collectMarkdownPaths(in nodes: [WorkspaceNode]) -> [String] {
        var result: [String] = []
        for node in nodes {
            if !node.isDirectory && node.isMarkdown {
                result.append(node.relativePath)
            } else if let children = node.children {
                result.append(contentsOf: collectMarkdownPaths(in: children))
            }
        }
        return result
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

    // MARK: - Main Entry Pane, Theme & View Modes
    @Published var themeID: BDMThemeID = .editorialLightGreen
    @Published var mainPane: MainPane = .chat
    @Published var secondaryScope: SecondaryScope = .allDocuments
    @Published var canvasMode: CanvasMode = .reader
    @Published var isSplitPreviewMode: Bool = false
    @Published var editingBlockID: String?
    @Published var sourceDraftText: String = ""
    @Published var activeSectionBlockID: String?
    @Published var explicitScrollTarget: (id: UUID, blockID: String)?
    @Published var isSidebarVisible: Bool = true
    @Published var isSecondaryVisible: Bool = true
    @Published var isAgentPanelVisible: Bool = false
    @Published var showAttachmentsInTree: Bool = true
    @Published var activeModal: ActiveModal?
    @Published var quickLookModalURL: URL?

    // MARK: - Search
    @Published var searchQuery: String = ""
    @Published var searchResults: [SearchMatch] = []
    @Published var isSearchFocused: Bool = false

    // MARK: - Persistent AI Chat Sessions (Backed by ChatStore)
    @Published var allMarkdownPaths: [String] = []
    @Published var chatSessions: [ChatSession] = []
    @Published var selectedSessionID: UUID?
    @Published var chatSearchQuery: String = ""
    @Published var isChatContextRailVisible: Bool = true
    @Published var aiSettings: AIModelSettings = .default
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
    private var streamingTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var watcherDebounceTask: Task<Void, Never>?
    private var pendingWatcherPaths: Set<String> = []
    private var suppressWatcherUntil: Date = .distantPast
    private var selectionGeneration: Int = 0
    private var workspaceGeneration: Int = 0

    private let recentWorkspacesKey = "cn.melonkid.melondoc.recentWorkspaces"
    private let customAgentCommandKey = "cn.melonkid.melondoc.customAgentCommand"
    private let themeIDKey = "cn.melonkid.melondoc.themeID"
    private let aiSettingsKey = "cn.melonkid.melondoc.aiSettings"
    private var initialDocOverride: String?

    init() {
        loadPreferences()
        seedDefaultThreads()

        let args = CommandLine.arguments
        if let paneIdx = args.firstIndex(of: "--pane"), paneIdx + 1 < args.count {
            if args[paneIdx + 1].lowercased() == "document" {
                mainPane = .document
            }
        }
        if let themeIdx = args.firstIndex(of: "--theme"), themeIdx + 1 < args.count,
           let parsedTheme = BDMThemeID(rawValue: args[themeIdx + 1])
        {
            themeID = parsedTheme
            MelonTheme.active = parsedTheme.theme
        }
        if let docIdx = args.firstIndex(of: "--doc"), docIdx + 1 < args.count {
            initialDocOverride = args[docIdx + 1]
            mainPane = .document
        }
        if args.contains("--split") {
            isSplitPreviewMode = true
            mainPane = .document
        }
        if let modeIdx = args.firstIndex(of: "--mode"), modeIdx + 1 < args.count {
            switch args[modeIdx + 1].lowercased() {
            case "edit", "bdm":
                canvasMode = .bdmEdit
                mainPane = .document
            case "source":
                canvasMode = .source
                mainPane = .document
            default:
                canvasMode = .reader
            }
        }

        if let initial = resolveInitialWorkspaceURL() {
            openWorkspace(url: initial)
        }
    }

    // MARK: - Computed Helpers

    var theme: BDMTheme { themeID.theme }

    func setTheme(_ newThemeID: BDMThemeID) {
        themeID = newThemeID
        MelonTheme.active = newThemeID.theme
        UserDefaults.standard.set(newThemeID.rawValue, forKey: themeIDKey)
        for window in NSApp.windows {
            window.backgroundColor = newThemeID.theme.nsPaperBg
        }
    }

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

    /// Live-parsed document used by the Right Preview pane when Left-Source / Right-Preview split mode is active.
    var livePreviewDocument: BDMDocument? {
        guard let doc = currentDocument else { return nil }
        if isSplitPreviewMode && sourceDraftText != doc.rawText {
            return BDMParser.parse(sourceDraftText, relativePath: doc.relativePath)
        }
        return doc
    }

    var level1Folders: [WorkspaceNode] {
        nodes.filter { $0.isDirectory }
    }

    var rootFiles: [WorkspaceNode] {
        nodes.filter { !$0.isDirectory }
    }

    var scopedSecondaryNodes: [WorkspaceNode] {
        switch secondaryScope {
        case .allDocuments:
            return nodes
        case .rootDocuments:
            return rootFiles
        case .folder(let relPath):
            return nodes.first(where: { $0.isDirectory && $0.relativePath == relPath })?.children ?? []
        }
    }

    var secondaryHeaderTitle: String {
        if mainPane == .chat {
            return "最近对话"
        }
        switch secondaryScope {
        case .allDocuments: return "全部文档"
        case .rootDocuments: return "根目录文档"
        case .folder(let relPath): return (relPath as NSString).lastPathComponent
        }
    }

    func selectLevel1Scope(_ scope: SecondaryScope) {
        secondaryScope = scope
        isSecondaryVisible = true
        if mainPane == .chat {
            mainPane = .document
        }
    }

    func toggleSplitPreviewMode() {
        if mainPane == .chat {
            openCurrentOrFirstDocument()
        }
        if isSplitPreviewMode {
            commitSourceModeIfNeeded()
            isSplitPreviewMode = false
        } else {
            editingBlockID = nil
            sourceDraftText = currentDocument?.rawText ?? ""
            canvasMode = .reader
            isSplitPreviewMode = true
        }
    }

    // MARK: - Pane & Mode Switching

    func showChatPane() {
        if mainPane == .document && (canvasMode == .source || isSplitPreviewMode) {
            commitSourceModeIfNeeded()
        }
        mainPane = .chat
    }

    func openCurrentOrFirstDocument() {
        if currentDocument != nil || selectedAttachmentURL != nil {
            mainPane = .document
        } else if let first = firstMarkdownInNodes(nodes) {
            selectDocument(relativePath: first, recordHistory: true)
        }
    }

    func setCanvasMode(_ newMode: CanvasMode) {
        if isSplitPreviewMode {
            commitSourceModeIfNeeded()
            isSplitPreviewMode = false
        }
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
        if mainPane == .chat {
            openCurrentOrFirstDocument()
        }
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
                self.allMarkdownPaths = result.allMarkdownPaths
                self.chatSessions = result.chatSessions
                self.selectedSessionID = result.chatSessions.first?.id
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

                if let docOverride = self.initialDocOverride {
                    self.initialDocOverride = nil
                    self.selectDocument(relativePath: docOverride, recordHistory: true)
                }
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
            mainPane = .document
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
        if mainPane == .document && canvasMode == .source {
            commitSourceModeIfNeeded()
        }
        editingBlockID = nil
        selectedAttachmentURL = nil
        mainPane = .document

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
        @meta
        title: \(resolvedTitle)
        status: draft
        tags: \(resolvedTags)
        updated: \(today)

        @summary
        在此概述本文档的核心背景与结论，后续可交由 AI Agent 按块持续维护。

        @rule 核心纪律
        所有修改均保留本地纯文本 .md 为唯一事实源；Agent 变更将进入块级 Diff 审阅队列。

        @decision ADR-001 初始方案
        结论: 待补充
        理由: 待补充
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
                self.mainPane = .document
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

    // MARK: - Persistent ChatSession Management (ChatStore + OpenAI SSE + Local BDM Fallback)

    var activeChatSession: ChatSession? {
        guard let id = selectedSessionID else { return chatSessions.first }
        return chatSessions.first(where: { $0.id == id }) ?? chatSessions.first
    }

    var filteredChatSessions: [ChatSession] {
        let q = chatSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return chatSessions }
        return chatSessions.filter { session in
            session.title.localizedCaseInsensitiveContains(q)
                || session.lastMessagePreview.localizedCaseInsensitiveContains(q)
        }
    }

    func saveAISettings(_ updated: AIModelSettings) {
        aiSettings = updated
        customAgentCommand = updated.customCLICommand
        UserDefaults.standard.set(updated.customCLICommand, forKey: customAgentCommandKey)
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: aiSettingsKey)
        }
        showToast("已保存 AI 模型配置")
    }

    func createNewChatSession() {
        let defaultDocs = allMarkdownPaths.prefix(1).map { $0 }
        let session = ChatSession(
            title: "新知识库对话",
            rolePrompt: "本地知识库维护专家，优先检索 FTS5 并通过 BDM v2.0 块级原子写入提交待审阅变更。",
            mountedDocs: Array(defaultDocs),
            messages: [],
            topics: [ChatTopic(title: "默认话题", messages: [])]
        )
        chatSessions.insert(session, at: 0)
        selectedSessionID = session.id
        mainPane = .chat
        persistSession(session)
    }

    func selectChatSession(_ session: ChatSession) {
        selectedSessionID = session.id
        mainPane = .chat
    }

    func renameChatSession(id: UUID, newTitle: String) {
        let cleaned = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let idx = chatSessions.firstIndex(where: { $0.id == id }) else { return }
        chatSessions[idx].title = cleaned
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    func deleteChatSession(id: UUID) {
        chatSessions.removeAll { $0.id == id }
        if selectedSessionID == id {
            selectedSessionID = chatSessions.first?.id
        }
        Task { await worker.deleteChatSession(id: id) }
    }

    func clearCurrentChatMessages() {
        guard let idx = activeSessionIndex else { return }
        chatSessions[idx].messages = []
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    func updateActiveRolePrompt(_ prompt: String) {
        guard let idx = activeSessionIndex else { return }
        chatSessions[idx].rolePrompt = prompt
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    func mountDocumentInActiveChat(_ relativePath: String) {
        guard let idx = activeSessionIndex else { return }
        if !chatSessions[idx].mountedDocs.contains(relativePath) {
            chatSessions[idx].mountedDocs.append(relativePath)
            chatSessions[idx].updatedAt = Date()
            persistSession(chatSessions[idx])
        }
    }

    func unmountDocumentInActiveChat(_ relativePath: String) {
        guard let idx = activeSessionIndex else { return }
        chatSessions[idx].mountedDocs.removeAll { $0 == relativePath }
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    func saveCurrentMessagesAsTopic(title: String) {
        guard let idx = activeSessionIndex else { return }
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let topicTitle = cleaned.isEmpty ? "话题 \(chatSessions[idx].topics.count + 1)" : cleaned
        let topic = ChatTopic(title: topicTitle, messages: chatSessions[idx].messages)
        chatSessions[idx].topics.append(topic)
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
        showToast("已保存话题「\(topicTitle)」")
    }

    func switchToTopic(_ topic: ChatTopic) {
        guard let idx = activeSessionIndex else { return }
        chatSessions[idx].messages = topic.messages
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    func stopStreamingChat() {
        streamingTask?.cancel()
        streamingTask = nil
        isAgentRunning = false
    }

    func sendPersistentChatMessage() {
        let prompt = agentInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        agentInputText = ""

        if activeChatSession == nil {
            createNewChatSession()
        }
        guard let idx = activeSessionIndex else { return }

        if chatSessions[idx].title == "新知识库对话" {
            chatSessions[idx].title = String(prompt.prefix(20))
        }
        let userMsg = ChatMessage(role: .user, content: prompt)
        chatSessions[idx].messages.append(userMsg)
        chatSessions[idx].updatedAt = Date()
        let sessionSnapshot = chatSessions[idx]
        bumpSessionToTop(sessionSnapshot.id)
        persistSession(sessionSnapshot)

        // 1. OpenAI-compatible SSE Streaming API if configured
        if aiSettings.isAPIConfigured {
            runOpenAIStreamingReply(sessionID: sessionSnapshot.id, prompt: prompt)
            return
        }

        // 2. Custom Local CLI Agent if configured
        if aiSettings.isCLIConfigured {
            runCustomCLIForChatSession(sessionID: sessionSnapshot.id, command: aiSettings.customCLICommand, prompt: prompt)
            return
        }

        // 3. Built-in Local FTS5 Search + Real BDM v2.0 Block Maintenance
        runLocalKnowledgeBaseChatReply(sessionID: sessionSnapshot.id, prompt: prompt)
    }

    private var activeSessionIndex: Int? {
        guard let id = selectedSessionID ?? chatSessions.first?.id else { return nil }
        return chatSessions.firstIndex(where: { $0.id == id })
    }

    private func bumpSessionToTop(_ id: UUID) {
        guard let idx = chatSessions.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        let item = chatSessions.remove(at: idx)
        chatSessions.insert(item, at: 0)
    }

    private func persistSession(_ session: ChatSession) {
        Task { await worker.saveChatSession(session) }
    }

    private func runOpenAIStreamingReply(sessionID: UUID, prompt: String) {
        let settings = aiSettings
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        let rolePrompt = chatSessions[idx].rolePrompt
        let mountedPaths = chatSessions[idx].mountedDocs
        let historyPairs = chatSessions[idx].messages.map { ($0.role.rawValue, $0.content) }

        let assistantMsg = ChatMessage(role: .assistant, content: "")
        let assistantMsgID = assistantMsg.id
        chatSessions[idx].messages.append(assistantMsg)
        isAgentRunning = true

        streamingTask?.cancel()
        streamingTask = Task {
            let mountedContents = await worker.readMountedDocsContent(paths: mountedPaths)
            var fullSystem = rolePrompt
            if !mountedContents.isEmpty {
                fullSystem += "\n\n以下是当前挂载的本地知识库 BDM 文档内容：\n"
                for (path, content) in mountedContents {
                    let clipped = String(content.prefix(6000))
                    fullSystem += "\n--- FILE: \(path) ---\n\(clipped)\n"
                }
            }

            do {
                try await AIChatService.streamCompletion(
                    settings: settings,
                    systemPrompt: fullSystem,
                    history: historyPairs
                ) { token in
                    await self.appendStreamingToken(token, sessionID: sessionID, messageID: assistantMsgID)
                }
            } catch is CancellationError {
                // User stopped streaming cleanly
            } catch {
                if let sIdx = self.chatSessions.firstIndex(where: { $0.id == sessionID }),
                   let mIdx = self.chatSessions[sIdx].messages.firstIndex(where: { $0.id == assistantMsgID })
                {
                    let old = self.chatSessions[sIdx].messages[mIdx]
                    let errLine = "请求失败：\(error.localizedDescription)"
                    let nextContent = old.content.isEmpty ? errLine : "\(old.content)\n\n\(errLine)"
                    self.chatSessions[sIdx].messages[mIdx] = ChatMessage(
                        id: old.id,
                        role: old.role,
                        content: nextContent,
                        timestamp: old.timestamp,
                        diffRefs: old.diffRefs
                    )
                }
            }

            self.isAgentRunning = false
            self.streamingTask = nil
            if let sIdx = self.chatSessions.firstIndex(where: { $0.id == sessionID }) {
                self.chatSessions[sIdx].updatedAt = Date()
                self.persistSession(self.chatSessions[sIdx])
            }
        }
    }

    private func appendStreamingToken(_ token: String, sessionID: UUID, messageID: UUID) {
        guard let sIdx = chatSessions.firstIndex(where: { $0.id == sessionID }),
              let mIdx = chatSessions[sIdx].messages.firstIndex(where: { $0.id == messageID })
        else { return }
        let old = chatSessions[sIdx].messages[mIdx]
        chatSessions[sIdx].messages[mIdx] = ChatMessage(
            id: old.id,
            role: old.role,
            content: old.content + token,
            timestamp: old.timestamp,
            diffRefs: old.diffRefs
        )
    }

    private func runCustomCLIForChatSession(sessionID: UUID, command: String, prompt: String) {
        guard let workspacePath = workspaceURL?.path else { return }
        let currentRelPath = activeChatSession?.mountedDocs.first ?? selectedRelativePath ?? ""
        isAgentRunning = true

        streamingTask?.cancel()
        streamingTask = Task.detached { [weak self] in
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
                outputText = combined.isEmpty ? "本地 CLI 命令已完成（exit \(process.terminationStatus)）。" : combined
            } catch {
                outputText = "无法启动本地 CLI 命令：\(error.localizedDescription)"
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isAgentRunning = false
                if let sIdx = self.chatSessions.firstIndex(where: { $0.id == sessionID }) {
                    self.chatSessions[sIdx].messages.append(ChatMessage(role: .assistant, content: outputText))
                    self.chatSessions[sIdx].updatedAt = Date()
                    self.persistSession(self.chatSessions[sIdx])
                }
            }
        }
    }

    private func runLocalKnowledgeBaseChatReply(sessionID: UUID, prompt: String) {
        isAgentRunning = true
        let mountedDocs = activeChatSession?.mountedDocs ?? []
        let includeAttachments = showAttachmentsInTree

        Task {
            // Check if user asked to update a block (e.g., "更新", "修改", "ADR", "decision")
            let wantsUpdate = prompt.contains("更新") || prompt.contains("修改") || prompt.localizedCaseInsensitiveContains("update")
            if wantsUpdate {
                let targetPath = mountedDocs.first ?? selectedRelativePath ?? allMarkdownPaths.first ?? "架构决策记录.md"
                markSelfWriteSuppression()
                do {
                    let docPayload = try await worker.readDocumentAndReview(relativePath: targetPath)
                    let targetBlock = docPayload.document.blocks.first(where: { $0.kind == .decision })
                        ?? docPayload.document.blocks.first(where: { $0.kind == .summary })
                        ?? docPayload.document.blocks.first

                    if let targetBlock {
                        let newBody: String
                        if targetBlock.kind == .decision {
                            newBody = """
                            结论: 采用三栏布局、单页多主题渲染与无闭标签 BDM v2.0 `@block` 极简语法。
                            理由: 兼顾高频 AI 对话检索、零干扰书刊阅读与精准块级原子维护（响应指令：\(prompt)）。
                            """
                        } else {
                            newBody = "\(targetBlock.content)\n\n（Agent 按指令更新：\(prompt)）"
                        }

                        let (updatedPayload, updatedBlock, tree) = try await worker.updateBlock(
                            relativePath: targetPath,
                            blockID: targetBlock.id,
                            content: newBody,
                            updateBaseline: false,
                            includeAttachments: includeAttachments
                        )
                        self.nodes = tree.nodes
                        self.allPendingReviews = tree.pendingReviews
                        self.allMarkdownPaths = tree.allMarkdownPaths
                        if self.selectedRelativePath == targetPath {
                            self.currentDocument = updatedPayload.document
                            self.currentReviewState = updatedPayload.reviewState
                            self.sourceDraftText = updatedPayload.document.rawText
                        }

                        let diffRef = ChatBlockDiffRef(
                            relativePath: targetPath,
                            blockID: updatedBlock.id,
                            summary: "已原子更新 \(updatedBlock.id)，保留基线快照等待审阅"
                        )
                        let replyText = """
                        已完成检查，并按 BDM v2.0 规范原子更新了 `\(targetPath)`：

                        1. 定位到 **\(targetPath)** 的 `@\(updatedBlock.id)` 块。
                        2. 保留基线快照并写入最新内容：

                        ```bdm
                        \(updatedBlock.openingTag)
                        \(updatedBlock.content)
                        ```
                        """
                        self.appendAssistantReply(sessionID: sessionID, content: replyText, diffRefs: [diffRef])
                        self.isAgentRunning = false
                        return
                    }
                } catch {
                    // Fall through to FTS5 search
                }
            }

            // Otherwise run real SQLite FTS5 search across the local workspace
            let matches = await worker.search(query: prompt, limit: 5)
            let reply: String
            let diffRefs: [ChatBlockDiffRef]

            if !matches.isEmpty {
                let bulletLines = matches.enumerated().map { idx, m in
                    "\(idx + 1). **\(m.title)** (`\(m.relativePath)` · `\(m.blockID)`): \(m.snippet)"
                }.joined(separator: "\n")
                reply = """
                在本地知识库中检索到 **\(matches.count)** 条与「\(prompt)」相关的片段：

                \(bulletLines)

                如需让 AI 自动修改其中某个语义块，可以直接说「帮我更新 ADR-002 结论」，或在右上角 ⚙️ 配置 OpenAI 兼容 API 进行流式对话。
                """
                diffRefs = []
            } else {
                let pending = self.allPendingReviews
                if !pending.isEmpty {
                    let refs = pending.flatMap { review in
                        review.pendingEntries.prefix(2).map { entry in
                            ChatBlockDiffRef(
                                relativePath: review.relativePath,
                                blockID: entry.blockID,
                                summary: "待审阅变更"
                            )
                        }
                    }
                    reply = "未检索到与「\(prompt)」直接匹配的片段。当前空间共有 **\(self.totalPendingCount)** 处待审阅变更，你可以在下方直接处理，或点击右上角 ⚙️ 接入大模型 API："
                    diffRefs = refs
                } else {
                    reply = "未在本地 FTS5 索引中找到与「\(prompt)」直接匹配的片段。\n\n你可以：\n1. 输入文档关键词（如 `FTS5`、`BDM`、`ADR`、`布鲁姆`）检索知识库。\n2. 说「帮我更新架构决策记录」测试 BDM v2.0 块级原子写入与粉红审批流。\n3. 点击右上角 ⚙️ 配置 OpenAI 兼容 API（Base URL + API Key + Model）开启实时流式问答。"
                    diffRefs = []
                }
            }

            self.appendAssistantReply(sessionID: sessionID, content: reply, diffRefs: diffRefs)
            self.isAgentRunning = false
        }
    }

    private func appendAssistantReply(sessionID: UUID, content: String, diffRefs: [ChatBlockDiffRef]) {
        guard let idx = chatSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        chatSessions[idx].messages.append(
            ChatMessage(role: .assistant, content: content, diffRefs: diffRefs)
        )
        chatSessions[idx].updatedAt = Date()
        persistSession(chatSessions[idx])
    }

    // MARK: - AI Chat & Quick Workspace Actions

    func startNewAgentThread() {
        let thread = AgentThread(
            title: "新知识库对话",
            relativeTimeLabel: "刚刚",
            messages: [
                AgentMessage(
                    role: .assistant,
                    text: "已连接到当前知识库空间。你可以直接提问检索文档、汇总待审阅变更，或让 Agent 原子更新某个文档块。"
                )
            ]
        )
        agentThreads.insert(thread, at: 0)
        selectedThreadID = thread.id
        mainPane = .chat
    }

    func selectAgentThread(_ thread: AgentThread) {
        selectedThreadID = thread.id
        mainPane = .chat
    }

    func runQuickSummaryPendingChanges() {
        let reviews = allPendingReviews
        if reviews.isEmpty {
            appendToActiveThread(
                userText: "总结空间待审阅变更",
                assistantText: "当前空间「\(workspaceName)」共有 0 处待审阅变更，所有文档均已与基线同步。点击「模拟 Agent 更新文档块」可立即体验块级 Diff 审阅。"
            )
            return
        }

        let refs: [AgentDocumentRef] = reviews.flatMap { review in
            review.pendingEntries.map { entry in
                AgentDocumentRef(
                    relativePath: review.relativePath,
                    title: review.relativePath,
                    blockID: entry.blockID,
                    badge: "\(entry.blockID) · 待审阅",
                    snippet: (entry.currentBlock ?? entry.baselineBlock)?.content ?? "",
                    isPendingDiff: true
                )
            }
        }

        appendToActiveThread(
            userText: "总结空间待审阅变更",
            assistantText: "当前空间共有 \(reviews.count) 篇文档、\(totalPendingCount) 处块级变更待审阅。点击下方卡片可直接定位并审阅：",
            references: refs
        )
    }

    func runQuickSearchArchitectureDecisions() {
        isAgentRunning = true
        appendMessageToActiveThread(AgentMessage(role: .user, text: "检索架构决策"))

        Task {
            let matches = await worker.search(query: "ADR", limit: 6)
            let fallbackMatches = matches.isEmpty ? await worker.search(query: "架构", limit: 6) : matches
            self.isAgentRunning = false

            if fallbackMatches.isEmpty {
                self.appendMessageToActiveThread(
                    AgentMessage(role: .assistant, text: "未在当前空间检索到与架构决策匹配的片段。")
                )
                return
            }

            let refs = fallbackMatches.map { match in
                AgentDocumentRef(
                    relativePath: match.relativePath,
                    title: match.title,
                    blockID: match.blockID,
                    badge: match.blockID,
                    snippet: match.snippet,
                    isPendingDiff: false
                )
            }
            self.appendMessageToActiveThread(
                AgentMessage(
                    role: .assistant,
                    text: "在当前知识库中检索到 \(refs.count) 条架构决策相关片段，点击任意卡片可直达对应段落：",
                    references: refs
                )
            )
        }
    }

    func simulateAgentUpdateDecision(switchToDocument: Bool = true) {
        guard let path = selectedRelativePath ?? firstMarkdownInNodes(nodes) else {
            showToast("请先打开包含文档的知识库")
            return
        }
        if switchToDocument {
            mainPane = .document
            isAgentPanelVisible = true
        }
        let targetBlock = currentDocument?.blocks.first(where: { $0.kind == .decision })
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        let updatedContent = """
        标题: ADR-001 原生阅读画布与 AI 块级协同
        结论: 默认以 AI 对话为入口，点击文档进入纯净阅读模式，按需切换 BDM 编辑或 ⌘E 源码模式；CLI / MCP 块级原子写入并进入 Diff 审阅。
        理由: 兼顾高频 AI 对话检索、零干扰阅读与精准块级维护，避免静默覆盖。
        """

        Task {
            do {
                let payload: WorkspaceWorker.DocumentPayload
                let blockID: String
                let tree: WorkspaceWorker.TreeAndReviews

                if let existing = targetBlock, path == self.selectedRelativePath {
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
                    let docPayload = try await worker.readDocumentAndReview(relativePath: path)
                    if let existing = docPayload.document.blocks.first(where: { $0.kind == .decision }) {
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
                }

                self.selectedRelativePath = payload.document.relativePath
                self.currentDocument = payload.document
                self.sourceDraftText = payload.document.rawText
                self.currentReviewState = payload.reviewState
                self.nodes = tree.nodes
                self.allPendingReviews = tree.pendingReviews
                if switchToDocument {
                    self.scrollToBlock(blockID)
                }

                let ref = AgentDocumentRef(
                    relativePath: payload.document.relativePath,
                    title: payload.document.title,
                    blockID: blockID,
                    badge: "\(blockID) · 待审阅",
                    snippet: "已更新决策结论并保留基线快照，点击前往审阅（接受 / 还原）",
                    isPendingDiff: true
                )

                self.appendToActiveThread(
                    userText: "模拟 Agent 更新文档块",
                    assistantText: "已原子更新 `\(payload.document.relativePath)` 的 `\(blockID)` 块并保留基线快照。点击下方卡片进入阅读画布审阅：",
                    affectedPath: payload.document.relativePath,
                    affectedBlockID: blockID,
                    references: [ref]
                )
                self.showToast("Agent 已更新 \(blockID)，待审阅")
            } catch {
                self.showToast("模拟更新失败：\(error.localizedDescription)")
            }
        }
    }

    func simulateAgentAppendLog() {
        guard let path = selectedRelativePath ?? firstMarkdownInNodes(nodes) else {
            showToast("请先打开一篇文档")
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = formatter.string(from: Date())
        let entryLine = "\(stamp): AI Agent 巡检完成，校验了 BDM 块结构并补充审阅记录。"
        let existingLog = currentDocument?.blocks.last(where: { $0.kind == .log })
        let includeAttachments = showAttachmentsInTree
        markSelfWriteSuppression()

        Task {
            do {
                let payload: WorkspaceWorker.DocumentPayload
                let blockID: String
                let tree: WorkspaceWorker.TreeAndReviews

                if let logBlock = existingLog, path == self.selectedRelativePath {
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

                let ref = AgentDocumentRef(
                    relativePath: payload.document.relativePath,
                    title: payload.document.title,
                    blockID: blockID,
                    badge: "\(blockID) · 待审阅",
                    snippet: entryLine,
                    isPendingDiff: true
                )

                self.appendToActiveThread(
                    userText: "补充巡检日志",
                    assistantText: "已将最新巡检日志写入 `\(blockID)`，等待你的块级审阅：",
                    affectedPath: payload.document.relativePath,
                    affectedBlockID: blockID,
                    references: [ref]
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

        if prompt.contains("待审阅") || prompt.contains("变更") || prompt.localizedCaseInsensitiveContains("diff") {
            runQuickSummaryPendingChanges()
            return
        }
        if prompt.localizedCaseInsensitiveContains("decision") || prompt.contains("更新") {
            simulateAgentUpdateDecision(switchToDocument: mainPane == .document)
            return
        }
        if prompt.localizedCaseInsensitiveContains("log") || prompt.contains("日志") {
            simulateAgentAppendLog()
            return
        }

        // Default local workspace FTS5 search + clickable document cards
        isAgentRunning = true
        appendMessageToActiveThread(AgentMessage(role: .user, text: prompt))

        Task {
            let matches = await worker.search(query: prompt, limit: 6)
            self.isAgentRunning = false

            if !matches.isEmpty {
                let refs = matches.map { match in
                    AgentDocumentRef(
                        relativePath: match.relativePath,
                        title: match.title,
                        blockID: match.blockID,
                        badge: match.blockID,
                        snippet: match.snippet,
                        isPendingDiff: false
                    )
                }
                self.appendMessageToActiveThread(
                    AgentMessage(
                        role: .assistant,
                        text: "在当前知识库中找到 \(refs.count) 条与「\(prompt)」相关的片段，点击卡片可直接打开文档：",
                        references: refs
                    )
                )
            } else {
                self.appendMessageToActiveThread(
                    AgentMessage(
                        role: .assistant,
                        text: "未检索到与「\(prompt)」直接匹配的本地片段。你可以尝试输入文档关键词（如 `FTS5`、`BDM`、`ADR`），或在右上角终端图标配置外部 CLI Agent。"
                    )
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
                    let prevPane = self.mainPane
                    self.selectDocument(relativePath: path, recordHistory: false)
                    self.mainPane = prevPane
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
        affectedBlockID: String? = nil,
        references: [AgentDocumentRef] = []
    ) {
        appendMessageToActiveThread(AgentMessage(role: .user, text: userText))
        appendMessageToActiveThread(
            AgentMessage(
                role: .assistant,
                text: assistantText,
                affectedPath: affectedPath,
                affectedBlockID: affectedBlockID,
                references: references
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
        if agentThreads[idx].title == "新知识库对话" && message.role == .user {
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
                AgentMessage(role: .user, text: "帮我检查当前知识库中的核心架构决策与存储引擎设计。"),
                AgentMessage(
                    role: .assistant,
                    text: "已索引本地空间文档（支持最多三级目录）。你可以点击下方卡片直达文档阅读，或在底部输入关键词检索、下达块级维护指令：",
                    references: [
                        AgentDocumentRef(
                            relativePath: "架构决策记录.md",
                            title: "架构决策记录（ADR）",
                            blockID: "decision#0",
                            badge: "ADR",
                            snippet: "ADR-001 本地纯文本目录作为唯一事实源 · 原生 Swift 零依赖"
                        ),
                        AgentDocumentRef(
                            relativePath: "研究/架构/FTS5分词与索引.md",
                            title: "FTS5 分词与索引",
                            blockID: "summary#0",
                            badge: "2级目录",
                            snippet: "本地 SQLite3 FTS5 派生缓存与中文前缀检索设计"
                        )
                    ]
                )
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
        if let rawTheme = UserDefaults.standard.string(forKey: themeIDKey),
           let savedTheme = BDMThemeID(rawValue: rawTheme)
        {
            themeID = savedTheme
            MelonTheme.active = savedTheme.theme
        }
        customAgentCommand = UserDefaults.standard.string(forKey: customAgentCommandKey) ?? ""
        if let data = UserDefaults.standard.data(forKey: aiSettingsKey),
           let saved = try? JSONDecoder().decode(AIModelSettings.self, from: data)
        {
            aiSettings = saved
        } else {
            aiSettings.customCLICommand = customAgentCommand
        }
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

    private func firstMarkdownInNodes(_ nodes: [WorkspaceNode]) -> String? {
        for node in nodes {
            if !node.isDirectory && node.isMarkdown { return node.relativePath }
            if let children = node.children, let found = firstMarkdownInNodes(children) { return found }
        }
        return nil
    }
}
