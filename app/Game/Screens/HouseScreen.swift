import SwiftUI

/// 19 Haunted House: the whole house, tap a lit room to zoom in and buy its three things.
@MainActor
struct BooHouseScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooHouseContent(save: services.save, nav: nav, services: services)
    }
}

@MainActor
private struct BooHouseContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    @Environment(\.theme) private var theme
    /// Screenshot `-shot house` opens on the Foggy Library like picture 19.
    @State private var room: Int? = BooMeta.isPreview ? 3 : nil
    @State private var toast: String?
    @State private var newItem: String?

    var body: some View {
        let state = BooMetaState.read(services)
        ZStack {
            BooMetaBackground(image: "bg_sky", shade: 0.15)
            VStack(spacing: 0) {
                BooMetaTopBar(
                    title: L("house.title"),
                    subtitle: L("house.sub", ["a": String(state.progress.houseItems.count), "b": String(BooMeta.itemCount)]),
                    icon: .gear,
                    coins: state.coins,
                    onIcon: { nav.go(.settings) },
                    onCoins: { nav.go(.shop) }
                )
                BooHouseView(
                    highestFinished: state.highestFinished,
                    items: state.progress.houseItems,
                    families: state.metFamilies,
                    focus: room,
                    showsWisp: room == nil,
                    newItem: newItem,
                    onTapRoom: { tapped in tap(room: tapped, state: state) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mask {
                    LinearGradient(
                        stops: [Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .black, location: 0.06)],
                        startPoint: .top, endPoint: .bottom)
                }
                bottomPanel(state: state)
                ShellTabBar(current: .house)
            }
            BooMetaToast(text: $toast)
        }
    }

    private func tap(room tapped: Int?, state: BooMetaState) {
        guard let tapped = tapped else {
            withAnimation(.easeInOut(duration: 0.42)) { room = nil }
            return
        }
        services.audio.play(.button)
        if !state.isRoomLit(tapped) {
            toast = L("house.lock", n: BooProgress.unlockLevel(room: tapped))
            return
        }
        withAnimation(.easeInOut(duration: 0.42)) { room = tapped }
    }

    @ViewBuilder
    private func bottomPanel(state: BooMetaState) -> some View {
        if let room = room {
            roomPanel(room: room, state: state)
        } else {
            BooMetaCard(radius: 24) {
                Text(L("house.tap"))
                    .font(theme.font(.bodyBold, size: 17))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .frame(maxWidth: .infinity)
                    .padding(12)
            }
            .padding(.horizontal, BooMetaLayout.side)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
    }

    private func roomPanel(room: Int, state: BooMetaState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("room.\(BooRules.rooms[room])"))
                    .font(theme.font(.display, size: 22))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                Spacer()
                BooMetaIconButton(icon: .close, size: 44) {
                    withAnimation(.easeInOut(duration: 0.42)) { self.room = nil }
                }
            }
            HStack(spacing: 10) {
                ForEach(0..<BooMeta.roomItems[room].count, id: \.self) { index in
                    itemCard(room: room, item: index, state: state)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .background(
            // Runs on behind the tab bar, with a line on top (R03-45).
            UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 30,
                                   style: .continuous)
                .fill(LinearGradient(
                    colors: [theme.booMetaColor("colors.panelTop", 0x6A47D8),
                             theme.booMetaColor("colors.panelMid", 0x43299F)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 0, bottomTrailingRadius: 0,
                                           topTrailingRadius: 30, style: .continuous)
                        .strokeBorder(theme.booMetaColor("colors.line", 0x7D5FE0), lineWidth: 3))
                .padding(.horizontal, -3)
                .padding(.bottom, -28)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func itemCard(room: Int, item: Int, state: BooMetaState) -> some View {
        let id = BooMeta.roomItems[room][item]
        let owned = state.progress.houseItems.contains(id)
        let price = BooRules.itemPrice(room: room, item: item)
        return VStack(spacing: 6) {
            Image("decor_item_\(id)")
                .resizable()
                .scaledToFit()
                // The frame holds the picture, not the width of the card (R03-44).
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(booMetaHex: 0xBEA5FF, alpha: 0.7), lineWidth: 2.5))
                .frame(maxWidth: 90, maxHeight: 72)
                .accessibilityHidden(true)
            Text(L("item.\(id)"))
                .font(theme.font(.bodyBold, size: 15))
                .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 36)
            if owned {
                Text(L("house.placed"))
                    .font(theme.font(.bodyBold, size: 17))
                    .foregroundColor(theme.booMetaColor("kit.success", 0x7DF08A))
                    .frame(height: 44)
            } else {
                BooMetaButton(title: "\(price)", kind: .primary, icon: "icon_coin", height: 44, fontSize: 18) {
                    buy(room: room, item: item, price: price)
                }
                .accessibilityLabel(Text("\(L("item.\(id)")). \(L("family.gift", n: price))"))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(booMetaHex: 0x2D1974, alpha: 0.75)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(booMetaHex: 0x7D5FE0), lineWidth: 2))
    }

    private func buy(room: Int, item: Int, price: Int) {
        guard services.economy.canAfford(price) else {
            services.feel(.refused)
            toast = L("house.need", n: price - services.economy.coins)
            nav.show(.needMore("coins"))
            return
        }
        if BooProgress.buyItem(room: room, item: item, services: services) {
            services.feel(.unlock)
            newItem = BooMeta.roomItems[room][item]
        }
    }
}

/// The layered house picture: house_dark, then house_lit cut to the lit rooms (house_map.json), then the bought
/// things cut from house_items (house_items.json), room glows, and the met families floating in the lit rooms
/// (family k of the met list goes to lit room k modulo lit rooms). `focus` zooms on one room.
/// Home (agent A) may reuse it: `BooHouseView(highestFinished:items:families:focus:showsWisp:newItem:onTapRoom:)`.
@MainActor
struct BooHouseView: View {
    let highestFinished: Int
    let items: [String]
    let families: [Int]
    var focus: Int? = nil
    var showsWisp: Bool = true
    var newItem: String? = nil
    var onTapRoom: ((Int?) -> Void)? = nil

    @Environment(\.booIsCalm) private var isCalm

    private var litRooms: [Int] {
        return (0..<BooRules.rooms.count).filter { BooProgress.isRoomLit($0, highestFinished: highestFinished) }
    }

    var body: some View {
        GeometryReader { geo in
            let place = placement(size: geo.size)
            let scale = place.scale
            ZStack(alignment: .topLeading) {
                Color.clear
                    .overlay(alignment: .topLeading) {
                        house(scale: scale)
                            .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height, alignment: .topLeading)
                            .scaleEffect(scale, anchor: .topLeading)
                            .offset(x: place.x, y: place.y)
                    }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: CoordinateSpace.local) { location in
                let hx = (location.x - place.x) / scale
                let hy = (location.y - place.y) / scale
                onTapRoom?(room(atX: hx, y: hy))
            }
            .overlay { roomElements(place) }
        }
    }

    /// VoiceOver: one element per room (R01 B-035).
    @ViewBuilder
    private func roomElements(_ place: Placement) -> some View {
        if let onTapRoom = onTapRoom, focus == nil {
            ZStack {
                ForEach(0..<BooRules.rooms.count, id: \.self) { index in
                    let r = BooMeta.roomRect(index)
                    let isLit = litRooms.contains(index)
                    Color.clear
                        .frame(width: r.width * place.scale, height: r.height * place.scale)
                        .position(x: place.x + r.midX * place.scale, y: place.y + r.midY * place.scale)
                        .accessibilityElement()
                        .accessibilityLabel(Text(L("room.\(BooRules.rooms[index])")))
                        .accessibilityValue(Text(isLit ? "" : L("house.lock", n: BooProgress.unlockLevel(room: index))))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { onTapRoom(index) }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private struct Placement {
        var scale: CGFloat
        var x: CGFloat
        var y: CGFloat
    }

    /// Same fit as House.resize() in main.js.
    private func placement(size: CGSize) -> Placement {
        let w = max(1, size.width)
        let h = max(1, size.height)
        if let focus = focus, focus >= 0, focus < BooRules.rooms.count {
            let m = BooMeta.roomRect(focus)
            if m.width > 0, m.height > 0 {
                let z = min(w * 0.94 / m.width, h * 0.80 / m.height)
                return Placement(scale: z, x: w / 2 - m.midX * z, y: h * 0.5 - m.midY * z)
            }
        }
        let s = min(w / 740, h / 1235)
        return Placement(scale: s, x: w / 2 - 400 * s, y: h - 1238 * s)
    }

    private func room(atX x: CGFloat, y: CGFloat) -> Int? {
        for index in 0..<BooRules.rooms.count {
            let r = BooMeta.roomRect(index).insetBy(dx: -4, dy: -6)
            if r.contains(CGPoint(x: x, y: y)) { return index }
        }
        return nil
    }

    private func house(scale: CGFloat) -> some View {
        let litRects: [CGRect] = litRooms.map { BooMeta.roomRect($0).insetBy(dx: -14, dy: -14) }
        let itemRects: [CGRect] = litRooms.flatMap { room in
            BooMeta.roomItems[room]
                .filter { items.contains($0) && $0 != newItem }
                .compactMap { BooMeta.itemRects[$0]?.insetBy(dx: -12, dy: -12) }
        }
        return ZStack(alignment: .topLeading) {
            Image("house_dark")
                .resizable()
                .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height)
            Image("house_lit")
                .resizable()
                .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height)
                .mask(alignment: .topLeading) { BooHouseMask(rects: litRects) }
            Image("house_items")
                .resizable()
                .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height)
                .mask(alignment: .topLeading) { BooHouseMask(rects: itemRects) }
            if let id = newItem, let rect = BooMeta.itemRects[id]?.insetBy(dx: -12, dy: -12) {
                ShellLightUp(image: "house_items", rect: rect, scale: 1)
                    .id(id)
            }
            ForEach(litRooms, id: \.self) { room in
                roomGlow(room)
            }
            if let focus = focus, focus >= 0, focus < BooRules.rooms.count {
                let r = BooMeta.roomRect(focus)
                RoundedRectangle(cornerRadius: 8 / max(scale, 0.01))
                    .stroke(Color(booMetaHex: 0xFFD45A), lineWidth: 3 / max(scale, 0.01))
                    .frame(width: r.width + 4, height: r.height + 4)
                    .offset(x: r.minX - 2, y: r.minY - 2)
            }
            BooHouseGhosts(
                families: families,
                litRooms: litRooms,
                scale: scale,
                showsWisp: showsWisp,
                isStill: isCalm || BooMeta.isPreview
            )
        }
        .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height, alignment: .topLeading)
    }

    private func roomGlow(_ room: Int) -> some View {
        let r = BooMeta.roomRect(room)
        let hex: UInt32 = room == 4 ? 0x5FD0FF : (room == 5 ? 0xB59AFF : 0xFFB050)
        let color = Color(booMetaHex: hex)
        // Elliptical: it reaches zero at the edge on every side, so no outline is visible (R01 B-031).
        return Ellipse()
            .fill(EllipticalGradient(colors: [color.opacity(0.26), color.opacity(0)], center: .center,
                                     startRadiusFraction: 0, endRadiusFraction: 0.5))
            .frame(width: r.width * 1.4, height: r.height * 2)
            .offset(x: r.minX - r.width * 0.2, y: r.minY - r.height * 0.5)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

/// White rectangles where a layer may show, in house picture points.
private struct BooHouseMask: View {
    let rects: [CGRect]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0..<rects.count, id: \.self) { index in
                Rectangle()
                    .fill(Color.black)
                    .frame(width: rects[index].width, height: rects[index].height)
                    .offset(x: rects[index].minX, y: rects[index].minY)
            }
        }
        .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height, alignment: .topLeading)
    }
}

/// Families floating in their rooms, and Wisp on the roof. Drawn in house picture points.
@MainActor
private struct BooHouseGhosts: View {
    let families: [Int]
    let litRooms: [Int]
    let scale: CGFloat
    let showsWisp: Bool
    let isStill: Bool

    private struct Slot {
        var family: Int
        var room: Int
        var index: Int
        var count: Int
        var phase: Double
    }

    private var slots: [Slot] {
        guard !litRooms.isEmpty else { return [] }
        var rooms: [Int] = []
        for k in 0..<families.count {
            rooms.append(litRooms[k % litRooms.count])
        }
        var out: [Slot] = []
        for k in 0..<families.count {
            let room = rooms[k]
            let sameRoom = (0..<families.count).filter { rooms[$0] == room }
            let index = sameRoom.firstIndex(of: k) ?? 0
            out.append(Slot(family: families[k], room: room, index: index, count: sameRoom.count, phase: Double(families[k]) * 1.7 + 0.4))
        }
        return out
    }

    var body: some View {
        if isStill {
            layer(time: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                layer(time: context.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// B-073: eyes closed for 0.13 s, 2.3 to 6.7 s apart, every ghost at its own time. Worked out from the clock.
    private static func isBlinking(_ family: Int, at time: Double) -> Bool {
        guard time > 0 else { return false }
        let turn = (time / 4.5 + Double(family) * 0.37).rounded(.down)
        let into = time - (turn - Double(family) * 0.37) * 4.5
        let mixed = sin(turn * 12.9898 + Double(family) * 78.233) * 43_758.5453
        let start = (mixed - mixed.rounded(.down)) * 2.2
        return into >= start && into < start + 0.13
    }

    private func layer(time t: Double) -> some View {
        // Ghost width on screen: clamp(scale x 74, 19, 64) points, as in main.js.
        let screenW = min(64, max(19, scale * 74))
        let w = screenW / max(scale, 0.01)
        let all = slots
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0..<all.count, id: \.self) { i in
                let slot = all[i]
                let r = BooMeta.roomRect(slot.room)
                let cell = r.width / CGFloat(max(1, slot.count))
                let speed = 0.5 + (slot.phase.truncatingRemainder(dividingBy: 1)) * 0.6
                let swayX = CGFloat(sin(t * 1000 / 1700 * speed + slot.phase)) * max(0, cell / 2 - w * 0.5) * 0.8
                let swayY = CGFloat(sin(t * 1000 / 800 * speed + slot.phase * 2)) * r.height * 0.09
                let x = r.minX + cell * (CGFloat(slot.index) + 0.5) + swayX
                let y = r.minY + r.height * 0.46 + swayY
                let tilt = sin(t * 1000 / 900 + slot.phase) * 5
                let mood = BooHouseGhosts.isBlinking(slot.family, at: t)
                    ? "sleep" : (sin(t / 2.6 + slot.phase) > 0.6 ? "happy" : "idle")
                BooMetaGhost(family: slot.family, mood: mood, width: w, glow: 0.5)
                    .rotationEffect(.degrees(tilt))
                    .frame(width: w * 1.9, height: w * 1.9)
                    .offset(x: x - w * 0.95, y: y - w * 0.95)
            }
            if showsWisp {
                let ww = min(58, max(34, scale * 120)) / max(scale, 0.01)
                let x: CGFloat = 96 + CGFloat(sin(t * 1000 / 2100)) * 14 / max(scale, 0.01)
                let y: CGFloat = 120 + CGFloat(sin(t * 1000 / 900)) * 7 / max(scale, 0.01)
                Image(BooHouseGhosts.isBlinking(12, at: t) ? "wisp_blink" : "wisp_idle")
                    .resizable()
                    .scaledToFit()
                    .frame(width: ww, height: ww * 1.12)
                    .rotationEffect(.degrees(sin(t * 1000 / 1300) * 4.5))
                    .offset(x: x - ww / 2, y: y - ww / 2)
            }
        }
        .frame(width: BooMeta.houseSize.width, height: BooMeta.houseSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}
