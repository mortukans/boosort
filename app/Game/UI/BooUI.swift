import SwiftUI

// Shared Boo Sort UI pieces, drawn after the prototype (03_PLAYABLE_PROTOTYPE/src/style.css).
// They read colors/fonts from `@Environment(\.theme)` with tokens.json fallbacks, and the ones that make a sound
// use `@EnvironmentObject GameServices` (every screen has it). Sounds/vibrations go through `services.feel(...)`.
//
//   BooButton("Next") { ... }                                   gold, 56 pt
//   BooButton("Double coins", kind: .video, fullWidth: true) { } teal with the video mark
//   Button { } label: { Text("Retry") }.buttonStyle(BooButtonStyle(kind: .secondary))
//   BooIconButton(image: "icon_gear") { ... }                   48 pt violet square
//   BooPanel(ribbon: "Perfect!", onClose: { ... }) { ... }      scrim + panel that springs in (420 ms)
//   BooCard { ... }                                              violet card (.card)
//   BooCoinPill(coins: 1240, onAdd: { ... })                     coin counter with the teal plus
//   BooTopBar(title: "Shop", icon: "icon_gear", onIcon: { }, coins: 1240, onAddCoins: { })
//   BooStars(count: 3)                                           win stars, land one by one with star1..3
//   BooBackground(name: "attic")                                 room picture + shade, full screen
//   BooRibbon("Perfect!"), BooProgressBar(value: 0.4), BooCloseButton { }

/// Hex colors used only by these views (values from style.css). Unique name so it cannot clash with other files.
enum BooUIHex {
    static func color(_ hex: String) -> Color {
        return Color(uiColor: Theme.parseColor(hex) ?? .magenta)
    }
}

// MARK: - Buttons

/// Button sizes of the prototype: .btn.sm, .btn, .btn.big and the Home play button.
enum BooButtonSize {
    /// 44 pt, DynaPuff 16, radius 18, 4 pt lip.
    case small
    /// 56 pt, DynaPuff 21, radius 24.
    case regular
    /// 68 pt, DynaPuff 27, radius 28.
    case big
    /// 74 pt, DynaPuff 28, radius 28, at least 236 wide (Home "Play").
    case play

    var minHeight: CGFloat {
        switch self {
        case .small: return 44
        case .regular: return 56
        case .big: return 68
        case .play: return 74
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: return 16
        case .regular: return 21
        case .big: return 27
        case .play: return 28
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return 18
        case .regular: return 24
        case .big, .play: return 28
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: return 16
        default: return 26
        }
    }

    var lip: CGFloat {
        return self == .small ? 4 : 6
    }

    var iconHeight: CGFloat {
        return self == .small ? 20 : 27
    }

    var minWidth: CGFloat? {
        return self == .play ? 236 : nil
    }
}

/// The Boo Sort button look as a ButtonStyle: gradient pill with lip and gloss, presses 4 pt down in 80 ms,
/// plays "button" + light vibration on touch-down (sounds.json: "Any button touch-down").
struct BooButtonStyle: ButtonStyle {
    var kind: BooButtonKind = .primary
    var size: BooButtonSize = .regular
    var fullWidth: Bool = false
    var playsSound: Bool = true

    init(kind: BooButtonKind = .primary, size: BooButtonSize = .regular, fullWidth: Bool = false, playsSound: Bool = true) {
        self.kind = kind
        self.size = size
        self.fullWidth = fullWidth
        self.playsSound = playsSound
    }

    func makeBody(configuration: Configuration) -> some View {
        return BooButtonBody(
            label: configuration.label,
            isPressed: configuration.isPressed,
            kind: kind,
            size: size,
            fullWidth: fullWidth,
            playsSound: playsSound
        )
    }
}

private struct BooButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    let kind: BooButtonKind
    let size: BooButtonSize
    let fullWidth: Bool
    let playsSound: Bool

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentObject private var services: GameServices

    var body: some View {
        content
            .onChange(of: isPressed) { _, pressed in
                if pressed && playsSound {
                    services.feel(.button)
                }
            }
    }

    private var colors: BooButtonColors {
        return theme.palette.button(kind)
    }

    @ViewBuilder
    private var content: some View {
        if kind == .plain {
            label
                .font(theme.font(.display, size: 17))
                .foregroundStyle(theme.palette.textSoft)
                .underline(true, color: theme.palette.textSoft.opacity(0.4))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .contentShape(Rectangle())
                .opacity(isPressed ? 0.6 : 1)
                .opacity(isEnabled ? 1 : 0.5)
        } else {
            label
                .font(theme.font(.display, size: size.fontSize))
                .foregroundStyle(colors.text)
                .shadow(color: kind == .secondary ? BooUIHex.color("#280C6EB3") : Color.clear, radius: 0, x: 0, y: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, size.horizontalPadding)
                .padding(.top, 6)
                .padding(.bottom, 8)
                .frame(minWidth: size.minWidth, maxWidth: fullWidth ? .infinity : nil, minHeight: size.minHeight)
                .background(
                    BooPillBackground(colors: colors, cornerRadius: size.cornerRadius, isPressed: isPressed, lip: size.lip)
                )
                .offset(y: isPressed ? 4 : 0)
                .scaleEffect(isPressed ? 0.985 : 1)
                .padding(.bottom, size.lip)
                .saturation(isEnabled ? 1 : 0.25)
                .brightness(isEnabled ? 0 : -0.2)
                .animation(.easeOut(duration: 0.08), value: isPressed)
                .contentShape(Rectangle())
        }
    }
}

/// A labeled Boo Sort button.
///
///     BooButton(L("win.next"), size: .big, fullWidth: true) { next() }
///     BooButton(L("win.double"), kind: .video, fullWidth: true) { watch() }   // shows icon_video by itself
///     BooButton("100", size: .small, icon: "icon_coin") { buy() }
///     BooButton(L("common.no_thanks"), kind: .plain) { close() }
///
/// - title: already-localized text.  - icon: asset name shown before the text (video buttons default to icon_video).
/// - badge: small pink cap on the top-right corner ("x2", "-50%").  - fullWidth: stretch to the container.
/// - playsSound: false for buttons whose action plays its own sound.
struct BooButton: View {
    let title: String
    let kind: BooButtonKind
    let size: BooButtonSize
    let icon: String?
    let badge: String?
    let fullWidth: Bool
    let playsSound: Bool
    let action: () -> Void

    @Environment(\.theme) private var theme

    init(
        _ title: String,
        kind: BooButtonKind = .primary,
        size: BooButtonSize = .regular,
        icon: String? = nil,
        badge: String? = nil,
        fullWidth: Bool = false,
        playsSound: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.kind = kind
        self.size = size
        self.icon = icon
        self.badge = badge
        self.fullWidth = fullWidth
        self.playsSound = playsSound
        self.action = action
    }

    private var iconName: String? {
        if let icon = icon { return icon }
        return kind == .video ? "icon_video" : nil
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let name = iconName {
                    Image(name)
                        .resizable()
                        .scaledToFit()
                        .frame(height: size.iconHeight)
                        .shadow(color: BooUIHex.color("#14053259"), radius: 1, x: 0, y: 2)
                }
                Text(title)
            }
        }
        .buttonStyle(BooButtonStyle(kind: kind, size: size, fullWidth: fullWidth, playsSound: playsSound))
        .overlay(alignment: .topTrailing) {
            if let badge = badge {
                Text(badge)
                    .font(theme.font(.bodyBold, size: 12))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(theme.palette.badge)
                            .shadow(color: BooUIHex.color("#9C1244"), radius: 0, x: 0, y: 2)
                    )
                    .offset(x: 6, y: -10)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The square violet icon button (.ibtn): 48 pt, radius 18, 4 pt lip. Settings gear, home, back, restart.
///
///     BooIconButton(image: "icon_gear") { nav.open(.settings) }
///     BooIconButton(systemName: "xmark", size: 46) { close() }
struct BooIconButton: View {
    let image: String?
    let systemName: String?
    let size: CGFloat
    let playsSound: Bool
    let action: () -> Void

    init(image: String, size: CGFloat = 48, playsSound: Bool = true, action: @escaping () -> Void) {
        self.image = image
        self.systemName = nil
        self.size = size
        self.playsSound = playsSound
        self.action = action
    }

    init(systemName: String, size: CGFloat = 48, playsSound: Bool = true, action: @escaping () -> Void) {
        self.image = nil
        self.systemName = systemName
        self.size = size
        self.playsSound = playsSound
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let image = image {
                    Image(image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.67, height: size * 0.67)
                } else if let systemName = systemName {
                    Image(systemName: systemName)
                        .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(BooIconButtonStyle(size: size, playsSound: playsSound))
        .accessibilityLabel(Text(image ?? systemName ?? ""))
    }
}

/// ButtonStyle behind BooIconButton, usable on any square label.
struct BooIconButtonStyle: ButtonStyle {
    var size: CGFloat = 48
    var playsSound: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        return BooIconButtonBody(label: configuration.label, isPressed: configuration.isPressed, size: size, playsSound: playsSound)
    }
}

private struct BooIconButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    let size: CGFloat
    let playsSound: Bool

    @EnvironmentObject private var services: GameServices

    var body: some View {
        let colors = BooButtonColors(
            top: BooUIHex.color("#8A68F0"), mid: BooUIHex.color("#7552DE"), bottom: BooUIHex.color("#5F3CCB"),
            lip: BooUIHex.color("#331A86"), text: Color.white
        )
        return label
            .frame(width: size, height: size)
            .background(BooPillBackground(colors: colors, cornerRadius: size * 0.375, isPressed: isPressed, lip: 4))
            .offset(y: isPressed ? 4 : 0)
            .scaleEffect(isPressed ? 0.985 : 1)
            .padding(.bottom, 4)
            .animation(.easeOut(duration: 0.08), value: isPressed)
            .contentShape(Rectangle())
            .onChange(of: isPressed) { _, pressed in
                if pressed && playsSound {
                    services.feel(.button)
                }
            }
    }
}

/// The round-cornered close "x" that sits on a panel's top-right corner (.x): 46 pt violet.
struct BooCloseButton: View {
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    var body: some View {
        BooIconButton(systemName: "xmark", size: 46, action: action)
    }
}

// MARK: - Panels and cards

/// The pink title ribbon (.ribbon): DynaPuff 25, white, pink gradient, 5 pt lip.
struct BooRibbon: View {
    let text: String

    @Environment(\.theme) private var theme

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        let colors = theme.palette.ribbon
        return Text(text)
            .font(theme.booFont(.ribbon))
            .foregroundStyle(Color.white)
            .shadow(color: BooUIHex.color("#780A46BF"), radius: 0, x: 0, y: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 30)
            .padding(.top, 7)
            .padding(.bottom, 9)
            .background(BooPillBackground(colors: colors, cornerRadius: 20, isPressed: false, lip: 5))
            .padding(.bottom, 5)
    }
}

/// A modal panel: dim scrim, then the violet panel springs in (scale 0.7 and 30 pt low -> normal, 420 ms,
/// the prototype's cubic-bezier(.3,1.5,.5,1)) and plays "popup". Reduce Motion: a plain fade.
///
///     BooPanel(ribbon: L("win.perfect")) {
///         BooStars(count: 3)
///         BooButton(L("win.next"), size: .big, fullWidth: true) { next() }
///     }
///
/// - ribbon: pink title half above the top edge (nil = none).  - onClose: shows the "x" when set.
/// - showsScrim: false when the caller draws its own backdrop.  - maxWidth: 352 like the prototype.
/// - playsPopup: false if the screen plays its own sting (fail plays "fail" as the panel slides in).
/// Content is laid out in a VStack with 14 pt spacing, centered.
struct BooPanel<Content: View>: View {
    let ribbon: String?
    let showsScrim: Bool
    let maxWidth: CGFloat
    let playsPopup: Bool
    let onClose: (() -> Void)?
    let content: Content

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var services: GameServices
    @State private var isShown = false

    init(
        ribbon: String? = nil,
        showsScrim: Bool = true,
        maxWidth: CGFloat = 352,
        playsPopup: Bool = true,
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.ribbon = ribbon
        self.showsScrim = showsScrim
        self.maxWidth = maxWidth
        self.playsPopup = playsPopup
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        ZStack {
            if showsScrim {
                theme.palette.scrim
                    .ignoresSafeArea()
                    .opacity(isShown ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: isShown)
            }
            panel
                .frame(maxWidth: maxWidth)
                .padding(.horizontal, 22)
                .scaleEffect(isShown || reduceMotion ? 1 : 0.7)
                .offset(y: isShown || reduceMotion ? 0 : 30)
                .opacity(isShown ? 1 : 0)
        }
        .onAppear {
            if playsPopup {
                services.feel(.panel)
            }
            let curve: Animation = reduceMotion
                ? Animation.easeOut(duration: 0.2)
                : Animation.timingCurve(0.3, 1.5, 0.5, 1, duration: theme.seconds("panel"))
            withAnimation(curve) {
                isShown = true
            }
        }
    }

    private var panel: some View {
        let radius = theme.radiusToken("panel")
        let palette = theme.palette
        let fill = EllipticalGradient(
            stops: [
                Gradient.Stop(color: palette.panelTop, location: 0),
                Gradient.Stop(color: palette.panelMid, location: 0.48),
                Gradient.Stop(color: palette.panelBottom, location: 1)
            ],
            center: .top,
            startRadiusFraction: 0,
            endRadiusFraction: 0.95
        )
        return VStack(spacing: 14) {
            content
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, ribbon == nil ? 24 : 46)
        .padding(.horizontal, theme.spacingToken("panel"))
        .padding(.bottom, 24)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: radius + 8, style: .continuous)
                    .fill(palette.panelOuter)
                    .padding(-8)
                    .shadow(color: BooUIHex.color("#040014A6"), radius: 25, x: 0, y: 24)
                RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                    .fill(palette.panelBorder)
                    .padding(-4)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.28), Color.white.opacity(0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.08)
                        ),
                        lineWidth: 3
                    )
            }
        )
        .overlay(alignment: .top) {
            if let ribbon = ribbon {
                BooRibbon(ribbon)
                    .offset(y: -24)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onClose = onClose {
                BooCloseButton(action: onClose)
                    .offset(x: 8, y: -14)
            }
        }
    }
}

/// The violet card (.card): radius 24, lilac ring, soft shadow, 14 pt padding. Content is placed as given.
///
///     BooCard { HStack { ... } }
///     BooCard(padding: 0, highlighted: true) { ... }   // gold ring, like a selected plan or lit room
struct BooCard<Content: View>: View {
    let padding: CGFloat
    let highlighted: Bool
    let content: Content

    @Environment(\.theme) private var theme

    init(padding: CGFloat = 14, highlighted: Bool = false, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.highlighted = highlighted
        self.content = content()
    }

    var body: some View {
        let radius = theme.radiusToken("card")
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .padding(padding)
            .background(
                shape
                    .fill(
                        LinearGradient(
                            colors: [BooUIHex.color("#4E34AAF0"), BooUIHex.color("#301C76F2")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: BooUIHex.color("#08021C6B"), radius: 10, x: 0, y: 10)
            )
            .overlay(
                shape.strokeBorder(
                    highlighted ? BooUIHex.color("#FFCF5A") : BooUIHex.color("#967AFAA6"),
                    lineWidth: highlighted ? 3.5 : 2.5
                )
            )
    }
}

/// The gold progress bar (.bar): 16 pt, dark track, gold fill. `value` from 0 to 1.
struct BooProgressBar: View {
    let value: Double
    var height: CGFloat = 16

    init(value: Double, height: CGFloat = 16) {
        self.value = value
        self.height = height
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(BooUIHex.color("#120634CC"))
                Capsule()
                    .fill(
                        LinearGradient(
                            stops: [
                                Gradient.Stop(color: BooUIHex.color("#FFF0A0"), location: 0),
                                Gradient.Stop(color: BooUIHex.color("#FFB52E"), location: 0.55),
                                Gradient.Stop(color: BooUIHex.color("#FF8A1F"), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: max(value > 0 ? height : 0, proxy.size.width * CGFloat(min(1, max(0, value)))))
            }
        }
        .frame(height: height)
    }
}

// MARK: - Coins, top bar, stars, background

/// The coin counter (.pill): 42 pt dark capsule, coin icon, DynaPuff number that rolls when it changes,
/// and a teal "+" when `onAdd` is set (opens the shop).
///
///     BooCoinPill(coins: economy.coins, onAdd: { nav.go(.shop) })
struct BooCoinPill: View {
    let coins: Int
    let onAdd: (() -> Void)?

    @Environment(\.theme) private var theme

    init(coins: Int, onAdd: (() -> Void)? = nil) {
        self.coins = coins
        self.onAdd = onAdd
    }

    var body: some View {
        HStack(spacing: 6) {
            Image("icon_coin")
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
                .padding(.leading, 1)
            Text("\(coins)")
                .monospacedDigit()
                .font(theme.font(.display, size: 18))
                .foregroundStyle(theme.palette.text)
                .lineLimit(1)
                .frame(minWidth: 34)
                .contentTransition(.numericText(value: Double(coins)))
                .animation(.easeOut(duration: 0.3), value: coins)
            if let onAdd = onAdd {
                Button(action: onAdd) {
                    Text("+")
                        .font(theme.font(.display, size: 22))
                        .foregroundStyle(BooUIHex.color("#05332F"))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(BooPlusButtonStyle())
            } else {
                Color.clear.frame(width: 4, height: 1)
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .frame(height: 42)
        .background(
            Capsule()
                .fill(BooUIHex.color("#16093CCC"))
                .overlay(
                    Capsule()
                        .stroke(Color.black.opacity(0.5), lineWidth: 3)
                        .blur(radius: 2)
                        .offset(y: 2)
                        .clipShape(Capsule())
                )
        )
        .overlay(Capsule().strokeBorder(BooUIHex.color("#9476F08C"), lineWidth: 2))
        .accessibilityElement(children: .combine)
    }
}

private struct BooPlusButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        return BooPlusButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct BooPlusButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool

    @EnvironmentObject private var services: GameServices

    var body: some View {
        let colors = BooButtonColors(
            top: BooUIHex.color("#A6FFF0"), mid: BooUIHex.color("#60E4D2"), bottom: BooUIHex.color("#26C3B0"),
            lip: BooUIHex.color("#0A6A64"), text: BooUIHex.color("#05332F")
        )
        return label
            .background(BooPillBackground(colors: colors, cornerRadius: 12, isPressed: isPressed, lip: 2))
            .offset(y: isPressed ? 2 : -1)
            .animation(.easeOut(duration: 0.08), value: isPressed)
            .contentShape(Rectangle().inset(by: -8))
            .onChange(of: isPressed) { _, pressed in
                if pressed {
                    services.feel(.button)
                }
            }
    }
}

/// The screen header (.top): 56 pt, 14 pt side padding, DynaPuff 24 title with its purple shadow and glow,
/// centered between whatever is on the left and right.
///
///     BooTopBar(title: L("shop.title")) { BooIconButton(image: "icon_gear") { ... } } trailing: { BooCoinPill(coins: 1240) }
///     BooTopBar(title: L("shop.title"), icon: "icon_gear", onIcon: { ... }, coins: 1240, onAddCoins: { ... })
struct BooTopBar<Leading: View, Trailing: View>: View {
    let title: String?
    let leading: Leading
    let trailing: Trailing

    @Environment(\.theme) private var theme

    init(title: String?, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            leading
            Spacer(minLength: 4)
            if let title = title {
                BooTitleText(title)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, theme.spacingToken("screen"))
        .padding(.vertical, 4)
        .frame(height: 56)
    }
}

extension BooTopBar where Leading == AnyView, Trailing == AnyView {
    /// Icon button on the left (nil = an empty 48 pt slot), coin pill on the right (nil coins = an empty slot).
    init(
        title: String?,
        icon: String? = nil,
        onIcon: (() -> Void)? = nil,
        coins: Int? = nil,
        onAddCoins: (() -> Void)? = nil
    ) {
        self.title = title
        if let icon = icon {
            let action: () -> Void = onIcon ?? {}
            self.leading = AnyView(BooIconButton(image: icon, action: action))
        } else {
            self.leading = AnyView(Color.clear.frame(width: 48, height: 48))
        }
        if let coins = coins {
            self.trailing = AnyView(BooCoinPill(coins: coins, onAdd: onAddCoins))
        } else {
            self.trailing = AnyView(Color.clear.frame(width: 48, height: 48))
        }
    }
}

/// A screen title: DynaPuff 24 (tokens type.display.sizes.title), cream, 3 pt purple drop and a violet glow.
struct BooTitleText: View {
    let text: String
    var size: CGFloat?

    @Environment(\.theme) private var theme

    init(_ text: String, size: CGFloat? = nil) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(theme.booFont(.title, size: size))
            .foregroundStyle(theme.palette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .shadow(color: BooUIHex.color("#2A1170"), radius: 0, x: 0, y: 3)
            .shadow(color: BooUIHex.color("#A078FFB3"), radius: 11, x: 0, y: 0)
    }
}

/// Three win stars (.stars): outer ones 86 pt tilted -12/+12 degrees, middle one 104 pt and raised 8 pt.
/// Earned stars land one by one (260 ms apart, 500 ms pop from 2.4x and -60 degrees) with star1..star3 sound
/// and vibration. Empty slots show icon_star0.
///
///     BooStars(count: 2)                              // animates on appear
///     BooStars(count: 3, animated: false, size: 40)   // still, smaller (scales everything)
struct BooStars: View {
    let count: Int
    let animated: Bool
    let size: CGFloat
    let playsFeel: Bool

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var services: GameServices
    @State private var landed = 0

    /// - count: 0...3 earned stars.  - size: side of the outer stars (middle = size * 104 / 86).
    init(count: Int, animated: Bool = true, size: CGFloat = 86, playsFeel: Bool = true) {
        self.count = min(3, max(0, count))
        self.animated = animated
        self.size = size
        self.playsFeel = playsFeel
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2 * size / 86) {
            star(0)
            star(1)
            star(2)
        }
        .frame(height: size * 96 / 86 + 8)
        .task(id: count) {
            await land()
        }
    }

    private func star(_ index: Int) -> some View {
        let side: CGFloat = index == 1 ? size * 104 / 86 : size
        let tilt: Double = index == 0 ? -12 : (index == 2 ? 12 : 0)
        let isEarned = index < count
        let isIn = index < landed
        return ZStack {
            Image("icon_star0")
                .resizable()
                .scaledToFit()
            if isEarned {
                Image("icon_star")
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(isIn ? 1 : 2.4)
                    .rotationEffect(.degrees(isIn ? 0 : -60))
                    .opacity(isIn ? 1 : 0)
            }
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(tilt))
        .padding(.bottom, index == 1 ? 8 * size / 86 : 0)
    }

    @MainActor
    private func land() async {
        if !animated || reduceMotion {
            landed = count
            return
        }
        landed = 0
        let gap = theme.seconds("starGap")
        let pop = theme.seconds("star")
        for index in 0..<count {
            try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000_000))
            if Task.isCancelled { return }
            withAnimation(Animation.timingCurve(0.3, 1.7, 0.5, 1, duration: pop)) {
                landed = index + 1
            }
            if playsFeel {
                services.feel(.star(index + 1))
            }
        }
    }
}

/// A full-screen room picture with the prototype's top/bottom shade (#shade), on the night color.
/// `name` is a room ("attic", "porch", "kitchen", "library", "cellar", "tower", "sky") or an asset name ("bg_attic").
/// Changing `name` cross-fades in 400 ms. `shade` 0...1 scales the dark gradient (1 = prototype).
///
///     ZStack { BooBackground(name: "attic"); content }
struct BooBackground: View {
    let name: String
    let shade: Double

    @Environment(\.theme) private var theme

    init(name: String, shade: Double = 1) {
        self.name = name
        self.shade = shade
    }

    private var imageName: String {
        return name.hasPrefix("bg_") ? name : "bg_\(name)"
    }

    var body: some View {
        ZStack {
            theme.palette.night
            Color.clear
                .overlay(
                    Image(imageName)
                        .resizable()
                        .scaledToFill()
                )
                .clipped()
                .id(imageName)
                .transition(.opacity)
            LinearGradient(
                stops: [
                    Gradient.Stop(color: BooUIHex.color("#0E062A").opacity(0.72), location: 0),
                    Gradient.Stop(color: BooUIHex.color("#0E062A").opacity(0.20), location: 0.16),
                    Gradient.Stop(color: BooUIHex.color("#0E062A").opacity(0.10), location: 0.40),
                    Gradient.Stop(color: BooUIHex.color("#0E062A").opacity(0.12), location: 0.70),
                    Gradient.Stop(color: BooUIHex.color("#0E062A").opacity(0.70), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(min(1, max(0, shade)))
            .animation(.easeInOut(duration: 0.8), value: shade)
        }
        .animation(.easeInOut(duration: 0.4), value: imageName)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
