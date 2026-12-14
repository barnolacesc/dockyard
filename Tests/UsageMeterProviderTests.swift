// ABOUTME: Tests for usage meter provider selection and cycling.
// ABOUTME: Keeps sidebar usage meter routing deterministic across agent changes.

@testable import Dockyard
import XCTest

final class UsageMeterProviderTests: XCTestCase {
    func testMeterNamesAndIconsFollowTheSelectedProvider() {
        XCTAssertEqual(UsageMeterProvider.codex.codingCLI.iconAssetName, "openai")
        for provider in UsageMeterProvider.allCases {
            XCTAssertEqual(provider.displayName, provider.codingCLI.displayName)
            XCTAssertEqual(UsageMeterProvider.preferred(for: provider.codingCLI), provider)
        }
    }

    func testPreferredProviderMapsSupportedCodingCLIs() {
        XCTAssertEqual(UsageMeterProvider.preferred(for: .claude), .claude)
        XCTAssertEqual(UsageMeterProvider.preferred(for: .codex), .codex)
        XCTAssertEqual(UsageMeterProvider.preferred(for: .agy), .agy)
        XCTAssertNil(UsageMeterProvider.preferred(for: .opencode))
        XCTAssertNil(UsageMeterProvider.preferred(for: .pi))
    }

    func testCyclingWrapsThroughAvailableProviders() {
        let providers: [UsageMeterProvider] = [.claude, .codex, .agy]

        XCTAssertEqual(cycledUsageMeterProvider(current: .claude, available: providers, direction: 1), .codex)
        XCTAssertEqual(cycledUsageMeterProvider(current: .codex, available: providers, direction: 1), .agy)
        XCTAssertEqual(cycledUsageMeterProvider(current: .agy, available: providers, direction: 1), .claude)
        XCTAssertEqual(cycledUsageMeterProvider(current: .claude, available: providers, direction: -1), .agy)
    }

    func testResolvedSelectionUsesPreferredProviderWhenItChanges() {
        let selection = resolvedUsageMeterProvider(
            current: .claude,
            preferred: .codex,
            previousPreferred: .claude,
            available: [.claude, .codex]
        )

        XCTAssertEqual(selection, .codex)
    }

    func testResolvedSelectionKeepsManualSelectionWhenPreferredDoesNotChange() {
        let selection = resolvedUsageMeterProvider(
            current: .codex,
            preferred: .claude,
            previousPreferred: .claude,
            available: [.claude, .codex]
        )

        XCTAssertEqual(selection, .codex)
    }

    func testResolvedSelectionFallsBackWhenCurrentUnavailable() {
        let selection = resolvedUsageMeterProvider(
            current: .codex,
            preferred: .claude,
            previousPreferred: .claude,
            available: [.claude]
        )

        XCTAssertEqual(selection, .claude)
    }

    func testDisplayStateShowsDataWhenSelectedProviderHasData() {
        XCTAssertEqual(usageMeterDisplayState(selectedHasData: true, providerCount: 1), .data)
        XCTAssertEqual(usageMeterDisplayState(selectedHasData: true, providerCount: 2), .data)
    }

    func testDisplayStateKeepsSwitcherVisibleWhenSelectedProviderHasNoDataButOthersExist() {
        // Regression: switching to a provider with no data yet must not hide the switcher,
        // otherwise the user is stranded and cannot switch back.
        XCTAssertEqual(usageMeterDisplayState(selectedHasData: false, providerCount: 2), .placeholder)
    }

    func testDisplayStateHiddenWhenNoDataAndOnlyOneProvider() {
        XCTAssertEqual(usageMeterDisplayState(selectedHasData: false, providerCount: 1), .hidden)
    }
}
