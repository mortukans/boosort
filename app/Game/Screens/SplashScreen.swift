import SwiftUI

/// 01 Splash. Logo, Wisp, four ghosts. The first tap also starts the sound.
/// First launch goes straight into level 1 (the tutorial), later launches go Home.
struct BooSplashScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @EnvironmentObject var save: SaveStore
    @Environment(\.theme) var theme

    @State var isLeaving = false
    @State var showsText = false

    init() {}

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ShellBackground(image: "bg_sky")
                VStack(spacing: 0) {
                    Spacer().frame(height: geometry.size.height * 0.05)
                    logo(width: min(geometry.size.width * 0.78, 340, geometry.size.height * 0.42))
                    // The ghosts take what is left, so the text below them is always on the screen (R01 B-027).
                    GeometryReader { area in
                        ghosts(size: area.size)
                    }
                    Text(L("splash.tap"))
                        .font(theme.font(.display, size: 21))
                        .foregroundStyle(ShellArt.text)
                        .shadow(color: ShellArt.titleShadow, radius: 0, x: 0, y: 2)
                        .opacity(showsText ? 1 : 0.55)
                        .padding(.bottom, 40)
                }
                .frame(width: geometry.size.width)
            }
            .contentShape(Rectangle())
            .onTapGesture { start() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(L("splash.tap")))
        .onAppear {
            guard !ShellArt.isStill else {
                showsText = true
                return
            }
            withAnimation(Animation.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                showsText = true
            }
        }
    }

    private func logo(width: CGFloat) -> some View {
        ZStack {
            ShellHalo(color: Color(shellHex: 0xA06EFF, opacity: 0.55), size: width * 1.4)
            Image("logo")
                .resizable()
                .scaledToFit()
                .frame(width: width)
                .shadow(color: Color(shellHex: 0xB478FF, opacity: 0.6), radius: 20, x: 0, y: 0)
        }
        .frame(height: width * 0.98)
    }

    /// Wisp in the middle, Ember, Dot, Merlo and Rosie around it.
    private func ghosts(size: CGSize) -> some View {
        let w = size.width
        let h = size.height
        let wispHeight = min(300, h * 0.82)
        return ZStack {
            ShellHalo(color: Color(shellHex: 0xBE8CFF, opacity: 0.7), size: 380)
                .position(x: w / 2, y: h * 0.48)
            Image("wisp_happy")
                .resizable()
                .scaledToFit()
                .frame(height: wispHeight)
                .modifier(ShellFloat(amount: 10, duration: 2.0))
                .position(x: w / 2, y: h * 0.50)
            smallGhost(0, face: "happy", x: w * 0.08 + 40, y: h * 0.06 + 46, height: 92, delay: 0)
            smallGhost(5, face: "idle", x: w * 0.74 + 38, y: h * 0.03 + 42, height: 84, delay: 0.8)
            smallGhost(2, face: "happy", x: w * 0.03 + 40, y: h * 0.54 + 44, height: 88, delay: 1.6)
            smallGhost(8, face: "idle", x: w * 0.77 + 40, y: h * 0.50 + 46, height: 92, delay: 2.4)
        }
        .frame(width: w, height: h)
    }

    private func smallGhost(_ family: Int, face: String, x: CGFloat, y: CGFloat, height: CGFloat, delay: Double) -> some View {
        Image(ShellArt.ghost(family, pose: "free", face: face))
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .modifier(ShellFloat(amount: 9, duration: 1.8, delay: delay))
            .position(x: x, y: y)
    }

    private func start() {
        guard !isLeaving else { return }
        isLeaving = true
        services.audio.play(SoundName("boo_soft"))
        services.haptics.tap()
        let isFirstLaunch = save.data.highestLevelFinished == 0
        nav.go(.home)
        if isFirstLaunch {
            nav.play(level: 1)
        }
    }
}
