// ABOUTME: Unit tests for GlobalTerminalState, persistence, clamping, and surface cache lifecycle.

@testable import Dockyard
import Foundation
import SwiftUI
import XCTest

/// Test suite validating global terminal state, persistence, geometry, and surface cache lifecycles.
final class GlobalTerminalTests: XCTestCase {
    @MainActor
    func testWorkstreamRemovalRevokesRespawnWithoutEvictingSibling() {
        let cache = TerminalSurfaceCache()
        let removed = UUID()
        let sibling = UUID()
        cache.registerTestSurface(for: removed)
        cache.registerTestSurface(for: sibling)
        cache.respawnableIDs = [removed, sibling]

        cache.removeWorkstreamSurfaces(for: removed)

        XCTAssertFalse(cache.isSurfaceCached(for: removed))
        XCTAssertFalse(cache.respawnableIDs.contains(removed))
        XCTAssertTrue(cache.isSurfaceCached(for: sibling))
        XCTAssertTrue(cache.respawnableIDs.contains(sibling))
    }

    private var testDefaults: UserDefaults!
    private let suiteName = "GlobalTerminalTestsSuite"

    override func setUp() {
        super.setUp()
        testDefaults = UserDefaults(suiteName: suiteName)
        testDefaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: suiteName)
        testDefaults = nil
        super.tearDown()
    }

    // MARK: - State & Working Directory Tests

    /// Tests that a freshly initialized GlobalTerminalState starts closed, unminimized, and without a surface ID.
    @MainActor
    func testInitialStateIsClosed() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertFalse(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertNil(state.surfaceID)
        XCTAssertNil(state.position)
    }

    /// Tests that the default working directory for the global terminal is the user's home directory.
    @MainActor
    func testInitialWorkingDirectoryIsHomeDirectory() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(state.workingDirectory, FileManager.default.homeDirectoryForCurrentUser.path)
        XCTAssertEqual(GlobalTerminalState.defaultWorkingDirectory, FileManager.default.homeDirectoryForCurrentUser.path)
    }

    // MARK: - Lifecycle Tests (Open, Minimize, Restore, Close)

    /// Tests that opening the global terminal generates a valid surface ID and marks state as open and unminimized.
    @MainActor
    func testOpenCreatesSurfaceID() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()

        XCTAssertTrue(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertNotNil(state.surfaceID)
    }

    /// Tests that minimizing the global terminal retains the existing surface ID and shell process.
    @MainActor
    func testMinimizePreservesSurfaceID() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let originalID = state.surfaceID

        state.minimize()

        XCTAssertTrue(state.isOpen)
        XCTAssertTrue(state.isMinimized)
        XCTAssertEqual(state.surfaceID, originalID)
    }

    /// Tests that restoring a minimized global terminal keeps the same surface ID.
    @MainActor
    func testRestorePreservesSurfaceID() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let originalID = state.surfaceID

        state.minimize()
        state.restore()

        XCTAssertTrue(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertEqual(state.surfaceID, originalID)
    }

    /// Tests cycling through open, minimize, and restore via toggle.
    @MainActor
    func testToggleCyclesStates() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        // Closed -> Open
        state.toggle()
        XCTAssertTrue(state.isOpen)
        XCTAssertFalse(state.isMinimized)

        let surfaceID = state.surfaceID

        // Open -> Minimized
        state.toggle()
        XCTAssertTrue(state.isOpen)
        XCTAssertTrue(state.isMinimized)
        XCTAssertEqual(state.surfaceID, surfaceID)

        // Minimized -> Restored
        state.toggle()
        XCTAssertTrue(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertEqual(state.surfaceID, surfaceID)
    }

    /// Tests that closing destroys the surface, evicts it from the cache, and a subsequent open creates a new session.
    @MainActor
    func testCloseDestroysSurfaceAndNextOpenUsesNewSession() throws {
        let cache = TerminalSurfaceCache()
        let state = GlobalTerminalState(userDefaults: testDefaults)

        state.open(surfaceCache: cache)
        let firstSurfaceID = try XCTUnwrap(state.surfaceID)
        cache.registerTestSurface(for: firstSurfaceID)

        XCTAssertTrue(cache.isSurfaceCached(for: firstSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(firstSurfaceID))

        state.close(surfaceCache: cache)
        XCTAssertFalse(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertNil(state.surfaceID)
        XCTAssertFalse(cache.isSurfaceCached(for: firstSurfaceID))
        XCTAssertFalse(cache.alwaysVisibleSurfaceIDs.contains(firstSurfaceID))

        // Opening again generates a new UUID and registers a fresh session
        state.open(surfaceCache: cache)
        let secondSurfaceID = try XCTUnwrap(state.surfaceID)
        XCTAssertTrue(state.isOpen)
        XCTAssertNotEqual(secondSurfaceID, firstSurfaceID)
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(secondSurfaceID))

        cache.registerTestSurface(for: secondSurfaceID)
        XCTAssertTrue(cache.isSurfaceCached(for: secondSurfaceID))
        XCTAssertFalse(cache.isSurfaceCached(for: firstSurfaceID))
    }

    /// Tests that shell process termination cleans up surface ID, resets state, and evicts from cache.
    @MainActor
    func testProcessTerminatedResetsState() throws {
        let cache = TerminalSurfaceCache()
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open(surfaceCache: cache)
        let surfaceID = try XCTUnwrap(state.surfaceID)
        cache.registerTestSurface(for: surfaceID)

        XCTAssertTrue(cache.isSurfaceCached(for: surfaceID))

        state.handleProcessTerminated(surfaceCache: cache)

        XCTAssertFalse(state.isOpen)
        XCTAssertFalse(state.isMinimized)
        XCTAssertNil(state.surfaceID)
        XCTAssertFalse(cache.isSurfaceCached(for: surfaceID))
        XCTAssertFalse(cache.alwaysVisibleSurfaceIDs.contains(surfaceID))
    }

    // MARK: - Persistence Tests

    @MainActor
    func testAppKitPanelTeardownKeepsMinimizedTabsForRelaunch() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        let cache = TerminalSurfaceCache()
        state.open(surfaceCache: cache)
        let id = state.addNewTab(surfaceCache: cache)
        state.minimize(surfaceCache: cache)
        let expected = state.tabs
        let controller = GlobalTerminalWindowController()
        controller.setup(state: state, surfaceCache: cache)
        let panel = GlobalTerminalPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.delegate = controller
        panel.close()
        let restored = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertTrue(restored.isMinimized)
        XCTAssertEqual(restored.tabs, expected)
        XCTAssertEqual(restored.activeTabID, id)
    }

    @MainActor
    func testRestoresTabIdentityOrderAndSelectionWhileMinimized() throws {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let first = try XCTUnwrap(state.surfaceID)
        let second = state.addNewTab()
        let third = state.addNewTab()
        state.selectTab(second)
        state.minimize()

        let restored = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertTrue(restored.isMinimized)
        XCTAssertEqual(restored.tabs, [first, second, third])
        XCTAssertEqual(restored.surfaceID, second)
        restored.closeTab(second)
        restored.handleProcessTerminated(surfaceID: second)
        let remaining = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(remaining.tabs, [first, third])
        XCTAssertEqual(remaining.surfaceID, third)
        remaining.close()
        let closed = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertTrue(closed.tabs.isEmpty)
        XCTAssertFalse(closed.isOpen)
        closed.open()
        XCTAssertFalse(try restored.tabs.contains(XCTUnwrap(closed.surfaceID)))
    }

    @MainActor
    func testLegacyOrInvalidSnapshotGetsOneStableTabAndDuplicateIDsAreIgnored() throws {
        testDefaults.set(true, forKey: "dockyard.globalTerminal.isOpen")
        for data in [nil, Data("invalid".utf8), Data(repeating: 0, count: SidebarPersistence.maximumSnapshotBytes + 1)] {
            testDefaults.set(data, forKey: "dockyard.globalTerminal.tabs")
            let first = GlobalTerminalState(userDefaults: testDefaults)
            XCTAssertEqual(first.tabs.count, 1)
            XCTAssertEqual(GlobalTerminalState(userDefaults: testDefaults).tabs, first.tabs)
        }
        let id = UUID()
        let data = try JSONSerialization.data(withJSONObject: [
            "tabs": [id.uuidString, id.uuidString], "active": UUID().uuidString,
        ])
        testDefaults.set(data, forKey: "dockyard.globalTerminal.tabs")
        let normalized = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(normalized.tabs, [id])
        XCTAssertEqual(normalized.surfaceID, id)
    }

    /// Tests that custom panel position coordinates persist across state initializations.
    @MainActor
    func testPersistenceOfPosition() {
        let state1 = GlobalTerminalState(userDefaults: testDefaults)
        let customPos = CGPoint(x: 180, y: 220)
        state1.savePosition(customPos)

        let state2 = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(state2.position, customPos)
    }

    /// Tests that minimized state persists across state initializations.
    @MainActor
    func testPersistenceOfMinimizedState() {
        let state1 = GlobalTerminalState(userDefaults: testDefaults)
        state1.open()
        state1.minimize()

        let state2 = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertTrue(state2.isMinimized)
        XCTAssertTrue(state2.isOpen)
        XCTAssertNotNil(state2.surfaceID)
    }

    // MARK: - Clamping & Geometry Tests

    /// Tests that candidate panel positions outside window boundaries are clamped within padding bounds.
    func testClampedPositionWithinWindowBounds() {
        let windowSize = CGSize(width: 1200, height: 800)
        let panelSize = CGSize(width: 640, height: 400)
        let padding: CGFloat = 12

        // Normal inside point stays unchanged
        let normal = CGPoint(x: 100, y: 150)
        let clampedNormal = GlobalTerminalState.clampedPosition(normal, panelSize: panelSize, windowSize: windowSize, padding: padding)
        XCTAssertEqual(clampedNormal, normal)

        // Negative coordinates clamp to padding
        let negative = CGPoint(x: -50, y: -20)
        let clampedNegative = GlobalTerminalState.clampedPosition(negative, panelSize: panelSize, windowSize: windowSize, padding: padding)
        XCTAssertEqual(clampedNegative, CGPoint(x: padding, y: padding))

        // Exceeding bounds clamp to windowSize - panelSize - padding
        let exceeding = CGPoint(x: 1500, y: 1000)
        let clampedExceeding = GlobalTerminalState.clampedPosition(exceeding, panelSize: panelSize, windowSize: windowSize, padding: padding)
        let expectedX = windowSize.width - panelSize.width - padding
        let expectedY = windowSize.height - panelSize.height - padding
        XCTAssertEqual(clampedExceeding, CGPoint(x: expectedX, y: expectedY))
    }

    /// Tests that default initial position is placed near bottom-right inside visible window boundaries.
    func testDefaultPositionNearBottomRight() {
        let windowSize = CGSize(width: 1200, height: 800)
        let panelSize = CGSize(width: 640, height: 400)

        let defaultPos = GlobalTerminalState.defaultPosition(panelSize: panelSize, windowSize: windowSize)
        XCTAssertGreaterThan(defaultPos.x, 400)
        XCTAssertGreaterThan(defaultPos.y, 250)

        // Must be fully inside window bounds
        let clamped = GlobalTerminalState.clampedPosition(defaultPos, panelSize: panelSize, windowSize: windowSize)
        XCTAssertEqual(defaultPos, clamped)
    }

    /// Tests that panel dimensions downscale proportionally on smaller windows to fit within visible viewport.
    func testEffectivePanelSizeAdaptsToSmallWindows() {
        let largeWindow = CGSize(width: 1400, height: 900)
        let largePanelSize = GlobalTerminalState.effectivePanelSize(windowSize: largeWindow)
        XCTAssertEqual(largePanelSize.width, GlobalTerminalState.defaultWidth)
        XCTAssertEqual(largePanelSize.height, GlobalTerminalState.defaultHeight)

        let smallWindow = CGSize(width: 500, height: 300)
        let smallPanelSize = GlobalTerminalState.effectivePanelSize(windowSize: smallWindow)
        XCTAssertLessThanOrEqual(smallPanelSize.width, 500 - GlobalTerminalState.padding * 2)
        XCTAssertLessThanOrEqual(smallPanelSize.height, 300 - GlobalTerminalState.padding * 2)
    }

    // MARK: - Surface Cache Occlusion & Navigation Tests

    /// Tests that global terminal surface is tracked as always visible during occlusion updates.
    @MainActor
    func testGlobalSurfaceRemainsVisibleDuringOcclusionUpdates() {
        let cache = TerminalSurfaceCache()
        let globalSurfaceID = UUID()

        // Set global surface as always visible
        cache.setSurfaceAlwaysVisible(globalSurfaceID, isAlwaysVisible: true)
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))

        // Emulate workstream navigation: update occlusion with a different workstream's surface
        let workstreamSurfaceID = UUID()
        cache.updateOcclusion(visibleSurfaceIDs: [workstreamSurfaceID])

        // The global surface ID should still be tracked as always visible
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))

        // When minimized/hidden:
        cache.setSurfaceAlwaysVisible(globalSurfaceID, isAlwaysVisible: false)
        XCTAssertFalse(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))
    }

    /// Tests that the cached terminal surface survives switching between workstreams and root views.
    @MainActor
    func testCachedSurfaceRetainedAcrossWorkstreamAndRootViewNavigation() throws {
        let cache = TerminalSurfaceCache()
        let state = GlobalTerminalState(userDefaults: testDefaults)

        state.open(surfaceCache: cache)
        let globalSurfaceID = try XCTUnwrap(state.surfaceID)
        cache.registerTestSurface(for: globalSurfaceID)

        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))

        // Navigate to Workstream 1
        let ws1SurfaceID = UUID()
        cache.updateOcclusion(visibleSurfaceIDs: [ws1SurfaceID])
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))
        XCTAssertEqual(state.surfaceID, globalSurfaceID)

        // Navigate to Workstream 2
        let ws2SurfaceID = UUID()
        cache.updateOcclusion(visibleSurfaceIDs: [ws2SurfaceID])
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))
        XCTAssertEqual(state.surfaceID, globalSurfaceID)

        // Navigate to Root Screen (Settings, Help, or Project Overview with no active workstream terminal)
        cache.updateOcclusion(visibleSurfaceIDs: [])
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))
        XCTAssertEqual(state.surfaceID, globalSurfaceID)

        // Minimize global terminal while browsing root screens
        state.minimize(surfaceCache: cache)
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertFalse(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))

        // Switch to another workstream while minimized
        cache.updateOcclusion(visibleSurfaceIDs: [ws1SurfaceID])
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))

        // Restore global terminal
        state.restore(surfaceCache: cache)
        XCTAssertTrue(cache.isSurfaceCached(for: globalSurfaceID))
        XCTAssertTrue(cache.alwaysVisibleSurfaceIDs.contains(globalSurfaceID))
        XCTAssertEqual(state.surfaceID, globalSurfaceID)
    }

    // MARK: - View Hierarchy & Environment Tests

    /// Tests that FloatingTerminalPanel body evaluates cleanly when injected with TerminalSurfaceCache.
    @MainActor
    func testFloatingTerminalPanelRendersWithSurfaceCacheEnvironment() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        guard let surfaceID = state.surfaceID else {
            XCTFail("surfaceID should not be nil after open()")
            return
        }
        let cache = TerminalSurfaceCache()

        let panel = FloatingTerminalPanel(
            state: state,
            onClose: {},
            onMinimize: {}
        )
        .environmentObject(cache)

        let hosting = NSHostingView(rootView: panel)
        hosting.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        hosting.layout()
        XCTAssertFalse(hosting.subviews.isEmpty, "Hosting view should populate rendered subviews after layout")
    }

    // MARK: - Resizing & Geometry Tests

    /// Tests that custom panel size persists across state initializations.
    @MainActor
    func testPersistenceOfSize() {
        let state1 = GlobalTerminalState(userDefaults: testDefaults)
        let customSize = CGSize(width: 720, height: 480)
        state1.saveSize(customSize)

        let state2 = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(state2.size, customSize)
    }

    /// Tests that effective panel size respects custom size and clamps correctly.
    func testEffectivePanelSizeWithCustomSize() {
        let window = CGSize(width: 1200, height: 800)

        // Custom size within bounds
        let normalCustom = CGSize(width: 700, height: 500)
        let effectiveNormal = GlobalTerminalState.effectivePanelSize(windowSize: window, customSize: normalCustom)
        XCTAssertEqual(effectiveNormal, normalCustom)

        // Custom size exceeding window bounds clamps to available space
        let hugeCustom = CGSize(width: 2000, height: 1500)
        let effectiveHuge = GlobalTerminalState.effectivePanelSize(windowSize: window, customSize: hugeCustom)
        XCTAssertEqual(effectiveHuge.width, window.width - GlobalTerminalState.padding * 2)
        XCTAssertEqual(effectiveHuge.height, window.height - GlobalTerminalState.padding * 2)

        // Custom size below minimum clamps to minWidth and minHeight
        let tinyCustom = CGSize(width: 100, height: 100)
        let effectiveTiny = GlobalTerminalState.effectivePanelSize(windowSize: window, customSize: tinyCustom)
        XCTAssertEqual(effectiveTiny.width, GlobalTerminalState.minWidth)
        XCTAssertEqual(effectiveTiny.height, GlobalTerminalState.minHeight)
    }

    /// Tests resizing calculations for all four edges.
    func testCalculateResizedGeometryEdges() {
        let window = CGSize(width: 1200, height: 800)
        let basePos = CGPoint(x: 200, y: 150)
        let baseSize = CGSize(width: 600, height: 400)

        // 1. Right edge: expands width, position unchanged
        let rightGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .right,
            translation: CGSize(width: 50, height: 30),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(rightGeo.position, basePos)
        XCTAssertEqual(rightGeo.size.width, 650)
        XCTAssertEqual(rightGeo.size.height, 400)

        // 2. Bottom edge: expands height, position unchanged
        let bottomGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .bottom,
            translation: CGSize(width: 50, height: 60),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(bottomGeo.position, basePos)
        XCTAssertEqual(bottomGeo.size.width, 600)
        XCTAssertEqual(bottomGeo.size.height, 460)

        // 3. Left edge: drags right by 50 (shrinking width, moving x right)
        let leftGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .left,
            translation: CGSize(width: 50, height: 0),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(leftGeo.position, CGPoint(x: 250, y: 150))
        XCTAssertEqual(leftGeo.size.width, 550)
        XCTAssertEqual(leftGeo.size.height, 400)

        // 4. Top edge: drags down by 40 (shrinking height, moving y down)
        let topGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .top,
            translation: CGSize(width: 0, height: 40),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(topGeo.position, CGPoint(x: 200, y: 190))
        XCTAssertEqual(topGeo.size.width, 600)
        XCTAssertEqual(topGeo.size.height, 360)
    }

    /// Tests resizing calculations for all four corners.
    func testCalculateResizedGeometryCorners() {
        let window = CGSize(width: 1200, height: 800)
        let basePos = CGPoint(x: 200, y: 150)
        let baseSize = CGSize(width: 600, height: 400)

        // 1. Bottom-Right: expands both width and height, position unchanged
        let brGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .bottomRight,
            translation: CGSize(width: 80, height: 50),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(brGeo.position, basePos)
        XCTAssertEqual(brGeo.size, CGSize(width: 680, height: 450))

        // 2. Top-Left: shrinks both width and height, shifts origin right and down
        let tlGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .topLeft,
            translation: CGSize(width: 30, height: 20),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(tlGeo.position, CGPoint(x: 230, y: 170))
        XCTAssertEqual(tlGeo.size, CGSize(width: 570, height: 380))

        // 3. Top-Right: expands width (x unchanged), shrinks height (y shifted down)
        let trGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .topRight,
            translation: CGSize(width: 40, height: 25),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(trGeo.position, CGPoint(x: 200, y: 175))
        XCTAssertEqual(trGeo.size, CGSize(width: 640, height: 375))

        // 4. Bottom-Left: shrinks width (x shifted right), expands height (y unchanged)
        let blGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .bottomLeft,
            translation: CGSize(width: 35, height: 45),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window
        )
        XCTAssertEqual(blGeo.position, CGPoint(x: 235, y: 150))
        XCTAssertEqual(blGeo.size, CGSize(width: 565, height: 445))
    }

    /// Tests that resize clamping strictly respects minWidth, minHeight, and window boundaries.
    func testCalculateResizedGeometryEnforcesMinimumAndWindowBounds() {
        let window = CGSize(width: 1000, height: 700)
        let basePos = CGPoint(x: 100, y: 100)
        let baseSize = CGSize(width: 500, height: 350)
        let padding: CGFloat = 12

        // Shrinking past minWidth and minHeight
        let shrinkGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .bottomRight,
            translation: CGSize(width: -400, height: -300),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window,
            minWidth: 360,
            minHeight: 240,
            padding: padding
        )
        XCTAssertEqual(shrinkGeo.size.width, 360)
        XCTAssertEqual(shrinkGeo.size.height, 240)

        // Expanding past window boundaries
        let expandGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .bottomRight,
            translation: CGSize(width: 2000, height: 2000),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window,
            minWidth: 360,
            minHeight: 240,
            padding: padding
        )
        XCTAssertEqual(expandGeo.size.width, window.width - padding - basePos.x)
        XCTAssertEqual(expandGeo.size.height, window.height - padding - basePos.y)

        // Left handle dragging left past 0 clamps to padding
        let leftEdgeGeo = GlobalTerminalState.calculateResizedGeometry(
            handle: .left,
            translation: CGSize(width: -500, height: 0),
            basePosition: basePos,
            baseSize: baseSize,
            windowSize: window,
            minWidth: 360,
            minHeight: 240,
            padding: padding
        )
        XCTAssertEqual(leftEdgeGeo.position.x, padding)
        XCTAssertEqual(leftEdgeGeo.size.width, basePos.x + baseSize.width - padding)
    }

    // MARK: - Multi-Tab Management Tests

    /// Tests adding new tabs to the global terminal and activating them.
    @MainActor
    func testAddNewTabCreatesSecondTabAndSelectsIt() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()

        XCTAssertEqual(state.tabs.count, 1)
        let tab1 = state.tabs[0]
        XCTAssertEqual(state.activeTabID, tab1)

        let tab2 = state.addNewTab()
        XCTAssertEqual(state.tabs.count, 2)
        XCTAssertEqual(state.tabs, [tab1, tab2])
        XCTAssertEqual(state.activeTabID, tab2)
    }

    /// Tests closing a tab in the global terminal when multiple tabs exist.
    @MainActor
    func testCloseTabRemovesTabAndSelectsAdjacent() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()

        let tab1 = state.tabs[0]
        let tab2 = state.addNewTab()
        let tab3 = state.addNewTab()
        XCTAssertEqual(state.activeTabID, tab3)

        // Close tab3 (active, last): should activate tab2
        state.closeActiveTab()
        XCTAssertEqual(state.tabs, [tab1, tab2])
        XCTAssertEqual(state.activeTabID, tab2)
        XCTAssertTrue(state.isOpen)

        // Close tab1 (inactive): tab2 should remain active
        state.closeTab(tab1)
        XCTAssertEqual(state.tabs, [tab2])
        XCTAssertEqual(state.activeTabID, tab2)
        XCTAssertTrue(state.isOpen)
    }

    /// Tests that closing the last tab closes the global terminal panel.
    @MainActor
    func testCloseLastTabClosesTerminal() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()

        XCTAssertEqual(state.tabs.count, 1)
        state.closeActiveTab()

        XCTAssertTrue(state.tabs.isEmpty)
        XCTAssertNil(state.activeTabID)
        XCTAssertFalse(state.isOpen)
    }

    /// Tests cycling through tabs forward and backward.
    @MainActor
    func testSelectNextAndPreviousTab() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let tab1 = state.tabs[0]
        let tab2 = state.addNewTab()
        let tab3 = state.addNewTab()

        // Current: tab3 -> next -> tab1
        state.selectNextTab()
        XCTAssertEqual(state.activeTabID, tab1)

        // Current: tab1 -> next -> tab2
        state.selectNextTab()
        XCTAssertEqual(state.activeTabID, tab2)

        // Current: tab2 -> previous -> tab1
        state.selectPreviousTab()
        XCTAssertEqual(state.activeTabID, tab1)

        // Current: tab1 -> previous -> tab3
        state.selectPreviousTab()
        XCTAssertEqual(state.activeTabID, tab3)
    }

    /// Tests selecting a tab by index.
    @MainActor
    func testSelectTabAtIndex() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let tab1 = state.tabs[0]
        let tab2 = state.addNewTab()

        state.selectTabAtIndex(0)
        XCTAssertEqual(state.activeTabID, tab1)

        state.selectTabAtIndex(1)
        XCTAssertEqual(state.activeTabID, tab2)

        // Out-of-bounds index should be ignored
        state.selectTabAtIndex(99)
        XCTAssertEqual(state.activeTabID, tab2)
    }

    /// Tests that process termination on an individual tab closes only that tab.
    @MainActor
    func testHandleProcessTerminatedClosesOnlyTerminatedTab() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let tab1 = state.tabs[0]
        let tab2 = state.addNewTab()

        state.handleProcessTerminated(surfaceID: tab1)

        XCTAssertEqual(state.tabs, [tab2])
        XCTAssertEqual(state.activeTabID, tab2)
        XCTAssertTrue(state.isOpen)
    }

    /// Tests that process termination on the last remaining tab closes the terminal.
    @MainActor
    func testHandleProcessTerminatedOnLastTabClosesTerminal() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let tab1 = state.tabs[0]

        state.handleProcessTerminated(surfaceID: tab1)

        XCTAssertTrue(state.tabs.isEmpty)
        XCTAssertFalse(state.isOpen)
    }

    // MARK: - Bubble & Panel Constraints Tests

    /// Tests that freshly initialized bubble position defaults to the right edge at the bottom corner.
    @MainActor
    func testInitialBubblePositionIsBottomRight() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(state.bubblePosition.edge, .right)
        XCTAssertEqual(state.bubblePosition.fraction, 1.0)
    }

    /// Tests that saving a custom bubble position persists across state instances in UserDefaults.
    @MainActor
    func testSaveBubblePositionPersistsAcrossInstances() {
        let state1 = GlobalTerminalState(userDefaults: testDefaults)
        let customPos = BubblePosition(edge: .left, fraction: 0.42)
        state1.saveBubblePosition(customPos)

        let state2 = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(state2.bubblePosition.edge, .left)
        XCTAssertEqual(state2.bubblePosition.fraction, 0.42, accuracy: 0.001)
    }

    /// Tests resting origin calculation along the right, left, bottom, and top borders.
    func testRestingBubbleOriginEdges() {
        let container = CGSize(width: 1000, height: 700)
        let buttonSize: CGFloat = 36
        let padding: CGFloat = 16

        // Right edge
        let rightPos = BubblePosition(edge: .right, fraction: 1.0)
        let rightOrigin = GlobalTerminalState.restingBubbleOrigin(for: rightPos, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(rightOrigin.x, 1000 - buttonSize - padding)
        XCTAssertEqual(rightOrigin.y, 700 - buttonSize - padding)

        // Left edge: must inset below traffic lights (startY >= 48)
        let leftPos = BubblePosition(edge: .left, fraction: 0.0)
        let leftOrigin = GlobalTerminalState.restingBubbleOrigin(for: leftPos, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(leftOrigin.x, padding)
        XCTAssertEqual(leftOrigin.y, 48)

        // Bottom edge
        let bottomPos = BubblePosition(edge: .bottom, fraction: 0.5)
        let bottomOrigin = GlobalTerminalState.restingBubbleOrigin(for: bottomPos, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(bottomOrigin.y, 700 - buttonSize - padding)
        XCTAssertGreaterThan(bottomOrigin.x, padding)
        XCTAssertLessThan(bottomOrigin.x, 1000 - buttonSize - padding)

        // Top edge: must inset to the right of traffic lights (startX >= 80)
        let topPos = BubblePosition(edge: .top, fraction: 0.0)
        let topOrigin = GlobalTerminalState.restingBubbleOrigin(for: topPos, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(topOrigin.x, 80)
        XCTAssertEqual(topOrigin.y, 28)
    }

    /// Tests that dropped points correctly snap to the nearest window border.
    func testSnapBubbleToBorderClosestEdges() {
        let container = CGSize(width: 1000, height: 700)
        let buttonSize: CGFloat = 36
        let padding: CGFloat = 16

        // Dropped near the right border
        let nearRight = CGPoint(x: 950, y: 300)
        let snappedRight = GlobalTerminalState.snapBubbleToBorder(droppedPoint: nearRight, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(snappedRight.edge, .right)

        // Dropped near the left border
        let nearLeft = CGPoint(x: 30, y: 300)
        let snappedLeft = GlobalTerminalState.snapBubbleToBorder(droppedPoint: nearLeft, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(snappedLeft.edge, .left)

        // Dropped near the bottom border
        let nearBottom = CGPoint(x: 500, y: 660)
        let snappedBottom = GlobalTerminalState.snapBubbleToBorder(droppedPoint: nearBottom, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(snappedBottom.edge, .bottom)

        // Dropped near the top border
        let nearTop = CGPoint(x: 500, y: 40)
        let snappedTop = GlobalTerminalState.snapBubbleToBorder(droppedPoint: nearTop, in: container, buttonSize: buttonSize, padding: padding)
        XCTAssertEqual(snappedTop.edge, .top)
    }

    /// Tests that clampPanelFrame guarantees the floating panel remains strictly inside the main window frame.
    func testClampPanelFrameGuaranteesInsideMainWindow() {
        let mainFrame = NSRect(x: 100, y: 100, width: 1200, height: 800)
        let padding: CGFloat = 12

        // Frame completely inside remains unchanged
        let insideFrame = NSRect(x: 200, y: 200, width: 640, height: 400)
        let clampedInside = GlobalTerminalState.clampPanelFrame(insideFrame, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedInside, insideFrame)

        // Frame exceeding left boundary clamps to minX + padding
        let exceedingLeft = NSRect(x: 50, y: 200, width: 640, height: 400)
        let clampedLeft = GlobalTerminalState.clampPanelFrame(exceedingLeft, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedLeft.origin.x, mainFrame.minX + padding)

        // Frame exceeding right boundary clamps to maxX - width - padding
        let exceedingRight = NSRect(x: 900, y: 200, width: 640, height: 400)
        let clampedRight = GlobalTerminalState.clampPanelFrame(exceedingRight, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedRight.origin.x, mainFrame.maxX - 640 - padding)

        // Frame exceeding bottom boundary clamps to minY + padding
        let exceedingBottom = NSRect(x: 200, y: 50, width: 640, height: 400)
        let clampedBottom = GlobalTerminalState.clampPanelFrame(exceedingBottom, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedBottom.origin.y, mainFrame.minY + padding)

        // Frame exceeding top boundary clamps to maxY - height - padding
        let exceedingTop = NSRect(x: 200, y: 600, width: 640, height: 400)
        let clampedTop = GlobalTerminalState.clampPanelFrame(exceedingTop, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedTop.origin.y, mainFrame.maxY - 400 - padding)

        // Oversized frame scales down to fit within main window
        let oversized = NSRect(x: 50, y: 50, width: 1400, height: 900)
        let clampedOversized = GlobalTerminalState.clampPanelFrame(oversized, inside: mainFrame, padding: padding)
        XCTAssertEqual(clampedOversized.width, mainFrame.width - padding * 2)
        XCTAssertEqual(clampedOversized.height, mainFrame.height - padding * 2)
        XCTAssertEqual(clampedOversized.origin.x, mainFrame.minX + padding)
        XCTAssertEqual(clampedOversized.origin.y, mainFrame.minY + padding)
    }

    @MainActor
    func testEmptyTitleBarAndMinimizeAcceptFirstClickWithoutTakingFocus() throws {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        let panel = GlobalTerminalPanel(
            contentRect: NSRect(x: 100, y: 100, width: 640, height: 400),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        let content = FloatingTerminalPanel(state: state, onClose: {}, onMinimize: {})
            .environmentObject(TerminalSurfaceCache())
        let host = FloatingTerminalHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
        host.layoutSubtreeIfNeeded()

        let parent = try XCTUnwrap(host.superview)
        func hit(_ x: CGFloat) -> NSView? {
            host.hitTest(parent.convert(NSPoint(x: x, y: host.bounds.height - 16), from: nil))
        }
        let handle = try XCTUnwrap(hit(host.bounds.midX) as? WindowDragHandle.DragView)
        XCTAssertTrue(handle.acceptsFirstMouse(for: nil))
        XCTAssertFalse(handle.needsPanelToBecomeKey)
        XCTAssertFalse(handle.mouseDownCanMoveWindow)

        // The minimize button sits one control to the left of the close button.
        let minimize = try XCTUnwrap(hit(host.bounds.width - DesignSpacing.lg - 22 - DesignSpacing.xs - 11))
        XCTAssertFalse(minimize is WindowDragHandle.DragView)
        XCTAssertTrue(minimize.acceptsFirstMouse(for: nil))
        XCTAssertFalse(minimize.needsPanelToBecomeKey)
    }

    @MainActor
    func testTitleBarDragReversesAtBoundsAndPersistsOnlyOnRelease() throws {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        let controller = GlobalTerminalWindowController()
        controller.setup(state: state, surfaceCache: TerminalSurfaceCache())
        let main = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        let panel = GlobalTerminalPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 280),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        panel.delegate = controller
        panel.dragContainer = main
        let handle = WindowDragHandle.DragView()
        panel.contentView = handle
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: panel.convertPoint(fromScreen: CGPoint(x: x, y: y)),
                modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
        }
        let move = Notification(name: NSWindow.didMoveNotification, object: panel)
        try handle.mouseDown(with: mouse(.leftMouseDown, 200, 360))
        try handle.mouseUp(with: mouse(.leftMouseUp, 200, 360))
        XCTAssertNil(state.position, "A click without movement must not overwrite the default position")

        try handle.mouseDown(with: mouse(.leftMouseDown, 200, 360))
        for offset in 1 ... 120 {
            try handle.mouseDragged(with: mouse(.leftMouseDragged, 200 + CGFloat(offset), 360))
            controller.windowDidMove(move)
        }
        XCTAssertEqual(panel.frame.origin, CGPoint(x: 220, y: 100))
        try handle.mouseDragged(with: mouse(.leftMouseDragged, 2000, -1000))
        let edge = main.frame.insetBy(dx: GlobalTerminalState.padding, dy: GlobalTerminalState.padding)
        XCTAssertEqual(panel.frame.maxX, edge.maxX)
        XCTAssertEqual(panel.frame.minY, edge.minY)
        try handle.mouseDragged(with: mouse(.leftMouseDragged, 1999, -999))
        XCTAssertEqual(panel.frame.maxX, edge.maxX - 1)
        XCTAssertEqual(panel.frame.minY, edge.minY + 1)
        XCTAssertNil(state.position)
        XCTAssertNil(GlobalTerminalState(userDefaults: testDefaults).position)

        try handle.mouseUp(with: mouse(.leftMouseUp, 1998, -998))
        XCTAssertFalse(panel.isDraggingTitleBar)
        XCTAssertEqual(panel.frame.maxX, edge.maxX - 2)
        XCTAssertEqual(panel.frame.minY, edge.minY + 2)
        XCTAssertEqual(state.position, panel.frame.origin)
        XCTAssertEqual(GlobalTerminalState(userDefaults: testDefaults).position, panel.frame.origin)
    }

    /// Tests that GlobalTerminalPanel enforces key-readiness and remains visible in foreground when Dockyard deactivates.
    @MainActor
    func testGlobalTerminalPanelStaysInForegroundWhenDeactivated() {
        let panel = GlobalTerminalPanel(
            contentRect: NSRect(x: 100, y: 100, width: 640, height: 400),
            styleMask: [.titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.becomesKeyOnlyIfNeeded)
        XCTAssertTrue(panel.canBecomeKey, "Floating terminal panel must be able to become key for keyboard input")
        XCTAssertFalse(panel.canBecomeMain, "Floating terminal panel should not become main window")
        XCTAssertFalse(panel.hidesOnDeactivate, "Floating terminal panel must not hide when app loses focus")

        // Ensure hidesOnDeactivate cannot be accidentally overridden back to true
        panel.hidesOnDeactivate = true
        XCTAssertFalse(panel.hidesOnDeactivate, "hidesOnDeactivate must remain false even if explicitly assigned")

        panel.isFloatingPanel = true
        XCTAssertFalse(panel.hidesOnDeactivate, "isFloatingPanel mutation must not re-enable hidesOnDeactivate")
    }

    // MARK: - Tab Rename & Alert Badge Tests

    @MainActor
    func testClickOnMinimizedAlertOnlyAcknowledgesTheTargetAndNeverReopensClosedShells() throws {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let first = try XCTUnwrap(state.activeTabID)
        let second = state.addNewTab()
        state.minimize()
        state.markTabAlerted(first)
        state.markTabAlerted(second)
        XCTAssertTrue(state.revealTabForAlert(first))
        XCTAssertFalse(state.isMinimized)
        XCTAssertEqual(state.activeTabID, first)
        XCTAssertEqual(state.alertedTabIDs, [second])
        state.closeTab(first)
        state.minimize()
        XCTAssertFalse(state.revealTabForAlert(first))
        XCTAssertTrue(state.isMinimized)
        XCTAssertEqual(state.activeTabID, second)
        state.close()
        XCTAssertFalse(state.revealTabForAlert(second))
        XCTAssertTrue(state.tabs.isEmpty)
        XCTAssertFalse(state.isOpen)
    }

    @MainActor
    func testTerminalAlertNavigationUsesTheSavedTabAndNeverTargetsANativeBrowser() {
        let cache = TerminalSurfaceCache()
        let owner = UUID()
        let terminal = UUID()
        let agentBrowser = UUID()
        let browser = UUID()
        let snapshot = WorkspaceTabSnapshot(
            tabs: [.agent, .terminal(terminal), .agentBrowser(agentBrowser), .browser(browser)],
            terminalCount: 1, browserCount: 2, activeTab: .agent, browserTitles: [:],
            terminalTitles: [terminal: "Logs"], runStarted: false, runStoppedManually: false
        )
        cache.saveTabSnapshot(for: owner, snapshot: snapshot)
        XCTAssertEqual(cache.terminalTab(for: terminal, in: owner)?.title, "Logs")
        XCTAssertEqual(cache.terminalTab(for: terminal, in: owner)?.tab, .terminal(terminal))
        XCTAssertEqual(cache.terminalTab(for: agentBrowser, in: owner)?.tab, .agentBrowser(agentBrowser))
        XCTAssertNil(cache.terminalTab(for: browser, in: owner))
        XCTAssertNil(cache.terminalTab(for: terminal, in: UUID()))

        // A saved layout alone must never recreate a terminal or run a command.
        XCTAssertFalse(cache.requestTerminalAlert(terminal, in: owner))
        XCTAssertFalse(cache.requestTerminalAlert(derivedUUID(from: owner, salt: "env-run-0"), in: owner))
        XCTAssertNil(cache.pendingActiveTab(for: owner))
        XCTAssertNil(cache.consumeRunConsoleRequest(for: owner))
    }

    @MainActor
    func testRenameTabTrimsPersistsAndResetsWhenEmpty() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let firstID = state.tabs[0]
        XCTAssertEqual(state.displayTitle(for: firstID), NSLocalizedString("Global Terminal", comment: ""))

        state.renameTab(firstID, to: "  Deploy  ")
        XCTAssertEqual(state.customTabNames[firstID], "Deploy")
        XCTAssertEqual(state.displayTitle(for: firstID), "Deploy")

        let secondID = state.addNewTab()
        XCTAssertEqual(state.displayTitle(for: secondID), "\(NSLocalizedString("Terminal", comment: "")) 2")

        // Reloading from UserDefaults restores custom tab names.
        let reloaded = GlobalTerminalState(userDefaults: testDefaults)
        XCTAssertEqual(reloaded.customTabNames[firstID], "Deploy")
        XCTAssertEqual(reloaded.displayTitle(for: firstID), "Deploy")
        XCTAssertNil(reloaded.customTabNames[secondID])

        // Whitespace-only rename clears the custom name and restores the default title.
        reloaded.renameTab(firstID, to: "   ")
        XCTAssertNil(reloaded.customTabNames[firstID])
        XCTAssertEqual(reloaded.displayTitle(for: firstID), "\(NSLocalizedString("Terminal", comment: "")) 1")

        // Renaming an unknown tab ID is ignored.
        let unknownID = UUID()
        reloaded.renameTab(unknownID, to: "Ignored")
        XCTAssertNil(reloaded.customTabNames[unknownID])
    }

    @MainActor
    func testAlertedTabsAndCustomNamesClearOnSelectCloseAndReset() {
        let state = GlobalTerminalState(userDefaults: testDefaults)
        state.open()
        let firstID = state.tabs[0]
        let secondID = state.addNewTab()
        state.renameTab(firstID, to: "Logs")
        state.renameTab(secondID, to: "Server")

        state.markTabAlerted(firstID)
        XCTAssertTrue(state.hasUnreadAlerts)
        XCTAssertEqual(state.alertedTabIDs, [firstID])

        // Unknown tab ID cannot be marked alerted.
        state.markTabAlerted(UUID())
        XCTAssertEqual(state.alertedTabIDs, [firstID])

        // Selecting a tab clears its alert.
        state.selectTab(firstID)
        XCTAssertFalse(state.hasUnreadAlerts)

        // Closing a tab clears its custom name and alert state.
        state.markTabAlerted(secondID)
        state.closeTab(secondID)
        XCTAssertNil(state.customTabNames[secondID])
        XCTAssertFalse(state.alertedTabIDs.contains(secondID))

        // Restoring a minimized panel clears the active tab's alert.
        state.minimize()
        state.markTabAlerted(firstID)
        XCTAssertTrue(state.hasUnreadAlerts)
        state.restore()
        XCTAssertFalse(state.hasUnreadAlerts)

        // Closing all tabs clears everything.
        state.markTabAlerted(firstID)
        state.close()
        XCTAssertTrue(state.customTabNames.isEmpty)
        XCTAssertTrue(state.alertedTabIDs.isEmpty)
        XCTAssertFalse(state.hasUnreadAlerts)
    }
}
