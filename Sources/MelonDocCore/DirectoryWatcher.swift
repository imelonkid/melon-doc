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

/// Watches a local workspace directory recursively using macOS FSEvents,
/// automatically filtering out `.git/`, `.melon-doc/`, and hidden files.
public final class DirectoryWatcher: @unchecked Sendable {
    public let rootURL: URL
    public let latency: CFTimeInterval

    private let queue = DispatchQueue(label: "cn.melonkid.melondoc.directorywatcher", qos: .utility)
    private let lock = NSLock()
    private var streamRef: FSEventStreamRef?
    private var handler: (@Sendable (WorkspaceFileEvent) -> Void)?
    private let standardizedRootPath: String

    public init(rootURL: URL, latency: CFTimeInterval = 0.25) {
        let resolved = rootURL.resolvingSymlinksInPath().standardizedFileURL
        self.rootURL = resolved
        self.standardizedRootPath = resolved.path.hasSuffix("/") ? resolved.path : resolved.path + "/"
        self.latency = latency
    }

    deinit {
        stop()
    }

    /// Starts watching the directory tree and invokes `handler` on file-system changes.
    public func start(handler: @escaping @Sendable (WorkspaceFileEvent) -> Void) {
        lock.lock()
        defer { lock.unlock() }

        stopLocked()
        self.handler = handler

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
            watcher.handleRawPaths(rawPaths)
        }

        let pathsToWatch = [rootURL.path] as CFArray
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagNoDefer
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
        self.streamRef = stream
    }

    /// Stops watching and releases the underlying FSEventStream.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        stopLocked()
    }

    private func stopLocked() {
        if let stream = streamRef {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            streamRef = nil
        }
        handler = nil
    }

    private func handleRawPaths(_ rawPaths: [String]) {
        var filtered: [String] = []
        var seen = Set<String>()

        for raw in rawPaths {
            let resolved = URL(fileURLWithPath: raw).resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved.hasPrefix(standardizedRootPath) else { continue }
            let rel = String(resolved.dropFirst(standardizedRootPath.count))
            guard !rel.isEmpty else { continue }

            // Ignore hidden files/folders, .git, .melon-doc, and temp atomic rename files
            let components = rel.split(separator: "/")
            if components.contains(where: { $0.hasPrefix(".") }) {
                continue
            }

            if seen.insert(rel).inserted {
                filtered.append(rel)
            }
        }

        guard !filtered.isEmpty else { return }

        lock.lock()
        let currentHandler = handler
        lock.unlock()

        currentHandler?(WorkspaceFileEvent(relativePaths: filtered))
    }
}
