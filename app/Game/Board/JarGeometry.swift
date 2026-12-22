import CoreGraphics
import Foundation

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
    }

    private(set) var w: CGFloat = 60
    private(set) var shelfHeight: CGFloat = 16
    private(set) var slots: [Slot] = []
    private(set) var shelves: [Shelf] = []

    /// Tries 1 to 4 rows and keeps the one with the widest jars. A new row must win by 3%.
    init(size: CGSize, caps: [Int], top: CGFloat = 40) {
        let n = caps.count
        guard n > 0, size.width > 40, size.height > 80 else { return }
        let usableHeight = size.height - top - 6
        let usableWidth = size.width - 16
        var bestWidth: CGFloat = 0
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
            let candidate = min(byWidth, min(usableHeight / perW, JarGeometry.maxWidth))
            if bestRows.isEmpty || candidate > bestWidth * 1.03 {
                bestWidth = candidate
                bestRows = split
            }
        }

        w = bestWidth
        shelfHeight = min(20, max(13, w * 0.30))
        let heights = bestRows.map { row in
            JarGeometry.height(cap: max(4, row.max() ?? 4), width: bestWidth) + bestWidth * 0.62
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
            shelves.append(Shelf(center: CGPoint(x: size.width / 2, y: size.height - y - shelfHeight / 2), width: shelfWidth))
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
}
