import CoreServices
import Foundation

/// Notification payload emitted when files inside a watched workspace directory change.
public struct WorkspaceFileEvent: Sendable, Equatable {
    /// Relative paths (from workspace root) of changed files/directories.
    public let relativePaths: [String]
    public let timestamp: Date

    public init(relativePaths: [String], timestamp: Date = Date()) {
        self.relativePaths = relativePaths
        self.timestamp = timestamp
    }
}

/// Watches a local workspace directory recursively using macOS FSEvents.
///
/// Design guarantees:
/// - Strictly ignores `.git`, `.melon-doc`, hidden files/folders, SQLite WAL/SHM files, and atomic `.tmp.` files.
/// - Coalesces and debounces rapid bursts off the main thread on a dedicated serial utility queue.
/// - Never holds a lock across `FSEventStreamStop`/`Invalidate`/`Release` or handler callbacks (deadlock-free).
public final class DirectoryWatcher: @unchecked Sendable {
    public let rootURL: URL
    public let latency: CFTimeInterval

    private let queue = DispatchQueue(label: "cn.melonkid.melondoc.directorywatcher", qos: .utility)
    private let stateLock = NSLock()
    private var streamRef: FSEventStreamRef?
    private var handler: (@Sendable (WorkspaceFileEvent) -> Void)?
    private let standardizedRootPath: String
    private let rawRootPath: String

    // Accessed exclusively on `queue`
    private var pendingPaths: Set<String> = []
    private var debounceWorkItem: DispatchWorkItem?

    public init(rootURL: URL, latency: CFTimeInterval = 0.25) {
        let standardized = rootURL.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        self.rootURL = resolved
        self.standardizedRootPath = resolved.path.hasSuffix("/") ? resolved.path : resolved.path + "/"
        self.rawRootPath = standardized.path.hasSuffix("/") ? standardized.path : standardized.path + "/"
        self.latency = max(0.05, latency)
    }

    deinit {
        stop()
    }

    /// Starts watching the directory tree and invokes `handler` on debounced file-system changes.
    public func start(handler: @escaping @Sendable (WorkspaceFileEvent) -> Void) {
        stop()

        stateLock.lock()
        self.handler = handler
        stateLock.unlock()

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientInfo, numEvents, eventPaths, _, _ in
            guard let clientInfo else { return }
            let watcher = Unmanaged<DirectoryWatcher>.fromOpaque(clientInfo).takeUnretainedValue()
            let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
            var rawPaths: [String] = []
            rawPaths.reserveCapacity(numEvents)
            for i in 0..<numEvents {
                if let ptr = CFArrayGetValueAtIndex(cfArray, i) {
                    let cfStr = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue()
                    rawPaths.append(cfStr as String)
                }
            }
            watcher.handleRawPathsOnQueue(rawPaths)
        }

        let pathsToWatch = [rootURL.path] as CFArray
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagFileEvents
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)

        stateLock.lock()
        self.streamRef = stream
        stateLock.unlock()
    }

    /// Stops watching and releases the underlying FSEventStream safely without lock inversion.
    public func stop() {
        stateLock.lock()
        let streamToStop = streamRef
        streamRef = nil
        handler = nil
        stateLock.unlock()

        // Release FSEventStream OUTSIDE stateLock to prevent AB-BA deadlock with callbacks on `queue`.
        if let stream = streamToStop {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }

        queue.async { [weak self] in
            self?.debounceWorkItem?.cancel()
            self?.debounceWorkItem = nil
            self?.pendingPaths.removeAll()
        }
    }

    /// Extracts a clean relative path if it is a user-visible non-ignored file inside `rootURL`.
    internal func filterRelativePath(_ rawPath: String) -> String? {
        let rel: String
        if rawPath.hasPrefix(standardizedRootPath) {
            rel = String(rawPath.dropFirst(standardizedRootPath.count))
        } else if rawPath.hasPrefix(rawRootPath) {
            rel = String(rawPath.dropFirst(rawRootPath.count))
        } else {
            let resolved = URL(fileURLWithPath: rawPath).resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved.hasPrefix(standardizedRootPath) else { return nil }
            rel = String(resolved.dropFirst(standardizedRootPath.count))
        }

        guard !rel.isEmpty else { return nil }

        let components = rel.split(separator: "/")
        // Ignore hidden files/folders (including .git, .melon-doc, .DS_Store, .<file>.tmp.<uuid>)
        if components.contains(where: { $0.hasPrefix(".") }) {
            return nil
        }

        // Defense-in-depth: ignore SQLite artifacts and temp files anywhere
        let lower = rel.lowercased()
        if lower.hasSuffix(".sqlite")
            || lower.hasSuffix(".sqlite-wal")
            || lower.hasSuffix(".sqlite-shm")
            || lower.contains(".tmp.")
        {
            return nil
        }

        return rel
    }

    // Runs exclusively on `queue`
    private func handleRawPathsOnQueue(_ rawPaths: [String]) {
        var addedAny = false
        for raw in rawPaths {
            if let rel = filterRelativePath(raw) {
                pendingPaths.insert(rel)
                addedAny = true
            }
        }
        guard addedAny else { return }

        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.flushPendingOnQueue()
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + latency, execute: work)
    }

    // Runs exclusively on `queue`
    private func flushPendingOnQueue() {
        debounceWorkItem = nil
        guard !pendingPaths.isEmpty else { return }
        let paths = pendingPaths.sorted()
        pendingPaths.removeAll()

        stateLock.lock()
        let currentHandler = handler
        stateLock.unlock()

        currentHandler?(WorkspaceFileEvent(relativePaths: paths))
    }
}
