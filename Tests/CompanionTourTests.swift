// ABOUTME: Companion walkthroughs must never start a browser or change ownership or notification settings.

@testable import Dockyard
import Foundation
import XCTest

@MainActor
final class CompanionTourTests: XCTestCase {
    func testCompanionWalkthroughsArePassiveAndLocalized() throws {
        let entries = WhatsNewCatalog.releases.flatMap(\.entries)
            .filter { $0.tourFlowID?.hasPrefix("companion-") == true }
        XCTAssertTrue(entries.contains { $0.tourFlowID == CompanionBrowserFlow.id })
        XCTAssertTrue(entries.contains { $0.tourFlowID == CompanionHandoffFlow.id })

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for code in ["en", "ca"] {
            let url = root.appendingPathComponent("Localization/\(code).lproj/Localizable.strings")
            let data = try Data(contentsOf: url)
            let strings = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            for entry in entries {
                let id = try XCTUnwrap(entry.tourFlowID)
                let flow = try XCTUnwrap(TourFlowCatalog.make(flowID: id))
                XCTAssertEqual(flow.id, id)
                XCTAssertGreaterThan(flow.steps.count, 1)
                XCTAssertEqual(Set(flow.steps.map(\.id)).count, flow.steps.count)
                for step in flow.steps {
                    guard case .manual = step.advance else {
                        return XCTFail("\(id) must not advance automatically")
                    }
                    XCTAssertNil(step.onEnter)
                }
                let keys = [entry.titleKey, entry.bodyKey] + flow.steps.flatMap { [$0.titleKey, $0.bodyKey] }
                for key in keys {
                    XCTAssertFalse(try XCTUnwrap(strings[key], "\(code) missing \(key)").isEmpty)
                }
            }
        }
    }
}
