import SwiftUI

/// 05 Home. House with lit rooms, big Play button, four tiles, tab bar.
struct BooHomeScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @EnvironmentObject var economy: Economy
    @EnvironmentObject var save: SaveStore
    @EnvironmentObject var store: Store
    @Environment(\.theme) var theme

    /// A room that was lit since Home was last seen: it lights up now.
    @State private var newRoom: Int?

    init() {}

    private var finished: Int { return save.data.highestLevelFinished }
    private var nextLevel: Int { return min(300, max(1, finished + 1)) }
    private var allDone: Bool { return finished >= 300 }

    private var litCount: Int {
        return BooRules.roomLevels.filter { finished >= $0 }.count
    }

    private var progress: BooProgress {
        return save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
    }

    var body: some View {
        ZStack {
            ShellBackground(image: "bg_sky", hasDust: true)
            VStack(spacing: 0) {
                header
                ShellHouseView(finished: finished, freed: progress.freed, items: progress.houseItems, newRoom: newRoom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 8)
                    .padding(.bottom, -14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        shellTap(services)
                        nav.go(.house)
                    }
                playButton
                    .padding(.bottom, 16)
                tiles
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                ShellTabBar(current: .home)
            }
        }
        .onAppear {
            nav.payPassCoins(services)
            if !ShellArt.isStill, let room = BooProgress.takeNewlyLitRoom(services) {
                newRoom = room
                services.feel(.candle)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            ShellIconButton(image: "icon_gear") {
                shellTap(services)
                nav.go(.settings)
            }
            Spacer(minLength: 2)
            VStack(spacing: 0) {
                ShellTitle(text: L("home.rooms", ["a": String(litCount), "b": String(BooRules.rooms.count)]), size: 19)
                Text(nextRoomText)
                    .font(theme.font(.bodyBold, size: 14))
                    .foregroundStyle(Color(shellHex: 0xE4D9FF))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 2)
            ShellCoinPill()
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
    }

    private var nextRoomText: String {
        for level in BooRules.roomLevels where finished < level {
            return L("home.next", n: level + 1)
        }
        return L("win.allrooms")
    }

    // MARK: Play

    private var playButton: some View {
        let isHard = !allDone && (BooLibrary.shared.level(number: nextLevel)?.isHard ?? false)
        let title = allDone ? L("home.endless") : L("home.playlevel", n: nextLevel)
        return ZStack(alignment: .top) {
            Button {
                shellTap(services)
                if allDone {
                    nav.go(.endless)
                } else {
                    nav.play(level: nextLevel)
                }
            } label: {
                Text(title)
                    .frame(minWidth: 236)
            }
            .buttonStyle(ShellButtonStyle(theme: theme, kind: .primary, height: 74, fontSize: 28))
            .modifier(ShellBreathe())
            if isHard {
                ShellHardTag()
                    .offset(y: -14)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 30)
    }

    // MARK: Tiles

    private var tiles: some View {
        HStack(spacing: 9) {
            HomeTile(icon: "icon_calendar", title: L("home.daily"), badge: !economy.isDailyDone()) {
                shellTap(services)
                nav.go(.daily)
            }
            HomeTile(icon: "icon_moon", title: L("home.endless"), badge: false) {
                shellTap(services)
                nav.go(.endless)
            }
            HomeTile(icon: "icon_gift", title: L("home.gift"), badge: economy.isDailyGiftReady()) {
                shellTap(services)
                nav.show(.gift)
            }
            if !store.isPass {
                HomeTile(icon: "icon_noads", title: L("home.noads"), badge: false) {
                    shellTap(services)
                    nav.show(.pass(from: "home"))
                }
            }
        }
    }
}

/// One of the four feature tiles (.tile): picture sticking out of the top, label at the bottom.
private struct HomeTile: View {
    @Environment(\.theme) var theme
    let icon: String
    let title: String
    let badge: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(shellHex: 0x2A1375))
                    .offset(y: 5)
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(shellHex: 0x7454E2, opacity: 0.96), Color(shellHex: 0x462AA6, opacity: 0.97)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.22), lineWidth: 1)
                    )
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    // 46 and a little higher than before: two lines of text have room below it (R01 B-025).
                    .frame(width: 46, height: 46)
                    .shadow(color: Color.black.opacity(0.4), radius: 3, x: 0, y: 3)
                    .offset(y: -12)
                VStack {
                    Spacer(minLength: 0)
                    Text(title)
                        .font(theme.font(.bodyBold, size: 13))
                        .foregroundStyle(ShellArt.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 7)
                }
                if badge {
                    HStack {
                        Spacer()
                        Text("1")
                            .font(theme.font(.bodyBold, size: 13))
                            .foregroundStyle(Color.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color(shellHex: 0xFF3F78)))
                            .overlay(Circle().stroke(Color(shellHex: 0x2A1375), lineWidth: 3))
                            .offset(x: 6, y: -8)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 8)
        }
        .buttonStyle(ShellPressStyle())
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(badge ? L("home.tonight") : ""))
    }
}

// MARK: - House

/// Room and item rectangles from house_map.json and house_items.json (pixels in the 800 x 1240 house pictures).
enum ShellHouseData {
    static let size = CGSize(width: 800, height: 1240)

    static let rooms: [String: CGRect] = {
        guard let object = loadJSON("house_map") else { return [:] }
        var out: [String: CGRect] = [:]
        for (name, value) in object {
            if let rect = rect(from: value) { out[name] = rect }
        }
        return out
    }()

    static let items: [String: [String: CGRect]] = {
        guard let object = loadJSON("house_items") else { return [:] }
        var out: [String: [String: CGRect]] = [:]
        for (room, value) in object {
            guard let list = value as? [String: Any] else { continue }
            var inner: [String: CGRect] = [:]
            for (item, box) in list {
                if let rect = rect(from: box) { inner[item] = rect }
            }
            out[room] = inner
        }
        return out
    }()

    private static func loadJSON(_ name: String) -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object
    }

    private static func rect(from value: Any) -> CGRect? {
        guard let box = value as? [String: Any],
              let x = (box["x"] as? NSNumber)?.doubleValue,
              let y = (box["y"] as? NSNumber)?.doubleValue,
              let w = (box["w"] as? NSNumber)?.doubleValue,
              let h = (box["h"] as? NSNumber)?.doubleValue
        else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// The house on Home: dark house, lit rooms cut out of house_lit, bought items cut out of house_items,
/// met families floating in lit rooms (family index modulo number of lit rooms), Wisp by the chimney.
struct ShellHouseView: View {
    let finished: Int
    let freed: [String: Int]
    let items: [String]
    var newRoom: Int?

    private struct Placement: Identifiable {
        let id: Int
        let image: String
        let blink: String
        let center: CGPoint
        let height: CGFloat
        let room: Int
        let slot: Int
    }

    var body: some View {
        GeometryReader { geometry in
            house(fitting: geometry.size)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }

    private func house(fitting box: CGSize) -> some View {
        let ratio = ShellHouseData.size.width / ShellHouseData.size.height
        let tooTall = box.width / ratio > box.height
        let width: CGFloat = tooTall ? box.height * ratio : box.width
        let height: CGFloat = tooTall ? box.height : box.width / ratio
        let scale: CGFloat = width / ShellHouseData.size.width
        return ZStack(alignment: .topLeading) {
            Image("house_dark")
                .resizable()
                .frame(width: width, height: height)
            Image("house_lit")
                .resizable()
                .frame(width: width, height: height)
                .mask(ShellRectMask(rects: litRects, scale: scale))
            if let room = newRoom, let rect = roomRect(room) {
                ShellLightUp(image: "house_lit", rect: rect, scale: scale, isRoom: true)
                    .id(room)
            }
            if !itemRects.isEmpty {
                Image("house_items")
                    .resizable()
                    .frame(width: width, height: height)
                    .mask(ShellRectMask(rects: itemRects, scale: scale))
            }
            ForEach(placements) { place in
                ShellBlinkGhost(image: place.image, blink: place.blink)
                    .frame(height: place.height * scale)
                    .modifier(ShellFloat(amount: 5, duration: 1.7, delay: Double(place.id) * 0.45))
                    .modifier(ShellFlyIn(isNew: place.room == newRoom, order: place.slot, height: place.height * scale * 1.6))
                    .position(x: place.center.x * scale, y: place.center.y * scale)
            }
            ShellBlinkGhost(image: "wisp_happy", blink: "wisp_blink")
                .frame(height: 255 * scale)
                .modifier(ShellFloat(amount: 8, duration: 2.0))
                .position(x: 120 * scale, y: 130 * scale)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private var litRooms: [String] {
        var out: [String] = []
        for (i, room) in BooRules.rooms.enumerated() where i < BooRules.roomLevels.count {
            if finished >= BooRules.roomLevels[i] { out.append(room) }
        }
        return out
    }

    private var litRects: [CGRect] {
        return BooRules.rooms.indices
            .filter { $0 != newRoom && litRooms.contains(BooRules.rooms[$0]) }
            .compactMap { roomRect($0) }
    }

    /// The soft edges are in the pictures, so the cut must be a little wider (R01 B-064). Same as on the House screen.
    private func roomRect(_ room: Int) -> CGRect? {
        return ShellHouseData.rooms[BooRules.rooms[room]]?.insetBy(dx: -14, dy: -14)
    }

    private var itemRects: [CGRect] {
        var out: [CGRect] = []
        for room in litRooms {
            guard let list = ShellHouseData.items[room] else { continue }
            for (item, rect) in list where items.contains(item) {
                out.append(rect.insetBy(dx: -12, dy: -12))
            }
        }
        return out
    }

    private var placements: [Placement] {
        let lit = litRooms
        guard !lit.isEmpty else { return [] }
        var met: [Int] = []
        // The same order as on the House screen, so every family is in the same room there (R01 B-063).
        for i in BooEngine.familyOrder where (freed[ShellArt.families[i]] ?? 0) > 0 {
            met.append(i)
        }
        if met.isEmpty { met = [1] }
        var out: [Placement] = []
        for (k, family) in met.enumerated() {
            let room = lit[k % lit.count]
            let slot = k / lit.count
            guard let rect = ShellHouseData.rooms[room] else { continue }
            // Everybody who lives in the room, side by side as on the House screen (R03-06).
            let inRoom = (met.count - k % lit.count + lit.count - 1) / lit.count
            let cell = rect.width / CGFloat(max(1, inRoom))
            let x = rect.minX + cell * (CGFloat(slot) + 0.5)
            let y = rect.minY + rect.height * (slot % 2 == 0 ? 0.45 : 0.55)
            let height = min(rect.height * 0.75, 160, max(88, cell * 1.35))
            let face = k % 3 == 0 ? "happy" : "idle"
            out.append(Placement(id: k, image: ShellArt.ghost(family, pose: "free", face: face),
                                 blink: ShellArt.ghost(family, pose: "free", face: "sleep"),
                                 center: CGPoint(x: x, y: y), height: height,
                                 room: BooRules.rooms.firstIndex(of: room) ?? 0, slot: slot))
        }
        return out
    }
}

/// Opaque rectangles (in picture pixels times `scale`) used to cut rooms and items out of a picture.
struct ShellRectMask: View {
    let rects: [CGRect]
    let scale: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0..<rects.count, id: \.self) { i in
                Rectangle()
                    .frame(width: rects[i].width * scale, height: rects[i].height * scale)
                    .offset(x: rects[i].minX * scale, y: rects[i].minY * scale)
            }
        }
    }
}
