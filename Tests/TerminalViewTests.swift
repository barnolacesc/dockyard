// ABOUTME: Tests for terminal input coordinate conversion and Ghostty callback lifecycle safety.
// ABOUTME: Verifies mouse translation and ensures async callbacks never dereference freed views.

import Cocoa
import XCTest
@testable import Dockyard

@MainActor
private final class FakeTerminalSurfaceTarget: NSObject, TerminalSurfaceLifecycleTarget {
    var hasLiveSurface: Bool
    var closedCount = 0

    init(hasLiveSurface: Bool = true) {
        self.hasLiveSurface = hasLiveSurface
        super.init()
    }

    func surfaceClosed() {
        closedCount += 1
    }
}

@MainActor
final class TerminalViewTests: XCTestCase {
    func testGhosttyMousePointFlipsYAxis() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))

        let point = TerminalView.ghosttyMousePoint(from: NSPoint(x: 25, y: 30), in: view)

        XCTAssertEqual(point.x, 25)
        XCTAssertEqual(point.y, 90)
    }

    func testScheduleSurfaceCloseIgnoresDeallocatedView() {
        var queuedBlock: (@MainActor @Sendable () -> Void)?
        weak var weakTarget: FakeTerminalSurfaceTarget?

        autoreleasepool {
            let target = FakeTerminalSurfaceTarget(hasLiveSurface: true)
            weakTarget = target
            let userdata = Unmanaged.passUnretained(target).toOpaque()
            scheduleTerminalSurfaceClose(userdata, as: FakeTerminalSurfaceTarget.self) { block in
                queuedBlock = block
            }
        }

        XCTAssertNil(weakTarget, "Target should be deallocated before the queued close callback runs")
        XCTAssertNotNil(queuedBlock)
        queuedBlock?()
    }

    func testScheduleSurfaceCloseIgnoresDestroyedSurface() {
        var queuedBlock: (@MainActor @Sendable () -> Void)?
        let target = FakeTerminalSurfaceTarget(hasLiveSurface: true)
        let userdata = Unmanaged.passUnretained(target).toOpaque()

        scheduleTerminalSurfaceClose(userdata, as: FakeTerminalSurfaceTarget.self) { block in
            queuedBlock = block
        }

        target.hasLiveSurface = false
        queuedBlock?()

        XCTAssertEqual(target.closedCount, 0)
    }

    func testScheduleSurfaceCloseNotifiesLiveView() {
        var queuedBlock: (@MainActor @Sendable () -> Void)?
        let target = FakeTerminalSurfaceTarget(hasLiveSurface: true)
        let userdata = Unmanaged.passUnretained(target).toOpaque()

        scheduleTerminalSurfaceClose(userdata, as: FakeTerminalSurfaceTarget.self) { block in
            queuedBlock = block
        }

        queuedBlock?()

        XCTAssertEqual(target.closedCount, 1)
    }

    func testScheduleSurfaceActionSkipsDeallocatedAndDestroyedViews() {
        var queuedForDeallocated: (@MainActor @Sendable () -> Void)?
        weak var weakTarget: FakeTerminalSurfaceTarget?
        var actionCount = 0

        autoreleasepool {
            let target = FakeTerminalSurfaceTarget(hasLiveSurface: true)
            weakTarget = target
            scheduleTerminalSurfaceAction(
                for: target,
                enqueue: { queuedForDeallocated = $0 },
                action: { _ in actionCount += 1 }
            )
        }

        XCTAssertNil(weakTarget)
        queuedForDeallocated?()
        XCTAssertEqual(actionCount, 0)

        var queuedForDestroyed: (@MainActor @Sendable () -> Void)?
        let destroyed = FakeTerminalSurfaceTarget(hasLiveSurface: true)
        scheduleTerminalSurfaceAction(
            for: destroyed,
            enqueue: { queuedForDestroyed = $0 },
            action: { _ in actionCount += 1 }
        )
        destroyed.hasLiveSurface = false
        queuedForDestroyed?()
        XCTAssertEqual(actionCount, 0)

        var queuedForLive: (@MainActor @Sendable () -> Void)?
        let live = FakeTerminalSurfaceTarget(hasLiveSurface: true)
        scheduleTerminalSurfaceAction(
            for: live,
            enqueue: { queuedForLive = $0 },
            action: { _ in actionCount += 1 }
        )
        queuedForLive?()
        XCTAssertEqual(actionCount, 1)
    }
}
