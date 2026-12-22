import SwiftUI

/// The studio button: rounded, darker lower lip, light on top, sinks when pressed.
struct GlossyButtonStyle: ButtonStyle {
    let theme: Theme
    var height: CGFloat = 60

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: height * 0.36, style: .continuous)
        return configuration.label
            .font(theme.font(.display, size: height * 0.36))
            .foregroundStyle(theme.color(.onAccent))
            .padding(.horizontal, 22)
            .frame(minHeight: height)
            .background(
                shape
                    .fill(theme.color(.accent))
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(Color.white.opacity(0.35))
                            .frame(height: height * 0.16)
                            .padding(.horizontal, height * 0.3)
                            .padding(.top, height * 0.08)
                    }
            )
            .offset(y: isDown ? 4 : 0)
            .background(shape.fill(theme.color(.accentDark)).offset(y: 6))
            .padding(.bottom, 6)
            .scaleEffect(isDown ? 0.97 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: isDown)
            .contentShape(Rectangle())
    }
}
