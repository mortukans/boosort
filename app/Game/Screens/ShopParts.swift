import SwiftUI

// Small views shared by the Shop, Pass and Settings screens (agent F). Named "Money..." so they never clash with
// the shared components of Game/UI. Colors come from tokens.json through the theme.

/// Text for a key that may not be in strings.en.json yet: the key's own text if it exists, otherwise the text of
/// `fallback` (an existing key), otherwise nothing. Keeps missing keys out of the screen.
func LMoney(_ key: String, or fallback: String? = nil, _ args: [String: String] = [:]) -> String {
    if BooStrings.table[key] != nil {
        return L(key, args)
    }
    if let other = fallback, BooStrings.table[other] != nil {
        return L(other, args)
    }
    return ""
}

extension Theme {
    /// A token color with a fallback, e.g. moneyColor("colors.panelTop", .purple).
    func moneyColor(_ path: String, _ fallback: Color) -> Color {
        return color(path: path) ?? fallback
    }
}

// MARK: Background

struct MoneyBackground: View {
    @Environment(\.theme) private var theme
    let image: String
    var shade: Double = 0.6

    var body: some View {
        ZStack {
            theme.moneyColor("colors.night", Color(red: 0.08, green: 0.04, blue: 0.21))
            // overlay + clipped: a scaledToFill picture must not grow the layout past the screen
            // (it pushed the Shop top bar under the Dynamic Island).
            Color.clear
                .overlay(Image(image).resizable().scaledToFill())
                .clipped()
            theme.moneyColor("colors.nightDeep", Color.black).opacity(shade)
            BooRoomShade()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: Buttons

enum MoneyButtonKind {
    case primary, violet, teal

    var tokenName: String {
        switch self {
        case .primary: return "primary"
        case .violet: return "violet"
        case .teal: return "teal"
        }
    }
}

/// The game's glossy button with a lip, in the three token colors. Teal is only for rewarded videos.
struct MoneyButtonStyle: ButtonStyle {
    let theme: Theme
    var kind: MoneyButtonKind = .primary
    var height: CGFloat = 52
    var fontSize: CGFloat = 19
    var side: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let base = "colors.button.\(kind.tokenName)"
        let top = theme.moneyColor("\(base).top", Color.yellow)
        let bottom = theme.moneyColor("\(base).bottom", Color.orange)
        let lip = theme.moneyColor("\(base).lip", Color.brown)
        let text = theme.moneyColor("\(base).text", Color.black)
        let shape = RoundedRectangle(cornerRadius: min(24, height * 0.42), style: .continuous)
        return configuration.label
            .font(theme.font(.display, size: fontSize))
            .foregroundStyle(text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, side)
            .frame(minHeight: height)
            .background(
                shape
                    .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(Color.white.opacity(0.35))
                            .frame(height: height * 0.16)
                            .padding(.horizontal, height * 0.3)
                            .padding(.top, height * 0.08)
                    }
            )
            .offset(y: isDown ? 4 : 0)
            .background(shape.fill(lip).offset(y: 6))
            .padding(.bottom, 6)
            .scaleEffect(isDown ? 0.97 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: isDown)
            .contentShape(Rectangle())
    }
}

/// The square violet button at the top left (settings, back, close).
struct MoneyIconButton: View {
    @Environment(\.theme) private var theme
    let systemName: String?
    let image: String?
    let label: String
    let action: () -> Void

    init(systemName: String, label: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.image = nil
        self.label = label
        self.action = action
    }

    init(image: String, label: String, action: @escaping () -> Void) {
        self.systemName = nil
        self.image = image
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let name = image {
                    Image(name).resizable().scaledToFit().frame(width: 30, height: 30)
                } else {
                    Image(systemName: systemName ?? "xmark")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: 48, height: 48)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            theme.moneyColor("colors.button.violet.top", Color.purple),
                            theme.moneyColor("colors.button.violet.bottom", Color.purple)
                        ],
                        startPoint: .top, endPoint: .bottom))
            )
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(theme.moneyColor("colors.button.violet.lip", Color.black))
                    .offset(y: 4)
            )
        }
        .buttonStyle(.plain)
        .frame(minWidth: 48, minHeight: 52)
        .accessibilityLabel(label)
    }
}

/// Coins with a "+" that leads to the coin packs.
struct MoneyCoinPill: View {
    @Environment(\.theme) private var theme
    @ObservedObject var economy: Economy
    let onPlus: () -> Void

    var body: some View {
        Button(action: onPlus) {
            HStack(spacing: 6) {
                Image("icon_coin").resizable().scaledToFit().frame(width: 34, height: 34)
                Text(verbatim: String(economy.coins))
                    .contentTransition(.numericText(value: Double(economy.coins)))
                    .animation(.easeOut(duration: 0.7), value: economy.coins)
                    .font(theme.font(.display, size: 19))
                    .foregroundStyle(theme.color(.text))
                    .monospacedDigit()
                    .lineLimit(1)
                    // Never "12...": with larger text the title gets smaller, not the number.
                    .frame(minWidth: 44)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(theme.moneyColor("colors.button.teal.text", Color.black))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.moneyColor("colors.button.teal.mid", Color.green))
                    )
            }
            .padding(.leading, 4)
            .padding(.trailing, 5)
            .frame(height: 44)
            .background(Capsule().fill(theme.moneyColor("colors.nightDeep", Color.black).opacity(0.85)))
            .overlay(Capsule().stroke(theme.moneyColor("colors.line", Color.purple), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(L("a11y.coins", n: economy.coins)))
    }
}

/// The top row: icon button, title, coin pill.
struct MoneyTopBar: View {
    @Environment(\.theme) private var theme
    let title: String
    let leading: MoneyIconButton
    let economy: Economy
    let onPlus: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            leading
            Spacer(minLength: 4)
            Text(title)
                .font(theme.font(.display, size: 24))
                .foregroundStyle(theme.color(.text))
                .shadow(color: Color.black.opacity(0.45), radius: 0, x: 0, y: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            MoneyCoinPill(economy: economy, onPlus: onPlus)
        }
        .frame(height: 52)
        .padding(.horizontal, 14)
    }
}

// MARK: Cards

/// The violet panel card of the design.
struct MoneyCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 14
    let content: Content

    init(padding: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            theme.moneyColor("colors.panelMid", Color.purple),
                            theme.moneyColor("colors.panelBottom", Color.purple)
                        ],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(theme.moneyColor("colors.line", Color.purple), lineWidth: 2)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 6)
    }
}

/// A section heading such as "Coins".
struct MoneyHeading: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.font(.display, size: 21))
            .foregroundStyle(theme.color(.text))
            .shadow(color: Color.black.opacity(0.45), radius: 0, x: 0, y: 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .padding(.leading, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A thin line between rows of one card.
struct MoneyDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.moneyColor("colors.line", Color.purple).opacity(0.6))
            .frame(height: 2)
    }
}

// MARK: Switch

/// The round switch of the design: teal when on, dark when off.
struct MoneyToggleStyle: ToggleStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        return Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn
                            ? theme.moneyColor("colors.button.teal.mid", Color.green)
                            : theme.moneyColor("colors.nightDeep", Color.black))
                        .overlay(Capsule().stroke(theme.moneyColor("colors.line", Color.purple), lineWidth: 2))
                        .frame(width: 64, height: 38)
                    Circle()
                        .fill(Color(red: 0.92, green: 0.89, blue: 1.0))
                        .frame(width: 30, height: 30)
                        .padding(4)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

// MARK: Toast

/// A short message at the bottom that goes away by itself.
struct MoneyToast: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.font(.bodyBold, size: 16))
            .foregroundStyle(theme.moneyColor("colors.coach.text", Color.black))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Capsule().fill(theme.moneyColor("colors.coach.fill", Color.white)))
            .shadow(color: Color.black.opacity(0.4), radius: 8, x: 0, y: 4)
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Holds one toast at a time and hides it after two seconds.
@MainActor
final class MoneyToastModel: ObservableObject {
    @Published private(set) var text: String?
    private var hideTask: Task<Void, Never>?

    func show(_ message: String) {
        guard !message.isEmpty else { return }
        text = message
        UIAccessibility.post(notification: .announcement, argument: message)
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            self?.text = nil
        }
    }
}
