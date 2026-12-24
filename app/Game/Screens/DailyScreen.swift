import SwiftUI

/// 15 Daily Haunt intro: week row of stars, night streak, tonight's reward, play (or "Solved. Come back tomorrow.").
@MainActor
struct BooDailyScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooDailyContent(save: services.save, nav: nav, services: services, today: services.today)
    }
}

@MainActor
private struct BooDailyContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    /// Changes at midnight: then tonight's puzzle can be played (R01 B-028).
    let today: String
    @Environment(\.theme) private var theme

    var body: some View {
        let state = BooMetaState.read(services)
        ZStack {
            BooMetaBackground(image: "bg_porch", shade: 0.35)
            VStack(spacing: 0) {
                BooMetaTopBar(
                    title: L("daily.title"),
                    icon: .back,
                    coins: state.coins,
                    onIcon: { nav.back() },
                    onCoins: { nav.go(.shop) }
                )
                Spacer(minLength: 8)
                hero(done: state.dailyDone)
                Spacer(minLength: 8)
                infoCard(state: state)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                if state.dailyDone {
                    BooMetaButton(title: L("btn.home"), kind: .violet, height: 70, fontSize: 26) {
                        nav.go(.home)
                    }
                    .padding(.horizontal, 20)
                } else {
                    BooMetaButton(title: L("daily.play"), kind: .primary, height: 74, fontSize: 28) {
                        services.audio.play(.button)
                        nav.go(.play(BooPlayRequest(mode: .daily, level: BooMeta.dailyDayNumber())))
                    }
                    .padding(.horizontal, 20)
                }
                Spacer(minLength: 20)
            }
        }
    }

    private func hero(done: Bool) -> some View {
        ZStack {
            BooMetaHalo(color: Color(booMetaHex: 0xFFA046, alpha: 0.6), size: 340)
            Image(done ? "ghost_pip_free_sleep" : "ghost_pip_free_happy")
                .resizable()
                .scaledToFit()
                .frame(width: 170, height: 190)
            Image("icon_calendar")
                .resizable()
                .scaledToFit()
                .frame(width: 92, height: 92)
                .offset(x: -128, y: 36)
            Image("icon_moon")
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 84)
                .offset(x: 120, y: -62)
        }
        .frame(height: 220)
        .accessibilityHidden(true)
    }

    private func infoCard(state: BooMetaState) -> some View {
        BooMetaCard {
            VStack(spacing: 16) {
                Text(state.dailyDone ? L("daily.done") : L("daily.body"))
                    .font(theme.font(.body, size: 18))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                weekRow(state: state)
                HStack {
                    Text("\(L("daily.streak")): \(state.streak)")
                        .font(theme.font(.bodyBold, size: 18))
                        .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    Spacer()
                    HStack(spacing: 4) {
                        Text("\(L("daily.reward")):")
                            .font(theme.font(.bodyBold, size: 18))
                            .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                        Image("icon_coin")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                        Text("\(state.dailyReward)")
                            .font(theme.font(.bodyBold, size: 18))
                            .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    }
                }
                .padding(.horizontal, 4)
            }
            .padding(18)
        }
    }

    /// Seven nights ending tonight, as in main.js: a star for every night of the streak, tonight lit once solved.
    private func weekRow(state: BooMetaState) -> some View {
        let names = L("daily.days").components(separatedBy: ",")
        let weekday = DayClock.calendar.component(.weekday, from: DayClock.now) - 1 // 0 = Sunday
        let nightsBefore = state.streak - (state.dailyDone ? 1 : 0)
        return HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let day = (weekday + 1 + i) % 7
                let back = 6 - i
                let lit = back > 0 ? back <= nightsBefore : state.dailyDone
                VStack(spacing: 6) {
                    Text(names.count == 7 ? names[day] : "")
                        .font(theme.font(.bodyBold, size: 14))
                        .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(lit ? "icon_star" : "icon_star0")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 26, height: 26)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(booMetaHex: 0x180944, alpha: 0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color(booMetaHex: 0xFFC83A), lineWidth: back == 0 ? 3 : 0)
                )
            }
        }
        // The line below says the same in words: "Night streak: 5".
        .accessibilityHidden(true)
    }
}
