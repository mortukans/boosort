import SwiftUI

// Private building blocks for the meta screens (house, families, daily, endless, gift).
// Agent G's shared components in Game/UI can replace these later; they are prefixed BooMeta so nothing clashes.

enum BooMetaLayout {
    /// Space kept free at the bottom of tab screens (House, Families) for BooShell's tab bar: tab bar 62 + a little.
    static let tabBarReserve: CGFloat = 74
    static let side: CGFloat = 14
    static let panelWidth: CGFloat = 352
}

extension Color {
    /// 0xRRGGBB.
    init(booMetaHex hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255,
            opacity: alpha
        )
    }
}

extension Theme {
    /// A token color, or the given fallback when the path is missing.
    func booMetaColor(_ path: String, _ fallback: UInt32) -> Color {
        return color(path: path) ?? Color(booMetaHex: fallback)
    }

    func booMetaGhostColor(_ family: Int) -> Color {
        let id = GhostFamily(rawValue: family)?.id ?? "ember"
        let fallback: [UInt32] = [
            0xFF3B45, 0xFF8A1F, 0xFFD024, 0xA5F02A, 0x12C274, 0x2FE6EA,
            0x2F7DFF, 0x7F45FF, 0xFF7CC3, 0xC07A45, 0xDFE8FF, 0x5A63E8
        ]
        let index = max(0, min(11, family))
        return booMetaColor("colors.ghosts.\(id)", fallback[index])
    }
}

/// The prototype's #shade: dark behind the header and at the bottom, clear in the middle.
struct BooRoomShade: View {
    var body: some View {
        let night = Color(red: 14 / 255, green: 6 / 255, blue: 42 / 255)
        LinearGradient(
            stops: [
                .init(color: night.opacity(0.72), location: 0),
                .init(color: night.opacity(0.20), location: 0.16),
                .init(color: night.opacity(0.10), location: 0.40),
                .init(color: night.opacity(0.12), location: 0.70),
                .init(color: night.opacity(0.70), location: 1)
            ],
            startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }
}

/// Room picture behind a screen, darkened.
struct BooMetaBackground: View {
    let image: String
    var shade: Double = 0.45

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(booMetaHex: 0x150B36)
                Image(image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                Color(booMetaHex: 0x0B0522).opacity(shade)
                BooRoomShade()
                BooDust(room: String(image.dropFirst(3)))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// B-073: 20 soft lights that drift up slowly in front of the room picture and behind everything else (fx.dust in the
/// prototype's main.js: size, speed, sway and brightness are the same). One Canvas, 20 pictures a second.
struct BooDust: View {
    @Environment(\.booIsCalm) private var isCalm
    /// The room of the picture behind: every room has its own light.
    let room: String

    private struct Speck {
        let x: Double
        let y: Double
        /// Points.
        let radius: Double
        /// Part of the height per second.
        let speed: Double
        let phase: Double
    }

    private static let specks: [Speck] = (0..<20).map { _ in
        Speck(x: Double.random(in: 0...1), y: Double.random(in: 0...1), radius: Double.random(in: 3...12),
              speed: Double.random(in: 0.004...0.016), phase: Double.random(in: 0...9))
    }

    private var color: Color {
        switch room {
        case "porch": return Color(booMetaHex: 0xFFCF8A)
        case "kitchen": return Color(booMetaHex: 0xC8FFD8)
        case "cellar": return Color(booMetaHex: 0xA8F0FF)
        case "tower": return Color(booMetaHex: 0xFFF0B8)
        default: return Color(booMetaHex: 0xFFD9A0)
        }
    }

    var body: some View {
        if !isCalm {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: ShellArt.isStill)) { context in
                let time: Double = ShellArt.isStill ? 0 : context.date.timeIntervalSinceReferenceDate
                Canvas { canvas, size in
                    draw(&canvas, size: size, time: time)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(_ canvas: inout GraphicsContext, size: CGSize, time: Double) {
        canvas.blendMode = .plusLighter
        let light = Gradient(colors: [color, color.opacity(0)])
        for speck in BooDust.specks {
            // From just below the bottom to just above the top, then again.
            var y: Double = (speck.y - speck.speed * time).truncatingRemainder(dividingBy: 1.06)
            if y < -0.03 { y += 1.06 }
            let x: Double = speck.x + sin(time / 2.6 + speck.phase) * 0.02
            let center = CGPoint(x: x * size.width, y: y * size.height)
            let box = CGRect(x: center.x - speck.radius, y: center.y - speck.radius,
                             width: speck.radius * 2, height: speck.radius * 2)
            canvas.opacity = 0.2 + 0.16 * sin(speck.phase + time / 0.9)
            canvas.fill(Path(ellipseIn: box), with: .radialGradient(
                light, center: center, startRadius: 0, endRadius: speck.radius))
        }
    }
}

/// Square violet icon button (back, settings, close).
struct BooMetaIconButton: View {
    enum Icon {
        case back, gear, close
    }

    @EnvironmentObject private var services: GameServices
    @Environment(\.theme) private var theme
    let icon: Icon
    var size: CGFloat = 48
    let action: () -> Void

    var body: some View {
        Button {
            services.feel(.button)
            action()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.375, style: .continuous)
                    .fill(theme.booMetaColor("colors.button.violet.lip", 0x371A93))
                    .offset(y: 4)
                RoundedRectangle(cornerRadius: size * 0.375, style: .continuous)
                    .fill(LinearGradient(
                        colors: [theme.booMetaColor("colors.button.violet.top", 0xA98AFF),
                                 theme.booMetaColor("colors.button.violet.bottom", 0x6238D6)],
                        startPoint: .top, endPoint: .bottom))
                iconView
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(BooMetaPressStyle())
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .back:
            Image(systemName: "chevron.left")
                .font(.system(size: size * 0.42, weight: .heavy))
                .foregroundColor(.white)
        case .close:
            Image(systemName: "xmark")
                .font(.system(size: size * 0.4, weight: .heavy))
                .foregroundColor(.white)
        case .gear:
            Image("icon_gear")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.62, height: size * 0.62)
        }
    }

    private var accessibilityText: String {
        switch icon {
        case .back: return L("btn.back")
        case .gear: return L("settings.title")
        case .close: return L("btn.close")
        }
    }
}

/// Shrinks a little while pressed.
struct BooMetaPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Coins with a plus; tap opens the shop.
struct BooMetaCoinPill: View {
    @EnvironmentObject private var services: GameServices
    @Environment(\.theme) private var theme
    let coins: Int
    let action: () -> Void

    var body: some View {
        Button {
            services.feel(.button)
            action()
        } label: {
            HStack(spacing: 6) {
                Image("icon_coin")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                Text(verbatim: String(coins))
                    .contentTransition(.numericText(value: Double(coins)))
                    .animation(.easeOut(duration: 0.7), value: coins)
                    .font(theme.font(.display, size: 19))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.booMetaColor("colors.button.teal.mid", 0x40DCC6))
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .black))
                        .foregroundColor(theme.booMetaColor("colors.button.teal.text", 0x05332F))
                }
                .frame(width: 30, height: 30)
            }
            .padding(.leading, 6)
            .padding(.trailing, 5)
            .frame(height: 44)
            .background(
                Capsule().fill(Color(booMetaHex: 0x150B36, alpha: 0.85))
            )
            .overlay(
                Capsule().stroke(theme.booMetaColor("colors.line", 0x7D5FE0), lineWidth: 2)
            )
        }
        .buttonStyle(BooMetaPressStyle())
        .accessibilityLabel(Text(L("a11y.coins", n: coins)))
    }
}

/// Left button, title, coin pill, optional sub line.
struct BooMetaTopBar: View {
    @Environment(\.theme) private var theme
    let title: String
    var subtitle: String? = nil
    let icon: BooMetaIconButton.Icon
    let coins: Int
    let onIcon: () -> Void
    let onCoins: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                BooMetaIconButton(icon: icon, action: onIcon)
                Text(title)
                    .font(theme.font(.display, size: 24))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .shadow(color: Color(booMetaHex: 0x2B1470), radius: 0, x: 0, y: 2)
                BooMetaCoinPill(coins: coins, action: onCoins)
            }
            if let subtitle = subtitle {
                Text(subtitle)
                    .font(theme.font(.bodyBold, size: 17))
                    .foregroundColor(Color(booMetaHex: 0xE4D9FF))
            }
        }
        .padding(.horizontal, BooMetaLayout.side)
        .padding(.top, 4)
    }
}

/// Glossy big button: primary (gold), violet, or teal (rewarded ads only).
struct BooMetaButton: View {
    enum Kind {
        case primary, violet, teal
    }

    @Environment(\.theme) private var theme
    let title: String
    var kind: Kind = .primary
    var icon: String? = nil
    var height: CGFloat = 64
    var fontSize: CGFloat = 24
    let action: () -> Void

    private var key: String {
        switch kind {
        case .primary: return "primary"
        case .violet: return "violet"
        case .teal: return "teal"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon = icon {
                    Image(icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: height * 0.5, height: height * 0.5)
                }
                Text(title)
                    .font(theme.font(.display, size: fontSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundColor(textColor)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(face)
        }
        .buttonStyle(BooMetaPressStyle())
    }

    private var textColor: Color {
        switch kind {
        case .primary: return theme.booMetaColor("colors.button.primary.text", 0x3D1A00)
        case .violet: return theme.booMetaColor("colors.button.violet.text", 0xFFFFFF)
        case .teal: return theme.booMetaColor("colors.button.teal.text", 0x05332F)
        }
    }

    private var face: some View {
        let radius = height * 0.44
        let top: UInt32
        let mid: UInt32
        let bottom: UInt32
        let lip: UInt32
        switch kind {
        case .primary: top = 0xFFE07A; mid = 0xFFBD35; bottom = 0xFF9A1F; lip = 0xA84300
        case .violet: top = 0xA98AFF; mid = 0x7A52EE; bottom = 0x6238D6; lip = 0x371A93
        case .teal: top = 0xA6FFF0; mid = 0x40DCC6; bottom = 0x1FB9A8; lip = 0x0A6A64
        }
        let base = "colors.button.\(key)."
        return ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(theme.booMetaColor(base + "lip", lip))
                .offset(y: 6)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(
                    colors: [theme.booMetaColor(base + "top", top),
                             theme.booMetaColor(base + "mid", mid),
                             theme.booMetaColor(base + "bottom", bottom)],
                    startPoint: .top, endPoint: .bottom))
            VStack {
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(height: height * 0.18)
                    .padding(.horizontal, height * 0.3)
                    .padding(.top, height * 0.08)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Violet rounded card (panel colors).
struct BooMetaCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var radius: CGFloat = 34
    let content: Content

    init(radius: CGFloat = 34, @ViewBuilder content: () -> Content) {
        self.radius = radius
        self.content = content()
    }

    var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [theme.booMetaColor("colors.panelMid", 0x43299F),
                                 theme.booMetaColor("colors.panelBottom", 0x2D1974)],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(theme.booMetaColor("colors.panelBorder", 0x9A7CF7).opacity(0.8), lineWidth: 3)
            )
    }
}

/// A sheet panel (BooShell draws the scrim and the spring-in): centered panel with a pink ribbon title and an X.

struct BooMetaSheetFrame<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let onClose: () -> Void
    let content: Content

    init(title: String, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        ZStack {
            ZStack(alignment: .top) {
                content
                    .padding(.horizontal, 22)
                    .padding(.top, 52)
                    .padding(.bottom, 26)
                    .frame(maxWidth: BooMetaLayout.panelWidth)
                    .background(
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .fill(LinearGradient(
                                colors: [theme.booMetaColor("colors.panelTop", 0x6A47D8),
                                         theme.booMetaColor("colors.panelMid", 0x43299F),
                                         theme.booMetaColor("colors.panelBottom", 0x2D1974)],
                                startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .stroke(theme.booMetaColor("colors.panelBorder", 0x9A7CF7), lineWidth: 4)
                    )
                ribbon
                    .offset(y: -26)
                HStack {
                    Spacer()
                    BooMetaIconButton(icon: .close, size: 46, action: onClose)
                        .offset(x: 10, y: -14)
                }
                .frame(maxWidth: BooMetaLayout.panelWidth)
            }
            .padding(.horizontal, 20)
        }
    }

    private var ribbon: some View {
        Text(title)
            .font(theme.font(.display, size: 25))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 26)
            .frame(height: 52)
            .background(
                ZStack {
                    Capsule()
                        .fill(theme.booMetaColor("colors.ribbon.lip", 0x8A1250))
                        .offset(y: 5)
                    Capsule()
                        .fill(LinearGradient(
                            colors: [theme.booMetaColor("colors.ribbon.top", 0xFF8FC0),
                                     theme.booMetaColor("colors.ribbon.mid", 0xEE3F8C),
                                     theme.booMetaColor("colors.ribbon.bottom", 0xD42877)],
                            startPoint: .top, endPoint: .bottom))
                }
            )
            .frame(maxWidth: 280)
    }
}

/// Short message at the bottom of a screen. Set `text`, it hides itself after 1.5 s.
struct BooMetaToast: View {
    @Environment(\.theme) private var theme
    @Binding var text: String?

    var body: some View {
        VStack {
            Spacer()
            if let message = text {
                Text(message)
                    .font(theme.font(.bodyBold, size: 17))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color(booMetaHex: 0x150B36, alpha: 0.92)))
                    .overlay(Capsule().stroke(Color(booMetaHex: 0x7D5FE0), lineWidth: 2))
                    .padding(.bottom, 110)
                    .transition(.opacity)
                    .task(id: message) {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if text == message {
                            withAnimation(.easeOut(duration: 0.2)) { text = nil }
                        }
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A free ghost picture with its colored glow behind.
struct BooMetaGhost: View {
    @Environment(\.theme) private var theme
    let family: Int
    var mood: String = "idle"
    var width: CGFloat = 100
    var glow: Double = 0.55

    var body: some View {
        let id = GhostFamily(rawValue: family)?.id ?? "ember"
        // `width` is the body, as in the prototype. The picture is 140 wide with a body of 102.
        Image("ghost_\(id)_free_\(mood)")
            .resizable()
            .scaledToFit()
            .frame(width: width * 1.37, height: width * 1.54)
            // A background, so the glow never makes the layout wider.
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: [theme.booMetaGhostColor(family).opacity(glow), theme.booMetaGhostColor(family).opacity(0)],
                        center: .center, startRadius: 0, endRadius: width * 0.9))
                    .frame(width: width * 1.9, height: width * 1.9)
                    .allowsHitTesting(false)
            }
        .accessibilityLabel(L("ghost.\(id)"))
    }
}

/// Soft warm halo for hero pictures.
struct BooMetaHalo: View {
    let color: Color
    var size: CGFloat = 320

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }
}

/// Orange progress bar.
struct BooMetaBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(booMetaHex: 0x180944, alpha: 0.7))
                Capsule()
                    .fill(LinearGradient(colors: [Color(booMetaHex: 0xFFE07A), Color(booMetaHex: 0xFF9A1F)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: max(12, geo.size.width * CGFloat(max(0, min(1, fraction)))))
            }
        }
        .frame(height: 16)
    }
}
