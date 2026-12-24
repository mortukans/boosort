import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// Small look-alike pieces of the prototype that the shell screens (splash, home,
// map, how to play, coach bubbles) share. Owned by agent A. Everything is named
// Shell… so it never clashes with the shared components in Game/UI.
// Other screens may use these too, they only need nav, services, economy in the
// environment (BooShell puts them there).
// ─────────────────────────────────────────────────────────────────────────────

extension Color {
    /// 0xRRGGBB.
    init(shellHex hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum ShellArt {
    /// Family index 0...11, same order as the sprite names and GAME-DESIGN.md.
    static let families: [String] = [
        "ember", "pip", "merlo", "fizz", "moss", "dot", "nap", "rex", "rosie", "cocoa", "patch", "nox"
    ]
    static let familyColors: [UInt32] = [
        0xFF3B45, 0xFF8A1F, 0xFFD024, 0xA5F02A, 0x12C274, 0x2FE6EA,
        0x2F7DFF, 0x7F45FF, 0xFF7CC3, 0xC07A45, 0xDFE8FF, 0x5A63E8
    ]

    static let text = Color(shellHex: 0xFFF6E6)
    static let textSoft = Color(shellHex: 0xD3C6FF)
    static let gold = Color(shellHex: 0xFFE07A)
    static let night = Color(shellHex: 0x150B36)
    static let nightDeep = Color(shellHex: 0x0B0522)
    static let titleShadow = Color(shellHex: 0x26105F)
    static let scrim = Color(shellHex: 0x0A0320, opacity: 0.68)

    static func familyID(_ index: Int) -> String {
        return families[((index % 12) + 12) % 12]
    }

    static func familyColor(_ index: Int) -> Color {
        return Color(shellHex: familyColors[((index % 12) + 12) % 12])
    }

    /// "ghost_ember_free_idle". pose: free or stack. face: idle, happy, sleep, worried (blink for stack).
    static func ghost(_ index: Int, pose: String = "free", face: String = "idle") -> String {
        return "ghost_\(familyID(index))_\(pose)_\(face)"
    }

    /// Chapter 0...5 of a journey level.
    static func chapter(of level: Int) -> Int {
        return min(5, max(0, (level - 1) / 50))
    }

    /// "bg_attic" ... "bg_tower".
    static func background(chapter: Int) -> String {
        return "bg_" + BooRules.rooms[min(5, max(0, chapter))]
    }

    /// Screenshots are stills: no endless animations.
    static var isStill: Bool {
        return BooShot.current != nil || BooShot.isUITest
    }
}

/// Button sound and a light tap.
@MainActor
func shellTap(_ services: GameServices) {
    services.audio.play(.button)
    services.haptics.tap()
}

// MARK: - Background

struct ShellBackground: View {
    let image: String
    var dim: Double = 0
    /// The drifting lights: on Home and the Map, not on the splash.
    var hasDust = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ShellArt.night
                Image(image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                ShellArt.nightDeep.opacity(dim)
                BooRoomShade()
                if hasDust { BooDust(room: String(image.dropFirst(3))) }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// B-073: a ghost on Home that closes its eyes for 0.13 s every 2 to 7 s, every ghost at its own time.
struct ShellBlinkGhost: View {
    @Environment(\.booIsCalm) private var isCalm
    let image: String
    let blink: String
    @State private var isBlinking = false

    var body: some View {
        Image(isBlinking ? blink : image)
            .resizable()
            .scaledToFit()
            .task(id: isCalm) {
                isBlinking = false
                guard !isCalm, !ShellArt.isStill else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 2...7) * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    isBlinking = true
                    try? await Task.sleep(nanoseconds: 130_000_000)
                    isBlinking = false
                }
            }
    }
}

/// Soft round light behind ghosts and jars.
struct ShellHalo: View {
    let color: Color
    var size: CGFloat = 300

    var body: some View {
        Circle()
            .fill(RadialGradient(
                colors: [color, color.opacity(0)],
                center: .center,
                startRadius: 0,
                endRadius: size * 0.31
            ))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }
}

// MARK: - Motion

/// Slow up-and-down float.
struct ShellFloat: ViewModifier {
    var amount: CGFloat = 8
    var duration: Double = 1.6
    var delay: Double = 0
    @State var isUp = false
    @Environment(\.booIsCalm) var isCalm

    func body(content: Content) -> some View {
        content
            .offset(y: isUp ? -amount : 0)
            .onAppear {
                guard !ShellArt.isStill, !isCalm else { return }
                withAnimation(Animation.easeInOut(duration: duration).repeatForever(autoreverses: true).delay(delay)) {
                    isUp = true
                }
            }
    }
}

/// The Play button breathes a little.
struct ShellBreathe: ViewModifier {
    @State var isBig = false
    @Environment(\.booIsCalm) var isCalm

    func body(content: Content) -> some View {
        content
            .scaleEffect(isBig ? 1.03 : 1)
            .onAppear {
                guard !ShellArt.isStill, !isCalm else { return }
                withAnimation(Animation.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                    isBig = true
                }
            }
    }
}

/// Press feedback for buttons that draw their own look.
struct ShellPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .offset(y: configuration.isPressed ? 3 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

// MARK: - Buttons

enum ShellButtonKind {
    case primary, violet, teal
}

/// The glossy candy button of the prototype (.btn, .btn.violet, .btn.teal).
/// The one gloss of all big buttons: a soft light over the upper 30% (R03-36).
struct BooGloss: View {
    let height: CGFloat

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            .frame(height: height * 0.3)
            .padding(.horizontal, min(14, height * 0.26))
            .padding(.top, min(5, height * 0.09))
    }
}

struct ShellButtonStyle: ButtonStyle {
    struct Palette {
        let top: Color
        let mid: Color
        let bottom: Color
        let lip: Color
        let text: Color
    }

    let theme: Theme
    var kind: ShellButtonKind = .primary
    var height: CGFloat = 56
    var fontSize: CGFloat = 21

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let radius: CGFloat = height >= 68 ? 28 : (height <= 46 ? 18 : 24)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let palette = ShellButtonStyle.palette(kind)
        let fill = LinearGradient(colors: [palette.top, palette.mid, palette.bottom], startPoint: .top, endPoint: .bottom)

        return configuration.label
            .font(theme.font(.display, size: fontSize))
            .foregroundStyle(palette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 24)
            .frame(minHeight: height)
            .background(
                shape.fill(fill)
                    .overlay(alignment: .top) { BooGloss(height: height) }
            )
            .background(shape.fill(palette.lip).offset(y: isDown ? 2 : 6))
            .offset(y: isDown ? 4 : 0)
            // One picture first, or every text line gets its own gray shadow (R03-32).
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 10)
            .padding(.bottom, 6)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: isDown)
            .contentShape(Rectangle())
    }

    static func palette(_ kind: ShellButtonKind) -> Palette {
        switch kind {
        case .primary:
            return Palette(top: Color(shellHex: 0xFFE07A), mid: Color(shellHex: 0xFFBD35), bottom: Color(shellHex: 0xFF9A1F),
                           lip: Color(shellHex: 0xA84300), text: Color(shellHex: 0x3D1A00))
        case .violet:
            return Palette(top: Color(shellHex: 0xA98AFF), mid: Color(shellHex: 0x7A52EE), bottom: Color(shellHex: 0x6238D6),
                           lip: Color(shellHex: 0x371A93), text: Color.white)
        case .teal:
            return Palette(top: Color(shellHex: 0xA6FFF0), mid: Color(shellHex: 0x40DCC6), bottom: Color(shellHex: 0x1FB9A8),
                           lip: Color(shellHex: 0x0A6A64), text: Color(shellHex: 0x05332F))
        }
    }
}

/// Square violet button with a picture (gear) or a symbol (xmark, chevron.left).
struct ShellIconButton: View {
    var image: String?
    var symbol: String?
    let action: () -> Void

    init(image: String, action: @escaping () -> Void) {
        self.image = image
        self.symbol = nil
        self.action = action
    }

    init(symbol: String, action: @escaping () -> Void) {
        self.image = nil
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 48, height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [Color(shellHex: 0x8A68F0), Color(shellHex: 0x5F3CCB)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.white.opacity(0.25), lineWidth: 1)
                        )
                )
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(shellHex: 0x331A86))
                        .offset(y: 4)
                )
                .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 6)
        }
        .buttonStyle(ShellPressStyle())
        .frame(minWidth: 48, minHeight: 52)
        .accessibilityLabel(Text(spoken))
    }

    private var spoken: String {
        if image == "icon_gear" { return L("settings.title") }
        return symbol == "xmark" ? L("btn.close") : L("btn.back")
    }

    @ViewBuilder
    private var label: some View {
        if let image = image {
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
        } else if let symbol = symbol {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Color.white)
        }
    }
}

/// Coins with the teal plus. Opens the shop.
struct ShellCoinPill: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @EnvironmentObject var economy: Economy
    @Environment(\.theme) var theme
    /// The Shop scrolls to its coins instead.
    var onPlus: (() -> Void)?

    var body: some View {
        Button {
            if let onPlus = onPlus {
                onPlus()
                return
            }
            shellTap(services)
            if nav.route != .shop { nav.go(.shop) }
        } label: {
            HStack(spacing: 6) {
                Image("icon_coin")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                Text(String(economy.coins))
                    .contentTransition(.numericText(value: Double(economy.coins)))
                    .animation(.easeOut(duration: 0.7), value: economy.coins)
                    .font(theme.font(.display, size: 18))
                    .foregroundStyle(ShellArt.text)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: 34)
                    .fixedSize(horizontal: true, vertical: false)
                Text("+")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(shellHex: 0x05332F))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [Color(shellHex: 0xA6FFF0), Color(shellHex: 0x26C3B0)],
                                                 startPoint: .top, endPoint: .bottom))
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(shellHex: 0x0A6A64))
                            .offset(y: 2)
                    )
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .frame(height: 42)
            .background(Capsule().fill(Color(shellHex: 0x16093C, opacity: 0.8)))
            .overlay(Capsule().stroke(Color(shellHex: 0x9476F0, opacity: 0.55), lineWidth: 2))
        }
        .buttonStyle(ShellPressStyle())
        .accessibilityLabel(Text(L("a11y.coins", n: economy.coins)))
    }
}

/// Gear (or back), a title, coins. 56 points high like .top in the prototype.
struct ShellTopBar: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @Environment(\.theme) var theme

    let title: String
    var showsBack: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            if showsBack {
                ShellIconButton(symbol: "chevron.left") {
                    shellTap(services)
                    nav.back()
                }
            } else {
                ShellIconButton(image: "icon_gear") {
                    shellTap(services)
                    nav.go(.settings)
                }
            }
            Spacer(minLength: 4)
            ShellTitle(text: title, size: 24)
            Spacer(minLength: 4)
            ShellCoinPill()
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
    }
}

/// White display text with the deep violet drop and a soft glow.
struct ShellTitle: View {
    @Environment(\.theme) var theme
    let text: String
    var size: CGFloat = 24

    var body: some View {
        Text(text)
            .font(theme.font(.display, size: size))
            .foregroundStyle(ShellArt.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .shadow(color: Color(shellHex: 0x2A1170), radius: 0, x: 0, y: 3)
            .shadow(color: Color(shellHex: 0xA078FF, opacity: 0.6), radius: 10, x: 0, y: 0)
    }
}

// MARK: - Tab bar

enum ShellTab {
    case house, map, home, family, shop
}

/// House, Map, Home, Family, Shop. 62 points plus the bottom inset.
struct ShellTabBar: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @Environment(\.theme) var theme

    let current: ShellTab

    var body: some View {
        HStack(spacing: 0) {
            item(.house, icon: "icon_house", key: "tab.house", route: .house)
            item(.map, icon: "icon_map", key: "tab.map", route: .map)
            item(.home, icon: "icon_play", key: "tab.home", route: .home)
            item(.family, icon: "wisp_idle", key: "tab.family", route: .families)
            item(.shop, icon: "icon_bag", key: "tab.shop", route: .shop)
        }
        .padding(.horizontal, 6)
        .frame(height: 62)
        .background(barBackground)
    }

    private var barBackground: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous)
        return shape
            .fill(LinearGradient(colors: [Color(shellHex: 0x432A9C), Color(shellHex: 0x26135F)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(shape.stroke(Color(shellHex: 0x7D5FE0), lineWidth: 3).mask(
                VStack(spacing: 0) {
                    Rectangle().frame(height: 26)
                    Spacer(minLength: 0)
                }
            ))
            .shadow(color: Color.black.opacity(0.5), radius: 13, x: 0, y: -6)
            .ignoresSafeArea(edges: .bottom)
    }

    private func item(_ tab: ShellTab, icon: String, key: String, route: BooRoute) -> some View {
        let isOn = tab == current
        return Button {
            guard !isOn else { return }
            shellTap(services)
            nav.go(route)
        } label: {
            VStack(spacing: 0) {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .scaleEffect(isOn ? 1.32 : 1)
                    .offset(y: isOn ? -9 : 0)
                    .saturation(isOn ? 1 : 0.75)
                    .brightness(isOn ? 0 : -0.08)
                    .shadow(color: isOn ? Color(shellHex: 0xFFBE50, opacity: 0.75) : Color.clear, radius: 9, x: 0, y: 0)
                Text(L(key))
                    .font(theme.font(.bodyBold, size: 13))
                    .foregroundStyle(isOn ? Color.white : Color(shellHex: 0xCBBCFF))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Group {
                    if isOn {
                        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 18,
                                               bottomTrailingRadius: 18, topTrailingRadius: 0, style: .continuous)
                            .fill(LinearGradient(colors: [Color(shellHex: 0xFFB52E, opacity: 0.32), Color(shellHex: 0xFFB52E, opacity: 0)],
                                                 startPoint: .top, endPoint: .bottom))
                            .padding(.horizontal, 6)
                            .padding(.bottom, 4)
                    }
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ShellPressStyle())
        .accessibilityLabel(Text(L(key)))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Panel

/// The violet panel with the pink ribbon title (.panel + .ribbon). At most 352 wide, radius 34.
struct ShellPanel<Content: View>: View {
    @Environment(\.theme) var theme
    let title: String
    let onClose: (() -> Void)?
    let content: Content

    init(title: String, onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        let fill = RadialGradient(
            colors: [Color(shellHex: 0x6A47D8), Color(shellHex: 0x43299F), Color(shellHex: 0x2D1974)],
            center: .top, startRadius: 0, endRadius: 520
        )
        return VStack(spacing: 0) {
            content
        }
        .padding(.top, 46)
        .padding(.horizontal, 22)
        .padding(.bottom, 24)
        .frame(maxWidth: 352)
        .background(shape.fill(fill))
        .overlay(shape.stroke(Color(shellHex: 0x9A7CF7), lineWidth: 4))
        .background(
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .fill(Color(shellHex: 0x2B1470))
                .padding(-6)
        )
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.6), radius: 25, x: 0, y: 24)
        .overlay(alignment: .top) {
            ShellRibbon(text: title)
                .offset(y: -26)
        }
        .overlay(alignment: .topTrailing) {
            if let onClose = onClose {
                ShellIconButton(symbol: "xmark", action: onClose)
                    .offset(x: 12, y: -14)
                    .accessibilityLabel(Text(L("btn.close")))
            }
        }
        .padding(.horizontal, 22)
    }
}

struct ShellRibbon: View {
    @Environment(\.theme) var theme
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Text(text)
            .font(theme.font(.display, size: 25))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .shadow(color: Color(shellHex: 0x780A46, opacity: 0.75), radius: 0, x: 0, y: 2)
            .padding(.horizontal, 30)
            .padding(.top, 7)
            .padding(.bottom, 9)
            .background(shape.fill(LinearGradient(
                colors: [Color(shellHex: 0xFF8FC0), Color(shellHex: 0xEE3F8C), Color(shellHex: 0xD42877)],
                startPoint: .top, endPoint: .bottom
            )))
            .background(shape.fill(Color(shellHex: 0x8A1250)).offset(y: 5))
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.4), radius: 9, x: 0, y: 12)
            .frame(maxWidth: 300)
    }
}

/// The little pink "Hard level" tag.
struct ShellHardTag: View {
    @Environment(\.theme) var theme

    var body: some View {
        Text(L("play.hard"))
            .font(theme.font(.bodyBold, size: 13))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(Capsule().fill(LinearGradient(colors: [Color(shellHex: 0xFF7A8A), Color(shellHex: 0xE02A5A)],
                                                      startPoint: .top, endPoint: .bottom)))
            .shadow(color: Color.black.opacity(0.3), radius: 3, x: 0, y: 2)
    }
}

/// Short message near the bottom.
struct ShellToast: View {
    @Environment(\.theme) var theme
    let text: String
    /// Under the header: on Home the lower place covers two tiles (R03-48).
    var isAtTop = false

    var body: some View {
        VStack {
            if !isAtTop { Spacer() }
            Text(text)
                .font(theme.font(.bodyBold, size: 17))
                .foregroundStyle(ShellArt.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color(shellHex: 0x16093C, opacity: 0.92)))
                .overlay(Capsule().stroke(Color(shellHex: 0x9476F0, opacity: 0.6), lineWidth: 2))
                .padding(isAtTop ? .top : .bottom, isAtTop ? 70 : 120)
            if isAtTop { Spacer() }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - A part of the house that lights up

/// One rectangle of a house picture that fades in with sparks: a new room (R01 B-017) or a thing just bought (B-057).
/// `rect` is in picture pixels (800 x 1240); `scale` turns them into points.
struct ShellLightUp: View {
    @Environment(\.booIsCalm) private var isCalm
    let image: String
    let rect: CGRect
    let scale: CGFloat
    /// A whole room: the light comes in window by window, then a warm glow goes over the house (FX-10, 2.5 s).
    var isRoom = false
    @State private var isLit = false
    @State private var sparks = false
    @State private var glow = 0.0

    var body: some View {
        let width = ShellHouseData.size.width * scale
        let height = ShellHouseData.size.height * scale
        ZStack(alignment: .topLeading) {
            Image(image)
                .resizable()
                .frame(width: width, height: height)
                .mask(alignment: .topLeading) {
                    Rectangle()
                        .frame(width: rect.width * scale * (isLit || !isRoom ? 1 : 0.02), height: rect.height * scale)
                        .offset(x: rect.minX * scale, y: rect.minY * scale)
                }
                .opacity(isLit ? 1 : 0)
            if isRoom {
                Ellipse()
                    .fill(EllipticalGradient(colors: [Color(shellHex: 0xFFC450), Color(shellHex: 0xFFC450, opacity: 0)], center: .center,
                                             startRadiusFraction: 0, endRadiusFraction: 0.5))
                    .frame(width: width * 1.3, height: height * 1.1)
                    .position(x: width / 2, y: height / 2)
                    .blendMode(.plusLighter)
                    .opacity(glow)
            }
            ForEach(0..<(isCalm ? 4 : 12), id: \.self) { i in
                let angle: Double = Double(i) * 2.4
                let reach: CGFloat = sparks ? 0.25 + 0.2 * CGFloat(i % 3) : 0
                let dx: CGFloat = CGFloat(cos(angle)) * rect.width * reach
                let dy: CGFloat = CGFloat(sin(angle)) * rect.height * reach
                Image("fx_spark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .scaleEffect(sparks ? 0.2 : 1)
                    .opacity(sparks ? 0 : (isLit ? 1 : 0))
                    .position(x: (rect.midX + dx) * scale, y: (rect.midY + dy) * scale)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: isRoom && !isCalm ? 1.2 : 0.9).delay(0.35)) { isLit = true }
            if isRoom, !isCalm {
                withAnimation(.easeIn(duration: 0.5).delay(1.4)) { glow = 0.25 }
                withAnimation(.easeOut(duration: 0.6).delay(1.9)) { glow = 0 }
            }
            withAnimation(.easeOut(duration: 1.1).delay(0.75)) { sparks = true }
        }
    }
}

/// The families of a room that lights up fly in from above, one after the other (FX-10).
struct ShellFlyIn: ViewModifier {
    @Environment(\.booIsCalm) private var isCalm
    let isNew: Bool
    let order: Int
    let height: CGFloat
    @State private var hasArrived = false

    func body(content: Content) -> some View {
        content
            .opacity(isNew && !hasArrived ? 0 : 1)
            .offset(y: isNew && !hasArrived && !isCalm ? -height : 0)
            .onChange(of: isNew, initial: true) { _, isNew in
                guard isNew, !hasArrived else { return }
                withAnimation(.easeOut(duration: 0.6).delay(1.0 + 0.15 * Double(order))) { hasArrived = true }
            }
    }
}
