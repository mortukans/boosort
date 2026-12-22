import SwiftUI

/// The studio button: rounded, darker lower lip, light on top, sinks when pressed.
/// Boo Sort look (prototype .btn): three-stop gradient, 6 pt lip, white gloss on the upper third,
/// pressed = 4 pt down and 98.5% in 80 ms. `kind` picks gold (default), violet or teal.
struct GlossyButtonStyle: ButtonStyle {
    let theme: Theme
    var height: CGFloat = 60
    var kind: BooButtonKind = .primary

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.palette.button(kind)
        let radius = min(height * 0.43, 28)
        return configuration.label
            .font(theme.font(.display, size: height * 0.36))
            .foregroundStyle(colors.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 22)
            .frame(minHeight: height)
            .background(BooPillBackground(colors: colors, cornerRadius: radius, isPressed: configuration.isPressed))
            .offset(y: configuration.isPressed ? 4 : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .padding(.bottom, 6)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// The body of every Boo Sort button: lip below, gradient face, gloss stripe on top, soft drop shadow.
/// The lip stays where it is when pressed (the face moves 4 pt down onto it), so put the press offset on the
/// whole label and this view together, as GlossyButtonStyle and BooButtonStyle do; `isPressed` only shortens the lip.
struct BooPillBackground: View {
    let colors: BooButtonColors
    var cornerRadius: CGFloat = 24
    var isPressed: Bool = false
    var lip: CGFloat = 6

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let lipHeight: CGFloat = isPressed ? max(0, lip - 4) : lip
        return ZStack {
            shape
                .fill(colors.lip)
                .offset(y: lipHeight)
                .shadow(color: Color(red: 8 / 255, green: 2 / 255, blue: 28 / 255).opacity(isPressed ? 0.3 : 0.5),
                        radius: isPressed ? 5 : 10, x: 0, y: isPressed ? 3 : 7)
            shape.fill(colors.gradient)
            // Inner light on the top edge and darker bottom edge (inset shadows in the prototype).
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.7), Color.white.opacity(0), Color.black.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 2
                )
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: max(4, cornerRadius - 6), style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.62), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: max(0, proxy.size.width - 28), height: proxy.size.height * 0.34)
                    .offset(x: 14, y: 5)
            }
            .allowsHitTesting(false)
        }
    }
}
