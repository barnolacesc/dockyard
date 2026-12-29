// ABOUTME: Watches directory trees for coalesced file events on the main queue.
// ABOUTME: A nil batch means events were lost and cached paths cannot be trusted.

import Darwin
import Foundation

final class DirectoryWatcher {
    private final class Handler: Sendable {
        let deliver: @MainActor @Sendable ([String]?) -> Void

        init(_ deliver: @escaping @MainActor @Sendable ([String]?) -> Void) {
            self.deliver = deliver
        }
    }

    private var stream: FSEventStreamRef?

    @MainActor
    init?(
        paths: [String],
        since: FSEventStreamEventId,
        onChange: @escaping @MainActor @Sendable ([String]?) -> Void
    ) {
        let handler = Handler(onChange)
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(handler).toOpaque()
        context.retain = { pointer in
            guard let pointer else { return nil }
            return UnsafeRawPointer(Unmanaged<Handler>.fromOpaque(pointer).retain().toOpaque())
        }
        context.release = { pointer in
            if let pointer { Unmanaged<Handler>.fromOpaque(pointer).release() }
        }

        let flags = UInt32(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents |
                kFSEventStreamCreateFlagWatchRoot
        )
        guard !paths.isEmpty, let stream = withExtendedLifetime(handler, {
            FSEventStreamCreate(nil, Self.callback, &context, paths as CFArray, since, 0.25, flags)
        }) else { return nil }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
            return nil
        }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        stop()
    }

    private static let callback: FSEventStreamCallback = {
        _, context, count, rawPaths, flags, _ in
        guard let context else { return }
        let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
        let paths = unsafeBitCast(rawPaths, to: NSArray.self)
        let lost = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged |
            kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped)
        var batch: [String]? = []
        for index in 0 ..< count {
            if flags[index] & lost != 0 || count > 4096 {
                batch = nil
                break
            }
            if flags[index] & UInt32(kFSEventStreamEventFlagHistoryDone) == 0,
               let path = paths[index] as? String
            {
                batch?.append(path)
            }
        }
        if batch?.isEmpty == true { return }
        MainActor.assumeIsolated { handler.deliver(batch) }
    }
}
