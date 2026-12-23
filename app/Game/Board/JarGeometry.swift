import CoreGraphics
import Foundation
import SpriteKit

/// All sizes are factors of W, the inner width of a jar. The numbers are tokens.json "jar" and layout() in board.js.
enum JarGeometry {
    static let wall: CGFloat = 0.075
    static let step: CGFloat = 0.665
    static let base: CGFloat = 0.085
    static let headRoom: CGFloat = 0.17
    static let neck: CGFloat = 0.13
    static let rim: CGFloat = 0.15
    static let ghostWidth: CGFloat = 0.95
    static let maxWidth: CGFloat = 88
    /// The pictures jar_<style>_<cap>_back/front were exported with W = 300 px.
    static let pictureWidth: CGFloat = 300
    /// Body width inside the 230 px ghost sprites.
    static let ghostPictureBody: CGFloat = 230

    static func height(cap: Int, width w: CGFloat) -> CGFloat {
        return (wall + base + CGFloat(cap) * step + headRoom + neck + rim) * w
    }

    /// jarPath() in art.js: the outline of the glass from the neck down. Origin = bottom center of the glass, y up.
    /// A negative inset draws the outline outside the glass (the hint uses that).
    static func path(width w: CGFloat, height h: CGFloat, inset: CGFloat = 0) -> CGPath {
        // Written in the y-down numbers of art.js, flipped while drawing.
        let o = (0.5 + wall) * w - inset
        let n = 0.43 * w - inset
        let top = -(h - rim * w * 0.6)
        let sh = -(h - (rim + neck) * w)
        let r = 0.24 * w
        let sr = 0.26 * w
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { return CGPoint(x: x, y: -y) }
        let path = CGMutablePath()
        path.move(to: p(-n, top))
        path.addLine(to: p(-n, sh - 0.02 * w))
        path.addCurve(to: p(-o, sh + sr), control1: p(-n, sh + 0.09 * w), control2: p(-o, sh + 0.03 * w))
        path.addLine(to: p(-o, -r - inset))
        path.addQuadCurve(to: p(-o + r, -inset), control: p(-o, -inset))
        path.addLine(to: p(o - r, -inset))
        path.addQuadCurve(to: p(o, -r - inset), control: p(o, -inset))
        path.addLine(to: p(o, sh + sr))
        path.addCurve(to: p(n, sh - 0.02 * w), control1: p(o, sh + 0.03 * w), control2: p(n, sh + 0.09 * w))
        path.addLine(to: p(n, top))
        path.closeSubpath()
        return path
    }
}

/// The easing curves of board.js (Ease). t from 0 to 1.
enum Ease {
    static func out(_ t: CGFloat) -> CGFloat { return 1 - pow(1 - t, 3) }
    static func cubicIn(_ t: CGFloat) -> CGFloat { return t * t * t }
    static func inOut(_ t: CGFloat) -> CGFloat {
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
    /// Back out with overshoot 1.7.
    static func back(_ t: CGFloat) -> CGFloat {
        let u = t - 1
        return 1 + 2.7 * u * u * u + 1.7 * u * u
    }
    static func sine(_ t: CGFloat) -> CGFloat { return 0.5 - 0.5 * cos(.pi * t) }
    static func clamp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { return max(a, min(b, x)) }
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { return a + (b - a) * t }
}

extension SKAction {
    func eased(_ mode: SKActionTimingMode) -> SKAction {
        timingMode = mode
        return self
    }

    /// Calls `step` every frame with the progress from 0 to 1, and once more with exactly 1 at the end.
    /// Used for curves SpriteKit has no timing mode for (back out, sine, spirals).
    static func tween(_ duration: TimeInterval, _ step: @escaping (CGFloat) -> Void) -> SKAction {
        let total = CGFloat(max(duration, 0.0001))
        let frames = SKAction.customAction(withDuration: max(duration, 0.0001)) { _, elapsed in
            step(min(1, elapsed / total))
        }
        return SKAction.sequence([frames, SKAction.run { step(1) }])
    }
}

/// Where everything stands. SpriteKit coordinates: y goes up, the origin is the bottom left corner of the scene.
struct BoardLayout {
    struct Slot {
        /// Bottom center of the glass.
        var foot: CGPoint
        var height: CGFloat
        /// Width of the touch column.
        var pitch: CGFloat
    }

    struct Shelf {
        var center: CGPoint
        var width: CGFloat
        /// The height where the jars stand.
        var top: CGFloat
    }

    private(set) var w: CGFloat = 60
    private(set) var shelfHeight: CGFloat = 16
    private(set) var slots: [Slot] = []
    private(set) var shelves: [Shelf] = []
    private(set) var size: CGSize = .zero
    /// Space kept free at the top for the family counter (40 on the board, 22 on the twist card).
    private(set) var top: CGFloat = 40

    /// Tries 1 to 4 rows and keeps the one with the widest jars. A new row must win by 3%.
    /// `spare`: height taken away for the tutorial bubble. The rows are chosen as if it were there, so the bubble makes
    /// the jars of level 3 a little smaller but does not put them all on one shelf (R02).
    init(size: CGSize, caps: [Int], top: CGFloat = 40, spare: CGFloat = 0) {
        self.size = size
        self.top = top
        let n = caps.count
        guard n > 0, size.width > 40, size.height > 80 else { return }
        let usableHeight = size.height - top - 6
        let usableWidth = size.width - 16
        var bestWidth: CGFloat = 0
        var bestPerW: CGFloat = 1
        var bestRows: [[Int]] = []

        for rows in 1...4 {
            let columns = BoardLayout.divideUp(n, rows)
            if rows > 1, BoardLayout.divideUp(n, rows - 1) == columns { continue }
            var split: [[Int]] = []
            var left = n
            var start = 0
            for i in 0..<rows {
                let k = BoardLayout.divideUp(left, rows - i)
                split.append(Array(caps[start..<(start + k)]))
                start += k
                left -= k
            }
            var perW: CGFloat = 0
            for row in split {
                let tallest = max(4, row.max() ?? 4)
                perW += JarGeometry.height(cap: tallest, width: 1) + 0.62 + 0.42
            }
            let byWidth = usableWidth / (CGFloat(columns) * 1.33 - 0.10)
            let candidate = min(byWidth, min((usableHeight + spare) / perW, JarGeometry.maxWidth))
            if bestRows.isEmpty || candidate > bestWidth * 1.03 {
                bestWidth = candidate
                bestPerW = perW
                bestRows = split
            }
        }

        w = max(8, min(bestWidth, usableHeight / bestPerW))
        shelfHeight = min(20, max(13, w * 0.30))
        let heights = bestRows.map { row in
            JarGeometry.height(cap: max(4, row.max() ?? 4), width: w) + w * 0.62
        }
        let rowCount = CGFloat(bestRows.count)
        let total = heights.reduce(0, +) + rowCount * shelfHeight * 1.35
        let gap = min(w * 0.5, (usableHeight - total) / (rowCount + 0.6))
        // y runs down from the top here, like in board.js, and is flipped when it is stored.
        var y = top + max(0, (usableHeight - total - gap * (rowCount - 1)) / 2) * 0.92
        for (r, row) in bestRows.enumerated() {
            y += heights[r]
            let pitch = min(w * 1.72, usableWidth / CGFloat(row.count))
            let firstX = size.width / 2 - pitch * CGFloat(row.count - 1) / 2
            for (k, cap) in row.enumerated() {
                let foot = CGPoint(x: firstX + CGFloat(k) * pitch, y: size.height - y)
                slots.append(Slot(foot: foot, height: JarGeometry.height(cap: cap, width: w), pitch: pitch))
            }
            let shelfWidth = min(size.width - 6, pitch * CGFloat(row.count) + w * 0.5)
            shelves.append(Shelf(
                center: CGPoint(x: size.width / 2, y: size.height - y - shelfHeight / 2),
                width: shelfWidth,
                top: size.height - y + 2))
            y += shelfHeight * 1.35 + gap
        }
    }

    private static func divideUp(_ a: Int, _ b: Int) -> Int {
        return (a + b - 1) / b
    }

    /// Body center of ghost number `index`, counted from the bottom.
    func ghostPosition(jar: Int, index: Int) -> CGPoint {
        let up = JarGeometry.wall + JarGeometry.base + (CGFloat(index) + 0.5) * JarGeometry.step - 0.02
        return CGPoint(x: slots[jar].foot.x, y: slots[jar].foot.y + up * w)
    }

    /// The hover point above the rim.
    func mouth(_ jar: Int) -> CGPoint {
        return CGPoint(x: slots[jar].foot.x, y: slots[jar].foot.y + slots[jar].height + w * 0.42)
    }

    /// Touch column: from 0.55 W above the rim to 8 pt below the shelf. hit() in board.js.
    func jar(at point: CGPoint) -> Int? {
        var best: Int?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (i, slot) in slots.enumerated() {
            let dx = abs(point.x - slot.foot.x)
            let top = slot.foot.y + slot.height + w * 0.55 + 6
            let bottom = slot.foot.y - shelfHeight - 8
            if dx < slot.pitch / 2, point.y < top, point.y > bottom, dx < bestDistance {
                bestDistance = dx
                best = i
            }
        }
        return best
    }

    /// The jar's touch rectangle in scene coordinates (VoiceOver frames).
    func touchRect(_ jar: Int) -> CGRect {
        let slot = slots[jar]
        let bottom = slot.foot.y - shelfHeight - 8
        let top = slot.foot.y + slot.height + w * 0.55 + 6
        return CGRect(x: slot.foot.x - slot.pitch / 2, y: bottom, width: slot.pitch, height: top - bottom)
    }

    /// trackPos() in board.js: one circle per family in the counter row, 19 pt below the top.
    func counterPosition(index i: Int, count n: Int) -> (center: CGPoint, radius: CGFloat) {
        let pitch = min(33, (size.width - 28) / CGFloat(max(1, n)))
        let x = size.width / 2 + (CGFloat(i) - CGFloat(n - 1) / 2) * pitch
        return (CGPoint(x: x, y: size.height - 19), min(14.5, pitch * 0.45))
    }

    /// The lowest shelf's underside, measured from the top of the board (for the coach bubble).
    var lowestShelfFromTop: CGFloat {
        guard let lowest = shelves.map({ $0.top }).min() else { return size.height / 2 }
        return size.height - lowest + shelfHeight
    }
}
