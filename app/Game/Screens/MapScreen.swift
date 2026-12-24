import SwiftUI

/// 06 Map. 300 jars on little shelves, level 300 at the top, level 1 at the bottom, one chapter card
/// per room. Lazy, and it opens scrolled to the current level.
struct BooMapScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @EnvironmentObject var save: SaveStore
    @Environment(\.theme) var theme

    @State var toast: String?
    @State var toastToken = 0
    /// The chapter whose levels are on screen. Nil until the list has settled.
    @State private var visibleChapter: Int?

    init() {}

    /// 301 when all levels are won: then level 300 shows its cork and stars too (R01 B-020).
    private var current: Int { return min(301, max(1, save.data.highestLevelFinished + 1)) }

    var body: some View {
        ZStack {
            let chapter = visibleChapter ?? ShellArt.chapter(of: current)
            ShellBackground(image: ShellArt.background(chapter: chapter), dim: 0.16, hasDust: true)
                .id(chapter)
                .transition(.opacity)
            VStack(spacing: 0) {
                ShellTopBar(title: L("map.title"))
                GeometryReader { geometry in
                    MapScroll(
                        width: min(geometry.size.width, 440),
                        current: current,
                        stars: save.data.stars,
                        freed: (save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()).freed,
                        onTap: { level in tapped(level) },
                        onChapter: { chapter in
                            guard chapter != visibleChapter else { return }
                            withAnimation(.easeInOut(duration: 0.6)) { visibleChapter = chapter }
                        }
                    )
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
                ShellTabBar(current: .map)
            }
            if let toast = toast {
                ShellToast(text: toast)
            }
        }
    }

    private func tapped(_ level: Int) {
        if level > current {
            services.feel(.refused)
            showToast(L("toast.locked", n: level))
            return
        }
        shellTap(services)
        nav.play(level: level)
    }

    private func showToast(_ text: String) {
        toastToken += 1
        let token = toastToken
        UIAccessibility.post(notification: .announcement, argument: text)
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if token == toastToken {
                withAnimation(.easeIn(duration: 0.2)) { toast = nil }
            }
        }
    }
}

/// One line of the map: a chapter card or a level.
private struct MapEntry: Identifiable {
    let id: String
    let index: Int      // line, from the top
    let level: Int      // 0 for a chapter card
    let chapter: Int

    /// Top to bottom: chapter 6 card, 300 ... 251, chapter 5 card, 250 ... and so on down to 1.
    static let all: [MapEntry] = {
        var out: [MapEntry] = []
        for chapter in stride(from: 5, through: 0, by: -1) {
            out.append(MapEntry(id: "chapter-\(chapter)", index: out.count, level: 0, chapter: chapter))
            for i in stride(from: 49, through: 0, by: -1) {
                let n = chapter * 50 + i + 1
                out.append(MapEntry(id: id(of: n), index: out.count, level: n, chapter: chapter))
            }
        }
        return out
    }()

    /// Text, because dots and stars inside a row have the numbers 1 to 5 as ids: scrollTo(3) could find those first.
    static func id(of level: Int) -> String { return "level-\(level)" }

    var height: CGFloat {
        if level == 0 { return MapMetrics.chapterRow }
        return MapMetrics.row + (level % 50 == 1 ? MapMetrics.chapterGap : 0)
    }

    /// Distance of every row from the top of the list.
    private static let tops: [CGFloat] = {
        var y: CGFloat = 0
        return all.map { entry in
            defer { y += entry.height }
            return y
        }
    }()

    static func index(of level: Int) -> Int {
        return all.firstIndex { $0.level == level } ?? 0
    }

    static func index(at y: CGFloat) -> Int {
        return max(0, (tops.firstIndex { $0 > y } ?? all.count) - 1)
    }
}

private enum MapMetrics {
    static let row: CGFloat = 104
    static let chapterRow: CGFloat = 112
    static let chapterGap: CGFloat = 34

    static func x(_ level: Int, width: CGFloat) -> CGFloat {
        return width / 2 + CGFloat(sin(Double(level) * 0.78)) * width * 0.27
    }

    static func ease(_ q: Double) -> Double {
        return (1 - cos(Double.pi * q)) / 2
    }
}

private struct MapScroll: View {
    let width: CGFloat
    let current: Int
    let stars: [Int: Int]
    let freed: [String: Int]
    let onTap: (Int) -> Void
    let onChapter: (Int) -> Void
    /// The rows that are really drawn: what is on the screen and some more above and below.
    @State private var drawn: Range<Int>
    @State private var isSettled = false
    @State private var jump: Task<Void, Never>?

    init(width: CGFloat, current: Int, stars: [Int: Int], freed: [String: Int],
         onTap: @escaping (Int) -> Void, onChapter: @escaping (Int) -> Void) {
        self.width = width
        self.current = current
        self.stars = stars
        self.freed = freed
        self.onTap = onTap
        self.onChapter = onChapter
        _drawn = State(initialValue: MapScroll.around(MapEntry.index(of: min(300, current))))
    }

    /// Not a lazy list. That one guesses the height of rows it has not drawn yet, so a jump could end at level 1
    /// instead of the current level (R01 B-018, and again in R02 at level 300). Here every row has its real height from
    /// the start and far rows are only empty space, so the jump is exact.
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    // One kind of id only, the entry's own: scrollTo(84) must mean level 84, not line 84.
                    ForEach(MapEntry.all) { entry in
                        ZStack {
                            Color.clear
                            if drawn.contains(entry.index) { row(entry) }
                        }
                        .frame(height: entry.height)
                        .zIndex(entry.level == current ? 1 : 0)
                    }
                    MapFooter(width: width)
                }
                .frame(width: width)
                .background(GeometryReader { geometry in
                    let offset = -geometry.frame(in: .named("map")).minY
                    Color.clear.onChange(of: offset, initial: true) { _, offset in moved(to: offset) }
                })
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "map")
            // Rows fade out under the header instead of being cut (R03-34).
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.clear, Color.black], startPoint: .top, endPoint: .bottom).frame(height: 28)
                    Color.black
                }
            }
            .onAppear {
                guard !isSettled else { return }
                show(min(300, current), proxy)
            }
            .onChange(of: current) { _, level in show(min(300, level), proxy) }
        }
    }

    private static func around(_ index: Int) -> Range<Int> {
        return max(0, index - 12)..<min(MapEntry.all.count, index + 13)
    }

    /// At once, and twice more in case the screen gets its final size later. Only one jump at a time: when the progress
    /// is loaded after the map appeared, the first jump (to level 1) and the right one ran side by side, and the last one
    /// won. That was the cause of B-018.
    private func show(_ level: Int, _ proxy: ScrollViewProxy) {
        drawn = MapScroll.around(MapEntry.index(of: level))
        jump?.cancel()
        jump = Task { @MainActor in
            for _ in 0..<3 {
                if Task.isCancelled { return }
                proxy.scrollTo(MapEntry.id(of: level), anchor: UnitPoint(x: 0.5, y: 0.56))
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
            if !Task.isCancelled { isSettled = true }
        }
    }

    private func moved(to offset: CGFloat) {
        // A little below the middle of the screen, where the current level sits when the map opens.
        let index = MapEntry.index(at: offset + 380)
        if !drawn.contains(index - 8) && index >= 8 || !drawn.contains(index + 8) && index + 8 < MapEntry.all.count {
            drawn = MapScroll.around(index)
        }
        if isSettled { onChapter(MapEntry.all[index].chapter) }
    }

    @ViewBuilder
    private func row(_ entry: MapEntry) -> some View {
        if entry.level == 0 {
            MapChapterCard(chapter: entry.chapter, stars: stars)
                .frame(height: MapMetrics.chapterRow)
                .padding(.horizontal, 18)
        } else {
            MapLevelRow(
                level: entry.level,
                width: width,
                current: current,
                stars: stars[entry.level] ?? 0,
                freed: freed,
                onTap: onTap
            )
            .padding(.bottom, entry.level % 50 == 1 ? MapMetrics.chapterGap : 0)
        }
    }
}

/// Room picture, name, levels and stars of one chapter.
private struct MapChapterCard: View {
    @Environment(\.theme) var theme
    let chapter: Int
    let stars: [Int: Int]

    private static let icons = ["icon_star", "icon_lid", "icon_cork", "icon_key", "icon_moon", "icon_crown"]

    var body: some View {
        let first = chapter * 50 + 1
        var sum = 0
        for n in first..<(first + 50) { sum += stars[n] ?? 0 }
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return HStack(spacing: 12) {
            Image(MapChapterCard.icons[chapter])
                .resizable()
                .scaledToFit()
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 0) {
                Text(L("room." + BooRules.rooms[chapter]))
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(ShellArt.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(L("map.levels", ["a": String(first), "b": String(first + 49)]))
                    .font(theme.font(.bodyBold, size: 14))
                    .foregroundStyle(Color(shellHex: 0xE4D9FF))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                Image("icon_star")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                Text(L("map.stars", ["a": String(sum), "b": "150"]))
                    .font(theme.font(.display, size: 17))
                    .foregroundStyle(ShellArt.gold)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 74)
        .background(shape.fill(LinearGradient(colors: [Color(shellHex: 0x5A3CC0, opacity: 0.95), Color(shellHex: 0x341E86, opacity: 0.96)],
                                               startPoint: .top, endPoint: .bottom)))
        .overlay(shape.stroke(Color(shellHex: 0x9A7CF7, opacity: 0.7), lineWidth: 2.5))
        .shadow(color: Color.black.opacity(0.4), radius: 10, x: 0, y: 8)
    }
}

/// One level: path dots down to the next lower level, something on the wide side, shelf, jar.
private struct MapLevelRow: View {
    @Environment(\.theme) var theme
    let level: Int
    let width: CGFloat
    let current: Int
    let stars: Int
    let freed: [String: Int]
    let onTap: (Int) -> Void

    private var isDone: Bool { return level < current }
    private var isCurrent: Bool { return level == current }
    private var x: CGFloat { return MapMetrics.x(level, width: width) }
    private var mid: CGFloat { return MapMetrics.row / 2 }

    /// "Level 12. 3 stars", "Level 84. You are here", "Level 90. Locked. Hard level" (R01 B-075).
    private var spoken: String {
        var parts: [String] = [L("play.level", n: level)]
        if isCurrent {
            parts.append(L("map.current"))
        } else if isDone {
            parts.append(L("a11y.stars", n: max(1, stars)))
        } else {
            parts.append(L("a11y.locked"))
        }
        if BooLibrary.shared.level(number: level)?.isHard == true { parts.append(L("play.hard")) }
        return parts.joined(separator: ". ")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            dots
            MapDeco(level: level, x: x, width: width, y: mid, isDone: isDone, freed: freed)
                .accessibilityHidden(true)
            if isCurrent {
                ShellHalo(color: Color(shellHex: 0xFFBE46, opacity: 0.6), size: 210)
                    .position(x: x, y: mid)
            }
            Image("map_shelf")
                .resizable()
                .frame(width: isCurrent ? 128 : 100, height: (isCurrent ? 128 : 100) * 68 / 300)
                .position(x: x, y: mid + (isCurrent ? 63 : 47))
                .accessibilityHidden(true)
            Button {
                onTap(level)
            } label: {
                MapJarNode(level: level, isDone: isDone, isCurrent: isCurrent, stars: stars, wispOnLeft: x > width * 0.62)
            }
            .buttonStyle(ShellPressStyle())
            .frame(width: 76, height: 92)
            .scaleEffect(isCurrent ? 1.28 : 1)
            .position(x: x, y: mid)
            .accessibilityLabel(Text(spoken))
        }
        .frame(width: width, height: MapMetrics.row)
        .zIndex(isCurrent ? 1 : 0)
    }

    /// Five dots from this jar down to the jar of level - 1. None across a chapter card.
    @ViewBuilder
    private var dots: some View {
        if level % 50 != 1 {
            let lower = level - 1
            let u = MapMetrics.x(lower, width: width)
            let isOn = lower < current
            let isNear = lower < current + 8
            ForEach(1..<6, id: \.self) { k in
                let q = Double(k) / 6
                let dx = (u - x) * CGFloat(MapMetrics.ease(q))
                let dy = MapMetrics.row * CGFloat(q) + 8
                MapDot(isOn: isOn, isNear: isNear)
                    .position(x: x + dx, y: mid + dy)
            }
        }
    }
}

private struct MapDot: View {
    let isOn: Bool
    let isNear: Bool

    var body: some View {
        ZStack {
            if isOn {
                Circle()
                    .fill(Color(shellHex: 0xFFBE46, opacity: 0.22))
                    .frame(width: 20, height: 20)
            }
            Circle()
                .fill(isOn ? Color(shellHex: 0xFFD45A) : (isNear ? Color(shellHex: 0xB9A4FF) : Color(shellHex: 0xC8B4FF, opacity: 0.45)))
                .frame(width: isOn ? 11 : 9, height: isOn ? 11 : 9)
        }
        .allowsHitTesting(false)
    }
}

/// The jar with its number, stars below when done, Wisp beside the current one.
private struct MapJarNode: View {
    @Environment(\.theme) var theme
    let level: Int
    let isDone: Bool
    let isCurrent: Bool
    let stars: Int
    let wispOnLeft: Bool

    private var isHard: Bool {
        return BooLibrary.shared.level(number: level)?.isHard ?? (level % 10 == 0)
    }

    private var glow: Color? {
        if isCurrent { return Color(shellHex: 0xFFC23D) }
        if isDone { return ShellArt.familyColor((level * 5 + 1) % 12) }
        return nil
    }

    var body: some View {
        ZStack {
            // The prototype's jar is slim: 58 of 92 points (R01-11).
            ShellGlassJar(glow: glow, hasCork: isDone)
                .frame(width: 58)
                .opacity(isDone || isCurrent ? 1 : 0.92)
            Text(String(level))
                .font(theme.font(.display, size: 21))
                .foregroundStyle(isHard ? Color(shellHex: 0xFFB3C0) : ShellArt.text)
                .shadow(color: Color(shellHex: 0x1E0A50, opacity: 0.9), radius: 0, x: 0, y: 2)
                .shadow(color: Color(shellHex: 0x1E0A50, opacity: 0.9), radius: 3, x: 0, y: 0)
                .offset(y: 8)
            if isDone {
                HStack(spacing: -1) {
                    ForEach(1..<4, id: \.self) { i in
                        Image(i <= max(1, stars) ? "icon_star" : "icon_star0")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 19, height: 19)
                    }
                }
                .offset(y: 52)
            } else if isHard {
                ShellHardTag()
                    .scaleEffect(0.85)
                    // The current jar is larger: on its glass, not on the cork of the next one (R03-48).
                    .offset(y: isCurrent ? 36 : 54)
            }
            if isCurrent {
                Image("wisp_happy")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 58)
                    .modifier(ShellFloat(amount: 6, duration: 1.5))
                    .offset(x: wispOnLeft ? -62 : 62, y: -14)
            }
        }
        .frame(width: 76, height: 92)
    }
}

/// A small glass jar drawn in code (the map jars are short, the board pictures are tall).
struct ShellGlassJar: View {
    var glow: Color?
    var hasCork: Bool = false

    var body: some View {
        GeometryReader { geometry in
            jar(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private func jar(width w: CGFloat, height h: CGFloat) -> some View {
        let bodyShape = RoundedRectangle(cornerRadius: w * 0.24, style: .continuous)
        let neckShape = RoundedRectangle(cornerRadius: w * 0.08, style: .continuous)
        let glass = LinearGradient(colors: [Color(shellHex: 0x2E2378, opacity: 0.55), Color(shellHex: 0x1A1250, opacity: 0.8)],
                                   startPoint: .top, endPoint: .bottom)
        let edge = Color(shellHex: 0xC9BEFF, opacity: 0.8)
        return ZStack(alignment: .top) {
            neckShape
                .fill(glass)
                .overlay(neckShape.stroke(edge, lineWidth: 2.5))
                .frame(width: w * 0.58, height: h * 0.16)
                .offset(y: h * 0.12)
            ZStack {
                bodyShape.fill(glass)
                if let glow = glow {
                    Circle()
                        .fill(RadialGradient(colors: [glow.opacity(0.95), glow.opacity(0.35), glow.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: w * 0.42))
                        .frame(width: w * 0.86, height: w * 0.86)
                        .offset(y: h * 0.06)
                        .blendMode(.screen)
                }
                bodyShape.stroke(edge, lineWidth: 3)
                HStack {
                    Capsule()
                        .fill(Color.white.opacity(0.55))
                        .frame(width: 4, height: h * 0.34)
                        .padding(.leading, w * 0.09)
                    Spacer()
                }
            }
            .frame(width: w * 0.84, height: h * 0.72)
            .clipShape(bodyShape)
            .overlay(bodyShape.stroke(edge, lineWidth: 3))
            .offset(y: h * 0.26)
            Capsule()
                .fill(LinearGradient(colors: [Color(shellHex: 0xEDE6FF), Color(shellHex: 0xA996F0)], startPoint: .top, endPoint: .bottom))
                .frame(width: w * 0.68, height: max(5, h * 0.07))
                .offset(y: h * 0.09)
            if hasCork {
                Image("icon_cork")
                    .resizable()
                    .scaledToFit()
                    .frame(width: w * 0.42, height: w * 0.42)
                    .offset(y: -h * 0.06)
            }
        }
        // From the top: the parts are placed with offsets, which do not count for a centered frame (R03-31).
        .frame(width: w, height: h, alignment: .top)
    }
}

/// Something beside the path, always the same for the same level: a room card, a gift, a ghost, a candle, a lid,
/// two little jars, corks or a moon. Same rules as LP() in the prototype.
private struct MapDeco: View {
    @Environment(\.theme) var theme
    let level: Int
    let x: CGFloat
    let width: CGFloat
    let y: CGFloat
    let isDone: Bool
    let freed: [String: Int]

    private var px: CGFloat {
        let side: CGFloat = x < width / 2 ? 1 : -1
        let off = abs(x - width / 2)
        return x + side * min(150, width * 0.30 + off * 0.45)
    }

    private func clampX(_ w: CGFloat) -> CGFloat {
        return min(max(px, w / 2 + 6), width - w / 2 - 6)
    }

    var body: some View {
        content
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var content: some View {
        let n = level
        let k = (n * 7 + (n >> 2)) % 6
        // The prototype counts in the order in which the families join, not by picture number (R03-05).
        let family = BooEngine.familyOrder[(n * 5 + 1) % min(12, 4 + n / 12)]
        let isMet = (freed[ShellArt.familyID(family)] ?? 0) > 0
        if let room = BooRules.roomLevels.firstIndex(of: n) {
            ShellHalo(color: isDone ? Color(shellHex: 0xFFC450, opacity: 0.75) : Color(shellHex: 0x9678FF, opacity: 0.45), size: 150)
                .position(x: clampX(150), y: y)
            MapRoomCard(room: room, isLit: isDone)
                .frame(width: 104)
                .position(x: clampX(104), y: y)
        } else if n % 10 == 0 {
            ShellHalo(color: Color(shellHex: 0xFF78BE, opacity: 0.55), size: 130)
                .position(x: clampX(130), y: y)
            Image(isDone ? "icon_coins1" : "icon_gift")
                .resizable()
                .scaledToFit()
                .frame(width: 66, height: 66)
                .modifier(ShellFloat(amount: 7, duration: 1.8, delay: Double(n % 5) * 0.7))
                .position(x: clampX(66), y: y)
        } else if n % 2 == 1 && k != 3 {
            ShellHalo(color: ShellArt.familyColor(family).opacity(isMet ? 0.5 : 0.26), size: 124)
                .position(x: clampX(124), y: y)
            Image(ShellArt.ghost(family, pose: "free", face: isMet ? (n % 4 == 1 ? "happy" : "idle") : "sleep"))
                .resizable()
                .scaledToFit()
                .frame(width: n % 3 == 0 ? 62 : 70)
                .modifier(ShellFloat(amount: isMet ? 9 : 3, duration: 1.9, delay: Double(n % 5) * 0.7))
                .position(x: clampX(70), y: y)
            if !isMet {
                Text("z z")
                    .font(theme.font(.display, size: 14))
                    .foregroundStyle(Color(shellHex: 0xD3C6FF, opacity: 0.85))
                    .position(x: clampX(30) + 22, y: y - 34)
            }
        } else if k < 2 {
            smallShelf
            prop("icon_candle", size: 54, dy: 4, halo: Color(shellHex: 0xFFB446, opacity: 0.6))
        } else if k == 2 {
            smallShelf
            prop("icon_lid", size: 62, dy: 6, halo: Color(shellHex: 0xFF8C28, opacity: 0.55))
        } else if k == 3 {
            Image("map_shelf")
                .resizable()
                .frame(width: 92, height: 92 * 68 / 300)
                .position(x: clampX(92), y: y + 32)
            ShellGlassJar(glow: ShellArt.familyColor(family), hasCork: true)
                .frame(width: 34, height: 44)
                .position(x: clampX(92) - 17, y: y + 6)
            ShellGlassJar(glow: ShellArt.familyColor(BooEngine.familyOrder[(n + 3) % 8]), hasCork: true)
                .frame(width: 28, height: 36)
                .position(x: clampX(92) + 19, y: y + 10)
        } else if k == 4 {
            smallShelf
            Image("icon_cork")
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
                .position(x: clampX(74) - 12, y: y + 14)
            Image("icon_cork")
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .rotationEffect(.degrees(24))
                .position(x: clampX(74) + 16, y: y + 17)
        } else {
            ShellHalo(color: Color(shellHex: 0xFFE07A, opacity: 0.5), size: 120)
                .position(x: clampX(120), y: y)
            Image("icon_moon")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .modifier(ShellFloat(amount: 7, duration: 2.1, delay: Double(n % 5) * 0.5))
                .position(x: clampX(54), y: y)
        }
    }

    private var smallShelf: some View {
        Image("map_shelf")
            .resizable()
            .frame(width: 74, height: 74 * 68 / 300)
            .position(x: clampX(74), y: y + 30)
    }

    private func prop(_ image: String, size: CGFloat, dy: CGFloat, halo: Color) -> some View {
        ZStack {
            ShellHalo(color: halo, size: 130)
                .position(x: clampX(130), y: y + dy)
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .position(x: clampX(size), y: y + dy)
        }
    }
}

/// The small room card that marks the level that lights a room.
private struct MapRoomCard: View {
    @Environment(\.theme) var theme
    let room: Int
    let isLit: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 2) {
            Image("icon_house")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .brightness(isLit ? 0 : -0.2)
                .saturation(isLit ? 1 : 0.8)
                .padding(.top, -20)
            Text(L("room." + BooRules.rooms[room]))
                .font(theme.font(.bodyBold, size: 14))
                .foregroundStyle(ShellArt.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity)
        .background(shape.fill(LinearGradient(colors: [Color(shellHex: 0x543AB0, opacity: 0.96), Color(shellHex: 0x301C76, opacity: 0.97)],
                                               startPoint: .top, endPoint: .bottom)))
        .overlay(shape.stroke(isLit ? Color(shellHex: 0xFFCF5A) : Color(shellHex: 0x967AFA, opacity: 0.75), lineWidth: 2.5))
        .shadow(color: Color.black.opacity(0.4), radius: 9, x: 0, y: 8)
    }
}

/// Candles and lids on a long shelf under level 1.
private struct MapFooter: View {
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            Image("map_shelf")
                .resizable()
                .frame(width: width * 0.94, height: 86)
                .position(x: width / 2, y: 92)
            item("icon_lid", q: 0.17, size: 74, dy: 5)
            item("icon_candle", q: 0.37, size: 54, dy: 6)
            item("icon_candle", q: 0.56, size: 66, dy: 1)
            item("icon_lid", q: 0.80, size: 84, dy: 1)
        }
        .frame(width: width, height: 150)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func item(_ image: String, q: CGFloat, size: CGFloat, dy: CGFloat) -> some View {
        ZStack {
            ShellHalo(color: Color(shellHex: 0xFFA03C, opacity: 0.55), size: 170)
                .position(x: width * q, y: 48 + dy)
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .position(x: width * q, y: 48 + dy)
        }
    }
}
