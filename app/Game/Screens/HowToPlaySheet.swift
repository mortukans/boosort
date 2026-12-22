import SwiftUI

/// 11 How to play. Three sentences, two jars. Shown as `nav.show(.howToPlay)`; BooShell draws the dark scrim.
struct BooHowToPlaySheet: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    @Environment(\.theme) var theme

    init() {}

    var body: some View {
        ShellPanel(title: L("pause.rules"), onClose: close) {
            hero
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 12) {
                rule(1)
                rule(2)
                rule(3)
            }
            .padding(.top, 16)
            .padding(.bottom, 22)
            Button(L("btn.gotit"), action: close)
                .buttonStyle(ShellButtonStyle(theme: theme, kind: .primary, height: 60, fontSize: 24))
        }
    }

    /// Merlo, Dot, Ember (bottom to top: Ember, Dot, Merlo) next to three Merlos.
    private var hero: some View {
        ZStack {
            ShellHalo(color: Color(shellHex: 0xFFC85A, opacity: 0.55), size: 300)
            HStack(spacing: 0) {
                Spacer()
                ShellJarPicture(ghosts: [0, 5, 2], innerWidth: 48)
                Spacer()
                Spacer()
                ShellJarPicture(ghosts: [2, 2, 2], innerWidth: 48)
                Spacer()
            }
        }
        .frame(height: 176)
    }

    private func rule(_ i: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(String(i))
                .font(theme.font(.display, size: 19))
                .foregroundStyle(Color(shellHex: 0x3D1A00))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(shellHex: 0xFFB52E)))
            Text(L("rules.\(i)"))
                .font(theme.font(.body, size: 17))
                .foregroundStyle(ShellArt.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func close() {
        shellTap(services)
        nav.dismissSheet()
    }
}

/// A board jar picture (jar_<style>_4_back / _front) with stack ghosts in it, bottom to top.
/// `innerWidth` is W, the inner glass width; the picture is 1.5 W wide (pictures were made with W = 300 px of 450).
struct ShellJarPicture: View {
    let ghosts: [Int]
    var innerWidth: CGFloat = 48
    var style: String = "classic"

    init(ghosts: [Int], innerWidth: CGFloat = 48, style: String = "classic") {
        self.ghosts = ghosts
        self.innerWidth = innerWidth
        self.style = style
    }

    private var pictureWidth: CGFloat { return innerWidth * 450 / 300 }
    private var pictureHeight: CGFloat { return pictureWidth * 1071 / 450 }
    /// Bottom of the glass, measured from the bottom of the picture (anchor y 0.042).
    private var foot: CGFloat { return pictureHeight * 0.042 }

    var body: some View {
        ZStack(alignment: .bottom) {
            Image("jar_\(style)_4_back")
                .resizable()
                .frame(width: pictureWidth, height: pictureHeight)
            ForEach(0..<ghosts.count, id: \.self) { i in
                ghost(at: i)
            }
            Image("jar_\(style)_4_front")
                .resizable()
                .frame(width: pictureWidth, height: pictureHeight)
        }
        .frame(width: pictureWidth, height: pictureHeight)
    }

    private func ghost(at index: Int) -> some View {
        let w = innerWidth
        // Ghost sprite 292 x 327 px with a 230 px body; body center at 45.5 % from the sprite's bottom.
        let spriteWidth = w * 0.95 * 292 / 230
        let spriteHeight = spriteWidth * 327 / 292
        let up = (0.075 + 0.085 + (CGFloat(index) + 0.5) * 0.665 - 0.02) * w
        let bottom = foot + up - spriteHeight * 0.455
        return Image(ShellArt.ghost(ghosts[index], pose: "stack", face: "idle"))
            .resizable()
            .frame(width: spriteWidth, height: spriteHeight)
            .offset(y: -bottom)
    }
}
