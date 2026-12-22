import XCTest

/// Expected values were computed in Node with the JavaScript mulberry32 (tools/verify-rules.mjs checks them against engine.js rng).
final class SeededRandomTests: XCTestCase {

    func testRawValuesMatchJavaScript() {
        let expected: [UInt32: [UInt32]] = [
            0: [1144304738, 1416247, 958946056, 627933444, 2007157716],
            1: [2693262067, 11749833, 2265367787, 4213581821, 4159151403],
            42: [2581720956, 1925393290, 3661312704, 2876485805, 750819978],
            20261222: [2465602942, 3081242462, 3942356852, 4249080180, 3045456662],
            4294967295: [3850105811, 813802916, 3073704848, 4054706436, 3630262831]
        ]
        for (seed, values) in expected {
            var random = SeededRandom(seed: seed)
            let got = values.map { _ in random.nextUInt32() }
            XCTAssertEqual(got, values, "seed \(seed)")
        }
    }

    func testOneHundredThousandValuesMatchJavaScript() {
        var random = SeededRandom(seed: 123)
        var hash: UInt32 = 0
        for _ in 0..<100_000 {
            hash = hash &* 31 &+ random.nextUInt32()
        }
        XCTAssertEqual(hash, 1404964937)
    }

    func testNextIntMatchesMathFloor() {
        var random = SeededRandom(seed: 42)
        let got = (0..<10).map { _ in random.nextInt(6) }
        XCTAssertEqual(got, [3, 2, 5, 4, 1, 3, 1, 3, 5, 2])
    }

    func testShuffleMatchesJavaScript() {
        var random = SeededRandom(seed: 20261222)
        var items = Array(1...10)
        random.shuffle(&items)
        XCTAssertEqual(items, [3, 1, 10, 2, 4, 5, 9, 8, 7, 6])
    }

    func testDoublesStayInRange() {
        var random = SeededRandom(seed: 9)
        for _ in 0..<10_000 {
            let value = random.nextDouble()
            XCTAssertGreaterThanOrEqual(value, 0)
            XCTAssertLessThan(value, 1)
        }
    }
}
