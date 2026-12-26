import XCTest
@testable import DockitCore

final class AppPairsTests: XCTestCase {
    private let live: Set<String> = ["a", "b", "c", "d", "e", "f", "g", "h"]

    private func session(_ sequence: String) -> AppPairs {
        var pairs = AppPairs()
        pairs.setEnabled(true)
        for (step, app) in sequence.enumerated() {
            pairs.observe(String(app), at: Double(step) * 2)
        }
        return pairs
    }

    func testOffByDefaultAndClearDoesNotReenableOrDisable() {
        var pairs = AppPairs()
        pairs.observe("a", at: 0)
        pairs.observe("b", at: 2)
        pairs.clear()
        XCTAssertFalse(pairs.isEnabled)
        pairs.setEnabled(true)
        XCTAssertNil(pairs.snapshot(running: live, at: 3).current)

        pairs = session("abab")
        XCTAssertEqual(pairs.snapshot(running: live, at: 7).suggestions.count, 1)
        pairs.clear()
        XCTAssertTrue(pairs.isEnabled)
        let empty = pairs.snapshot(running: live, at: 8)
        XCTAssertNil(empty.current)
        XCTAssertNil(empty.previous)
        XCTAssertTrue(empty.suggestions.isEmpty)
        pairs = session("abab")
        pairs.setEnabled(false)
        pairs.setEnabled(true)
        XCTAssertEqual(pairs.snapshot(running: live, at: 9), empty)
    }

    func testImmediateReturnButNoSuggestionForFleetingOrDuplicateFocus() {
        var pairs = session("ab")
        let first = pairs.snapshot(running: live, at: 2)
        XCTAssertEqual(first.current, "b")
        XCTAssertEqual(first.previous, "a")
        pairs.observe("a", at: 2.2)
        pairs.observe("b", at: 2.3)
        pairs.observe("a", at: 2.4)
        XCTAssertNil(pairs.snapshot(running: live, at: 3.5).previous)
        pairs.observe("b", at: 4)
        pairs.observe("b", at: 4.7)
        pairs.observe("a", at: 5)
        pairs.observe("", at: 6)
        XCTAssertTrue(pairs.snapshot(running: live, at: 6).suggestions.isEmpty)
        pairs.observe("b", at: 7)
        XCTAssertTrue(pairs.snapshot(running: live, at: 7.2).suggestions.isEmpty)
        let result = pairs.snapshot(running: live, at: 8)
        XCTAssertEqual(result.suggestions, [.init(a: "a", b: "b", count: 3)])
        XCTAssertEqual(pairs.snapshot(running: live, at: 12), result)
    }

    func testOneWayRoutineIsNotARoundTrip() {
        var pairs = session("abcabcabcabc")
        XCTAssertTrue(pairs.snapshot(running: live, at: 25).suggestions.isEmpty)
    }

    func testClosedAppsCannotBeReturnedToOrSuggested() {
        var pairs = session("abab")
        let withoutA = pairs.snapshot(running: ["b"], at: 8)
        XCTAssertEqual(withoutA.current, "b")
        XCTAssertNil(withoutA.previous)
        XCTAssertTrue(withoutA.suggestions.isEmpty)
        let withoutB = pairs.snapshot(running: ["a"], at: 9)
        XCTAssertNil(withoutB.current)
        XCTAssertNil(withoutB.previous)
    }

    func testLongPauseBreaksSequenceAndOldPairsExpire() {
        var pairs = session("aba")
        pairs.observe("b", at: 305)
        XCTAssertNil(pairs.snapshot(running: live, at: 307).previous)
        XCTAssertTrue(pairs.snapshot(running: live, at: 307).suggestions.isEmpty)
        pairs = session("abab")
        XCTAssertEqual(pairs.snapshot(running: live, at: 9).suggestions.count, 1)
        XCTAssertTrue(pairs.snapshot(running: live, at: 1806).suggestions.isEmpty)
    }

    func testCurrentAppRanksBeforeCountThenRecencyAndOnlyThreeAreShown() {
        var pairs = session("abababcdcdefefghgh")
        let best = pairs.snapshot(running: live, at: 36).suggestions
        XCTAssertEqual(best.map(\.a), ["g", "a", "e"])
        XCTAssertEqual(best.map(\.count), [3, 5, 3])
    }

    func testClockRollbackDiscardsFutureObservations() {
        var pairs = session("abab")
        pairs.observe("c", at: 1)
        let result = pairs.snapshot(running: live, at: 2)
        XCTAssertEqual(result.current, "c")
        XCTAssertNil(result.previous)
        XCTAssertTrue(result.suggestions.isEmpty)
    }
}
