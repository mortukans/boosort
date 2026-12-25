import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// Play panels: pause (10), win (12), fail (13), need more (14), new twist (09),
// endless over (18), daily reminder. Owner: agent B.
// Panels: at most 352 pt wide, radius 34, pink ribbon half above the edge (SCREENS.md).
// ─────────────────────────────────────────────────────────────────────────────

extension Theme {
    /// A token color by path ("colors.panelTop"), or the fallback.
    func bpColor(_ path: String, _ fallback: Color) -> Color {
        return color(path: path) ?? fallback
    }
}

// MARK: - Buttons

enum BPButtonKind {
    case primary, violet, teal

    var key: String {
        switch self {
        case .primary: return "primary"
        case .violet: return "violet"
        case .teal: return "teal"
        }
    }
}

/// The candy button from the prototype: three-stop gradient, darker lip below, sinks when pressed.
struct BPButtonStyle: ButtonStyle {
    let theme: Theme
    var kind: BPButtonKind = .primary
    var height: CGFloat = 62

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let base = "colors.button.\(kind.key)"
        let top = theme.bpColor("\(base).top", Color(red: 1, green: 0.88, blue: 0.48))
        let mid = theme.bpColor("\(base).mid", Color(red: 1, green: 0.74, blue: 0.21))
        let bottom = theme.bpColor("\(base).bottom", Color(red: 1, green: 0.6, blue: 0.12))
        let lip = theme.bpColor("\(base).lip", Color(red: 0.66, green: 0.26, blue: 0))
        let text = theme.bpColor("\(base).text", Color(red: 0.24, green: 0.1, blue: 0))
        let shape = RoundedRectangle(cornerRadius: min(28, height * 0.42), style: .continuous)
        return configuration.label
            .font(theme.font(.display, size: min(24, height * 0.36)))
            .foregroundStyle(text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(
                shape
                    .fill(LinearGradient(colors: [top, mid, bottom], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) { BooGloss(height: height) }
            )
            .offset(y: isDown ? 4 : 0)
            .background(shape.fill(lip).offset(y: 6))
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.3), radius: 8, x: 0, y: 8)
            .padding(.bottom, 6)
            .scaleEffect(isDown ? 0.97 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: isDown)
            .contentShape(Rectangle())
    }
}

/// Text with an optional picture in front (video, coin).
struct BPButtonLabel: View {
    let text: String
    var icon: String?

    var body: some View {
        HStack(spacing: 10) {
            if let icon = icon {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
            }
            Text(text)
        }
    }
}

/// 48-pt square violet button of the header: pause, restart, home, close.
struct BPIconButton: View {
    @Environment(\.theme) private var theme
    let systemName: String?
    let imageName: String?
    let label: String
    var drawsPause = false
    var size: CGFloat = 48
    let action: () -> Void

    init(systemName: String?, imageName: String?, label: String, drawsPause: Bool = false, size: CGFloat = 48,
         action: @escaping () -> Void) {
        self.systemName = systemName
        self.imageName = imageName
        self.label = label
        self.drawsPause = drawsPause
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if drawsPause {
                    HStack(spacing: size * 0.13) {
                        RoundedRectangle(cornerRadius: 2.5).fill(Color.white).frame(width: size * 0.15, height: size * 0.5)
                        RoundedRectangle(cornerRadius: 2.5).fill(Color.white).frame(width: size * 0.15, height: size * 0.5)
                    }
                } else if let imageName = imageName {
                    Image(imageName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.66, height: size * 0.66)
                } else if let systemName = systemName {
                    Image(systemName: systemName)
                        .font(.system(size: size * 0.42, weight: .black))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(BPSquareButtonStyle(theme: theme, size: size))
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(label)
    }
}

struct BPSquareButtonStyle: ButtonStyle {
    let theme: Theme
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: size * 0.375, style: .continuous)
        let top = theme.bpColor("colors.button.violet.top", Color(red: 0.66, green: 0.54, blue: 1))
        let bottom = theme.bpColor("colors.button.violet.bottom", Color(red: 0.38, green: 0.22, blue: 0.84))
        let lip = theme.bpColor("colors.button.violet.lip", Color(red: 0.22, green: 0.1, blue: 0.58))
        return configuration.label
            .background(shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)))
            .offset(y: isDown ? 3 : 0)
            .background(shape.fill(lip).offset(y: 5))
            .padding(.bottom, 5)
            .scaleEffect(isDown ? 0.95 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: isDown)
            .contentShape(Rectangle())
    }
}

// MARK: - Panel frame

struct BPPanelFrame<Content: View>: View {
    @Environment(\.theme) private var theme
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
        return VStack(spacing: 0) {
            content
        }
        .padding(.horizontal, 22)
        .padding(.top, 46)
        .padding(.bottom, 22)
        .frame(maxWidth: 352)
        .background(
            shape.fill(LinearGradient(
                colors: [
                    theme.bpColor("colors.panelTop", Color(red: 0.42, green: 0.28, blue: 0.85)),
                    theme.bpColor("colors.panelMid", Color(red: 0.26, green: 0.16, blue: 0.62)),
                    theme.bpColor("colors.panelBottom", Color(red: 0.18, green: 0.1, blue: 0.45))
                ],
                startPoint: .top, endPoint: .bottom))
        )
        .overlay(shape.strokeBorder(theme.bpColor("colors.panelBorder", Color(red: 0.6, green: 0.49, blue: 0.97)), lineWidth: 4))
        .background(shape.fill(theme.bpColor("colors.panelOuter", Color(red: 0.17, green: 0.08, blue: 0.44))).padding(-4))
        .overlay(alignment: .top) {
            ribbon.offset(y: -26)
        }
        .overlay(alignment: .topTrailing) {
            if let onClose = onClose {
                BPIconButton(systemName: "xmark", imageName: nil, label: L("btn.close"), size: 52, action: onClose)
                    .offset(x: 12, y: -16)
            }
        }
        .padding(.horizontal, 19)
        .padding(.top, 30)
    }

    private var ribbon: some View {
        let top = theme.bpColor("colors.ribbon.top", Color(red: 1, green: 0.56, blue: 0.75))
        let mid = theme.bpColor("colors.ribbon.mid", Color(red: 0.93, green: 0.25, blue: 0.55))
        let bottom = theme.bpColor("colors.ribbon.bottom", Color(red: 0.83, green: 0.16, blue: 0.47))
        let lip = theme.bpColor("colors.ribbon.lip", Color(red: 0.54, green: 0.07, blue: 0.31))
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Text(title)
            .font(theme.font(.display, size: 25))
            .foregroundStyle(theme.color(.text))
            .shadow(color: lip.opacity(0.8), radius: 0, x: 0, y: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 30)
            .frame(height: 46)
            .background(shape.fill(LinearGradient(colors: [top, mid, bottom], startPoint: .top, endPoint: .bottom)))
            .background(shape.fill(lip).offset(y: 5))
            .padding(.horizontal, 36)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Soft colored light behind a hero picture.
struct BPHalo: View {
    var color: Color = Color(red: 1, green: 0.78, blue: 0.35)
    var size: CGFloat = 260

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.55), color.opacity(0)], center: .center,
                                 startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }
}

/// Body text of a panel.
struct BPPanelText: View {
    @Environment(\.theme) private var theme
    let text: String
    var size: CGFloat = 18

    var body: some View {
        Text(text)
            .font(theme.font(.body, size: size))
            .foregroundStyle(theme.color(.text))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small line under the buttons for "No video right now" and similar.
struct BPPanelNote: View {
    @Environment(\.theme) private var theme
    let text: String?

    var body: some View {
        if let text = text {
            Text(text)
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(theme.color(.textSoft))
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .transition(.opacity)
                // "No video right now" and the like: the only answer to the tap, so VoiceOver has to say it.
                .onChange(of: text, initial: true) { _, text in
                    UIAccessibility.post(notification: .announcement, argument: text)
                }
        }
    }
}

/// The round switch of the pause and settings panels.
struct BPSwitch: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack {
                Text(title)
                    .font(theme.font(.bodyBold, size: 19))
                    .foregroundStyle(theme.color(.text))
                Spacer()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn
                              ? theme.bpColor("colors.button.teal.mid", Color(red: 0.25, green: 0.86, blue: 0.78))
                              : Color.black.opacity(0.35))
                        .overlay(Capsule().strokeBorder(theme.bpColor("colors.line", Color.purple), lineWidth: 2))
                    Circle()
                        .fill(Color(red: 0.94, green: 0.92, blue: 1))
                        .padding(5)
                }
                .frame(width: 64, height: 38)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isOn)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - 10 Pause

struct BooPausePanel: View {
    @Environment(\.theme) private var theme
    @ObservedObject var save: SaveStore
    let showsRestart: Bool
    let onResume: () -> Void
    let onRestart: () -> Void
    let onHome: () -> Void
    let onRules: () -> Void

    var body: some View {
        BPPanelFrame(title: L("pause.title"), onClose: onResume) {
            VStack(spacing: 0) {
                BPSwitch(title: L("pause.sound"), isOn: setting(\.soundOn))
                divider
                BPSwitch(title: L("pause.music"), isOn: setting(\.musicOn))
                divider
                BPSwitch(title: L("pause.haptics"), isOn: setting(\.hapticsOn))
            }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(theme.bpColor("colors.line", Color.purple), lineWidth: 2))
            .padding(.bottom, 20)

            Button(action: onResume) { Text(L("btn.resume")) }
                .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 64))
            HStack(spacing: 14) {
                if showsRestart {
                    Button(action: onRestart) { Text(L("btn.restart")) }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .violet, height: 54))
                }
                Button(action: onHome) { Text(L("btn.home")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: .violet, height: 54))
            }
            .padding(.top, 10)
            Button(action: onRules) {
                Text(L("pause.rules"))
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(Color(red: 0.84, green: 0.76, blue: 1))
                    .underline()
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.bpColor("colors.line", Color.purple).opacity(0.6))
            .frame(height: 2)
            .padding(.horizontal, -16)
    }

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        let save = self.save
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in save.update { $0.settings[keyPath: path] = isOn } }
        )
    }
}

// MARK: - 12 Win

struct BPStarsRow: View {
    @EnvironmentObject private var services: GameServices
    @Environment(\.booIsCalm) private var isCalm
    let stars: Int
    @State private var shown = 0

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            star(1, size: 86).rotationEffect(.degrees(-12))
            star(2, size: 104).offset(y: -8)
            star(3, size: 86).rotationEffect(.degrees(12))
        }
        .padding(.top, 4)
        .onAppear {
            guard shown == 0 else { return }
            if isCalm { shown = stars }
            for index in 1...3 where index <= stars {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.26 * Double(index)) {
                    services.feel(.star(index))
                    guard !isCalm else { return }
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { shown = index }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stars) / 3")
    }

    private func star(_ index: Int, size: CGFloat) -> some View {
        let earned = index <= stars
        let visible = earned && index <= shown
        return ZStack {
            // An empty star is dark and smaller, so 1, 2 and 3 stars never look alike.
            Image("icon_star0")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.86, height: size * 0.86)
                .opacity(0.7)
            if earned {
                Image("icon_star")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: Color(red: 1, green: 0.85, blue: 0.3).opacity(0.7), radius: 10)
                    .scaleEffect(visible ? 1 : 2.4)
                    .rotationEffect(.degrees(visible ? 0 : -40))
                    .opacity(visible ? 1 : 0)
            }
        }
        .frame(width: size, height: size)
    }
}

struct BooWinPanel: View {
    @Environment(\.theme) private var theme
    /// Changes when a screen over the panel (the pass) opens or closes. The buttons are made new then: iOS kept an old
    /// place of Next for VoiceOver, 195 points too high (R02).
    var version = 0
    let info: BooWinInfo
    let didDouble: Bool
    let isBusy: Bool
    let note: String?
    let onNext: () -> Void
    let onDouble: () -> Void
    let onHome: () -> Void

    /// Counts up from 0 in 0.7 s after the last star, and up to the double after the video.
    @State private var counted = 0
    @Environment(\.booIsCalm) private var isCalm

    private func countCoins(to goal: Int, after delay: Double) async {
        let from = counted
        guard goal != from else { return }
        if !isCalm, !ShellArt.isStill {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            for step in 1..<20 {
                if Task.isCancelled { return }
                counted = from + (goal - from) * step / 20
                try? await Task.sleep(nanoseconds: 35_000_000)
            }
        }
        if !Task.isCancelled { counted = goal }
    }

    var body: some View {
        BPPanelFrame(title: L(info.stars >= 3 ? "win.perfect" : "win.title")) {
                BPStarsRow(stars: info.stars)
                Text(info.isDaily ? L("win.daily") : L("win.sub", n: info.level))
                    .font(theme.font(.display, size: 22))
                    .foregroundStyle(theme.color(.text))
                    .padding(.top, 12)
                    .multilineTextAlignment(.center)
                if let line = movesLine {
                    Text(line)
                        .font(theme.font(.body, size: 17))
                        .foregroundStyle(theme.color(.text))
                }
                if info.coins > 0 {
                    HStack(spacing: 8) {
                        Image("icon_coin").resizable().scaledToFit().frame(width: 46, height: 46)
                        Text("+\(counted)")
                            .monospacedDigit()
                            .font(theme.font(.display, size: 31))
                            .foregroundStyle(theme.bpColor("colors.gold", Color.yellow))
                    }
                    .padding(.top, 10)
                    .task(id: didDouble) {
                        await countCoins(to: didDouble ? info.coins * 2 : info.coins,
                                         after: didDouble ? 0 : 0.26 * Double(info.stars) + 0.3)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(L("toast.coins", n: didDouble ? info.coins * 2 : info.coins)))
                }
                if info.isDaily {
                    Text(info.streak == 1 ? L("win.streak1") : L("win.streak", n: info.streak))
                        .font(theme.font(.bodyBold, size: 17))
                        .foregroundStyle(theme.color(.text))
                        .padding(.vertical, 12)
                } else {
                    roomBar.padding(.vertical, 14)
                }
                VStack(spacing: 10) {
                    Button(action: onNext) { BPButtonLabel(text: info.isDaily ? L("btn.home") : L("btn.next")) }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 66))
                    if info.coins > 0 && !didDouble {
                        Button(action: onDouble) { BPButtonLabel(text: L("win.double"), icon: "icon_video") }
                            .buttonStyle(BPButtonStyle(theme: theme, kind: .teal, height: 58))
                    }
                }
                .disabled(isBusy)
                .id(version)
                BPPanelNote(text: note)
            }
            // Behind the panel and outside its height, so the panel stays in the middle of the screen.
            // Smaller on short phones, where the panel begins close to the top edge (R01 B-024).
            .background(alignment: .top) {
                heroGhosts
                    .scaleEffect(BooPhone.isShort ? 0.6 : 1, anchor: .bottom)
                    .offset(y: BooPhone.isShort ? -130 : -104)
            }
    }

    private var movesLine: String? {
        var parts: [String] = []
        if let moves = info.moves { parts.append(L("win.moves", n: moves)) }
        if let best = info.best { parts.append(L("win.best", n: best)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var heroGhosts: some View {
        let ids = info.families
        return HStack(alignment: .top, spacing: -6) {
            ghost(ids.count > 0 ? ids[0] : "ember", height: 106).padding(.top, 26)
            ghost(ids.count > 1 ? ids[1] : "dot", height: 128)
            ghost(ids.count > 2 ? ids[2] : "merlo", height: 106).padding(.top, 26)
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }

    private func ghost(_ id: String, height: CGFloat) -> some View {
        Image("ghost_\(id)_free_happy")
            .resizable()
            .scaledToFit()
            .frame(height: height)
    }

    private var roomBar: some View {
        VStack(spacing: 8) {
            Text(info.roomLine)
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(theme.color(.text))
                .multilineTextAlignment(.center)
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(red: 0.09, green: 0.04, blue: 0.27))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.84, blue: 0.4), Color(red: 1, green: 0.6, blue: 0.12)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: max(14, bar.size.width * CGFloat(info.roomProgress)))
                }
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(red: 0.09, green: 0.04, blue: 0.27).opacity(0.5)))
    }
}

/// 90 paper pieces that shoot up and fall down once (fx.confetti in the prototype). 20 with less motion.
struct BooConfetti: View {
    @Environment(\.booIsCalm) private var isCalm
    @State private var start = Date()
    @State private var pieces: [Piece] = []
    /// onAppear comes again when a full screen ad closes. Once is enough.
    @State private var didStart = false

    private struct Piece {
        var x: Double
        var vx: Double
        var vy: Double
        var turn: Double
        var spin: Double
        var life: Double
        var size: Double
        var color: Color
        var isRound: Bool
    }

    var body: some View {
        TimelineView(.animation(paused: pieces.isEmpty)) { context in
            Canvas { canvas, size in
                let t = context.date.timeIntervalSince(start)
                for piece in pieces where t < piece.life {
                    let x = size.width * (piece.x + piece.vx * t * 0.5)
                    let y = size.height * (0.38 + piece.vy * t + 0.55 * t * t)
                    var layer = canvas
                    layer.opacity = min(1, (piece.life - t) / 0.4)
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(piece.turn + piece.spin * t))
                    let box = CGRect(x: -piece.size / 2, y: -piece.size / 3, width: piece.size, height: piece.size * 0.66)
                    let shape = piece.isRound ? Path(ellipseIn: box) : Path(roundedRect: box, cornerRadius: 2)
                    layer.fill(shape, with: .color(piece.color))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !didStart else { return }
            didStart = true
            start = Date()
            pieces = (0..<(isCalm ? 20 : 90)).map { i in
                Piece(
                    x: 0.25 + Double.random(in: 0...0.5), vx: Double.random(in: -0.75...0.75),
                    vy: -Double.random(in: 0.25...1), turn: Double.random(in: 0...6),
                    spin: Double.random(in: -6...6), life: Double.random(in: 1.8...3.2),
                    size: Double.random(in: 6...14), color: ShellArt.familyColor(i % 10), isRound: i % 4 == 0)
            }
        }
        .task {
            // Nothing to draw any more: the clock stops.
            try? await Task.sleep(nanoseconds: 3_400_000_000)
            pieces = []
        }
    }
}

// MARK: - Daily reminder (after a daily win)

struct BooReminderPanel: View {
    @Environment(\.theme) private var theme
    let isBusy: Bool
    let onYes: () -> Void
    let onNo: () -> Void

    var body: some View {
        BPPanelFrame(title: L("daily.title")) {
            ZStack {
                BPHalo(color: Color(red: 1, green: 0.63, blue: 0.27), size: 220)
                Image("ghost_pip_free_happy").resizable().scaledToFit().frame(height: 130)
            }
            .frame(height: 150)
            BPPanelText(text: BooPlayCopy.text("reminder.body", "Want a reminder when tomorrow's puzzle is ready?"))
                .padding(.vertical, 14)
            VStack(spacing: 10) {
                Button(action: onYes) { Text(BooPlayCopy.text("reminder.yes", "Yes, please")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 60))
                Button(action: onNo) { Text(BooPlayCopy.text("reminder.no", "No thanks")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: .violet, height: 54))
            }
            .disabled(isBusy)
        }
    }
}

// MARK: - 13 Fail

struct BooFailPanel: View {
    @Environment(\.theme) private var theme
    let families: [String]
    let canRevive: Bool
    let showsVideo: Bool
    let reviveCoins: Int
    let canTakeBack: Bool
    let isBusy: Bool
    let note: String?
    let onVideo: () -> Void
    let onCoins: () -> Void
    let onRetry: () -> Void
    let onTakeBack: () -> Void

    var body: some View {
        BPPanelFrame(title: L("fail.title"), onClose: canTakeBack ? onTakeBack : nil) {
            ZStack {
                BPHalo(color: Color(red: 0.47, green: 0.59, blue: 1), size: 280)
                HStack(alignment: .top, spacing: 0) {
                    worried(families.count > 0 ? families[0] : "ember", height: 100).padding(.top, 34)
                    worried(families.count > 1 ? families[1] : "rex", height: 128)
                    worried(families.count > 2 ? families[2] : "dot", height: 100).padding(.top, 34)
                }
            }
            .frame(height: 170)
            .accessibilityHidden(true)
            BPPanelText(text: canRevive ? L("fail.body") : L("fail.body2"))
                .padding(.top, 12)
                .padding(.bottom, 18)
            VStack(spacing: 10) {
                if canRevive && showsVideo {
                    Button(action: onVideo) { BPButtonLabel(text: L("fail.revive"), icon: "icon_video") }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .teal, height: 66))
                }
                if canRevive {
                    Button(action: onCoins) { BPButtonLabel(text: L("fail.coins", n: reviveCoins), icon: "icon_coin") }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 58))
                }
                Button(action: onRetry) { Text(L("fail.retry")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: canRevive ? .violet : .primary, height: canRevive ? 58 : 66))
            }
            .disabled(isBusy)
            BPPanelNote(text: note)
        }
    }

    private func worried(_ id: String, height: CGFloat) -> some View {
        Image("ghost_\(id)_free_worried")
            .resizable()
            .scaledToFit()
            .frame(height: height)
    }
}

// MARK: - 18 Endless over

struct BooEndlessOverPanel: View {
    @Environment(\.theme) private var theme
    let info: BooOverInfo
    let canContinue: Bool
    let isBusy: Bool
    let note: String?
    let onContinue: () -> Void
    let onAgain: () -> Void
    let onHome: () -> Void

    var body: some View {
        BPPanelFrame(title: info.isJammed ? L("fail.title") : L("over.title")) {
            ZStack {
                BPHalo(color: Color(red: 1, green: 0.7, blue: 0.5), size: 260)
                Image("ghost_nap_free_sleep").resizable().scaledToFit().frame(height: 150)
            }
            .frame(height: 170)
            .accessibilityHidden(true)
            BPPanelText(text: L(info.families == 1 ? "over.body1" : "over.body", n: info.families))
                .padding(.top, 8)
            HStack(spacing: 30) {
                number(title: L("over.score"), value: info.score, color: theme.bpColor("colors.gold", Color.yellow))
                number(title: info.isNewBest ? L("over.new") : L("over.best"), value: info.best, color: theme.color(.text))
            }
            .padding(.vertical, 14)
            VStack(spacing: 10) {
                if canContinue {
                    Button(action: onContinue) { BPButtonLabel(text: L("over.revive"), icon: "icon_video") }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .teal, height: 66))
                }
                Button(action: onAgain) { Text(L("over.again")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: canContinue ? 58 : 66))
                Button(action: onHome) { Text(L("btn.home")) }
                    .buttonStyle(BPButtonStyle(theme: theme, kind: .violet, height: 58))
            }
            .disabled(isBusy)
            BPPanelNote(text: note)
        }
    }

    private func number(title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(theme.font(.bodyBold, size: 18))
                .foregroundStyle(theme.color(.text))
            Text(verbatim: "\(value)")
                .font(theme.font(.display, size: 36))
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 09 New twist

/// "Something new": a small still picture of the twist, its name and one sentence. Shown once per twist.
struct BooTwistPanel: View {
    @Environment(\.theme) private var theme
    let twist: String
    let onDone: () -> Void

    var body: some View {
        BPPanelFrame(title: L("new.title")) {
            ZStack {
                BPHalo(color: Color(red: 1, green: 0.75, blue: 0.4), size: 280)
                BooTwistDemoView(twist: twist)
                    .frame(width: 190, height: 214)
            }
            .frame(height: 206)
            .accessibilityHidden(true)
            Text(L("new.\(twist).t"))
                .font(theme.font(.display, size: 25))
                .foregroundStyle(theme.color(.text))
                .padding(.top, 8)
            BPPanelText(text: L("new.\(twist).b"))
                .padding(.top, 4)
                .padding(.bottom, 20)
            Button(action: onDone) { Text(L("btn.gotit")).padding(.horizontal, 20) }
                .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 62))
                .frame(maxWidth: 190)
        }
    }
}

// MARK: - 14 Need more?

/// Shown by BooShell as a sheet for `.needMore(what)`: what = "hints" | "jars" | "undo" | "coins" (singular works too).
/// Offers one for a rewarded video, three for coins, or the shop.
struct BooNeedMorePanel: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @Environment(\.theme) private var theme

    let what: String
    @State private var isBusy = false
    @State private var note: String?

    init(what: String) {
        self.what = what
    }

    private enum Kind {
        case hint, jar, undo, coins
    }

    private var kind: Kind {
        let key = what.lowercased()
        if key.hasPrefix("hint") { return .hint }
        if key.hasPrefix("jar") || key.hasPrefix("extra") { return .jar }
        if key.hasPrefix("undo") { return .undo }
        return .coins
    }

    private var picture: String {
        switch kind {
        case .hint: return "icon_bulb"
        case .jar: return "icon_jar_plus"
        case .undo: return "icon_undo"
        case .coins: return "icon_coins2"
        }
    }

    private var bodyText: String {
        switch kind {
        case .hint: return L("refill.hint")
        case .jar: return L("refill.jar")
        case .undo: return L("refill.undo")
        case .coins: return L("toast.nocoins")
        }
    }

    private var placement: RewardedPlacement {
        switch kind {
        case .hint: return .hint
        case .jar: return .booster
        case .undo: return .undo
        case .coins: return .freeCoins
        }
    }

    private var showsVideo: Bool {
        guard services.config.values.ads.rewardedEnabled else { return false }
        if kind == .coins {
            return services.economy.freeCoinsLeft(perDay: BooRules.freeCoinsPerDay) > 0
        }
        return true
    }

    private var videoTitle: String {
        switch kind {
        case .undo: return L("refill.video3")
        case .coins: return L("toast.coins", n: BooRules.freeCoins)
        case .hint, .jar: return L("refill.video")
        }
    }

    /// Price of three, or nil when there is no coin offer.
    private var packPrice: Int? {
        switch kind {
        case .hint: return services.economy.hintPackPrice
        case .jar: return services.economy.jarPackPrice
        case .undo, .coins: return nil
        }
    }

    var body: some View {
        // BooShell draws the scrim behind sheets.
        VStack {
            BPPanelFrame(title: L("refill.title"), onClose: { close() }) {
                ZStack {
                    BPHalo(color: Color(red: 1, green: 0.85, blue: 0.45), size: 240)
                    Image(picture).resizable().scaledToFit().frame(height: 130)
                }
                .frame(height: 150)
                .accessibilityHidden(true)
                BPPanelText(text: bodyText)
                    .padding(.top, 8)
                    .padding(.bottom, 18)
                VStack(spacing: 10) {
                    if showsVideo {
                        Button {
                            Task { await watch() }
                        } label: {
                            BPButtonLabel(text: videoTitle, icon: "icon_video")
                        }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .teal, height: 66))
                    }
                    if let price = packPrice {
                        Button {
                            buyThree(price: price)
                        } label: {
                            BPButtonLabel(text: L("refill.coins", n: price), icon: "icon_coin")
                        }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: .primary, height: 60))
                    }
                    if kind == .coins || note != nil {
                        Button {
                            openShop()
                        } label: {
                            BPButtonLabel(text: L("shop.title"), icon: "icon_bag")
                        }
                        .buttonStyle(BPButtonStyle(theme: theme, kind: kind == .coins ? .primary : .violet, height: 58))
                    }
                }
                .disabled(isBusy)
                BPPanelNote(text: note)
            }
        }
        .environment(\.theme, services.theme)
        .onAppear {
            if showsVideo {
                services.analytics.log(.rewardedOffered(placement: placement.rawValue))
            }
        }
    }

    private func watch() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(placement) {
        case .earned:
            switch kind {
            case .hint:
                services.economy.addBooster(Economy.hintKey, count: 1)
            case .jar:
                services.economy.addBooster(BooRules.jarBooster, count: 1)
            case .undo:
                NotificationCenter.default.post(name: .booGrantUndos, object: nil, userInfo: ["count": 3])
            case .coins:
                let paid = services.economy.claimFreeCoins(BooRules.freeCoins, perDay: BooRules.freeCoinsPerDay)
                if paid == 0 { note = L("home.done") }
            }
            services.audio.play(.coin)
            // close() would refuse here: isBusy is still true until the defer runs.
            nav.dismissSheet()
        case .closedEarly:
            note = BooPlayCopy.closedEarly
        case .notAvailable:
            note = BooPlayCopy.noVideo
        }
    }

    private func buyThree(price: Int) {
        guard !isBusy else { return }
        services.audio.play(.button)
        let bought = kind == .hint ? services.economy.buyHintPack() : services.economy.buyJarPack()
        guard bought else {
            note = L("toast.nocoins")
            return
        }
        services.audio.play(.coin)
        // Stays busy while the panel goes away: a second fast tap must not pay again (R01-09).
        isBusy = true
        nav.dismissSheet()
    }

    private func openShop() {
        services.audio.play(.button)
        nav.go(.shop)
    }

    private func close() {
        guard !isBusy else { return }
        nav.dismissSheet()
    }
}
