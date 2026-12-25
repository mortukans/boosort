import XCTest

/// R01-01: a loaded ad gets old while the player plays on, and is replaced before that.
@MainActor
final class AdSlotTests: XCTestCase {
    func testOldAdIsReplaced() async throws {
        var loads = 0
        // Swapped 60 seconds before the end of its life, but never sooner than after 30 seconds.
        let slot = AdSlot<Int>(lifetime: 45, loader: { loads += 1; return loads }, onError: { _ in }, onChange: {})
        slot.loadIfNeeded()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertTrue(slot.isReady)
        XCTAssertEqual(loads, 1)
        try await Task.sleep(nanoseconds: 32_000_000_000)
        XCTAssertTrue(slot.isReady)
        XCTAssertEqual(loads, 2)
        XCTAssertEqual(slot.take(), 2)
        XCTAssertFalse(slot.isReady)
    }
}
