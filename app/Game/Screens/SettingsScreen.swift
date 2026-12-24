import StoreKit
import SwiftUI

/// Screen 25, Settings. Sound, music, vibration; shape helper and less motion; daily reminder; language, how to play,
/// restore purchases, manage the pass, ad privacy choices (only when Google says they are required), help, terms,
/// privacy policy, version.
struct BooSettingsScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooSettingsBody(
            nav: nav,
            services: services,
            save: services.save,
            store: services.store,
            consent: services.consent
        )
    }
}

private struct BooSettingsBody: View {
    let nav: BooNav
    let services: GameServices
    @ObservedObject var save: SaveStore
    @ObservedObject var store: Store
    @ObservedObject var consent: ConsentManager

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @StateObject private var toast = MoneyToastModel()
    @State private var showsSubscriptions = false

    var body: some View {
        ZStack(alignment: .bottom) {
            MoneyBackground(image: "bg_attic", shade: 0.6)
            VStack(spacing: 0) {
                MoneyTopBar(
                    title: L("settings.title"),
                    leading: MoneyIconButton(systemName: "chevron.left", label: L("btn.back")) {
                        tap()
                        nav.back()
                    },
                    economy: services.economy,
                    onPlus: {
                        tap()
                        nav.go(.shop)
                    }
                )
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        MoneyCard(padding: 0) {
                            VStack(spacing: 0) {
                                switchRow(L("pause.sound"), sub: nil, isOn: setting(\.soundOn))
                                MoneyDivider()
                                switchRow(L("pause.music"), sub: nil, isOn: setting(\.musicOn))
                                MoneyDivider()
                                switchRow(L("pause.haptics"), sub: nil, isOn: setting(\.hapticsOn))
                            }
                        }
                        MoneyCard(padding: 0) {
                            VStack(spacing: 0) {
                                switchRow(L("settings.helper"), sub: L("settings.helper.sub"), isOn: progressSwitch(\.showsShapeHelper))
                                MoneyDivider()
                                switchRow(L("settings.motion"), sub: L("settings.motion.sub"), isOn: progressSwitch(\.lessMotion))
                                MoneyDivider()
                                switchRow(LMoney("settings.reminder", or: "home.daily"), sub: nil, isOn: reminderSwitch)
                            }
                        }
                        MoneyCard(padding: 0) {
                            VStack(spacing: 0) {
                                linkRow(L("settings.lang"), value: L("settings.english"), action: nil)
                                MoneyDivider()
                                linkRow(L("pause.rules"), value: nil) {
                                    nav.show(.howToPlay)
                                }
                                MoneyDivider()
                                linkRow(L("shop.restore"), value: nil) {
                                    Task { await restore() }
                                }
                                if store.isPass {
                                    MoneyDivider()
                                    linkRow(LMoney("settings.manage", or: "shop.pass"), value: L("pass.owned")) {
                                        showsSubscriptions = true
                                    }
                                }
                                if consent.needsPrivacyRow {
                                    MoneyDivider()
                                    linkRow(L("settings.privacy"), value: nil) {
                                        Task { await consent.showPrivacyOptions() }
                                    }
                                }
                                if let mail = supportURL {
                                    MoneyDivider()
                                    linkRow(L("settings.support"), value: nil) { openURL(mail) }
                                }
                                if let url = services.appConfig.termsURL {
                                    MoneyDivider()
                                    linkRow(L("pass.terms"), value: nil) { openURL(url) }
                                }
                                if let url = services.appConfig.privacyURL {
                                    MoneyDivider()
                                    linkRow(L("pass.privacy"), value: nil) { openURL(url) }
                                }
                            }
                        }
                        Text(L("settings.version", ["v": appVersion]))
                            .font(theme.font(.bodyBold, size: 15))
                            .foregroundStyle(theme.color(.textSoft))
                            .padding(.top, 4)
                        Color.clear.frame(height: 30)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)
                }
            }
            if let text = toast.text {
                MoneyToast(text: text).padding(.bottom, 40)
            }
        }
        .manageSubscriptionsSheet(isPresented: $showsSubscriptions)
    }

    // MARK: Rows

    private func switchRow(_ title: String, sub: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(.bodyBold, size: 20))
                    .foregroundStyle(theme.color(.text))
                if let sub = sub, !sub.isEmpty {
                    Text(sub)
                        .font(theme.font(.body, size: 15))
                        .foregroundStyle(theme.color(.textSoft))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(MoneyToggleStyle(theme: theme))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
    }

    private func linkRow(_ title: String, value: String?, action: (() -> Void)?) -> some View {
        Button {
            guard let action = action else { return }
            tap()
            action()
        } label: {
            HStack {
                Text(title)
                    .font(theme.font(.bodyBold, size: 20))
                    .foregroundStyle(theme.color(.text))
                Spacer(minLength: 8)
                if let value = value {
                    Text(value)
                        .font(theme.font(.bodyBold, size: 17))
                        .foregroundStyle(theme.color(.textSoft))
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(theme.color(.textSoft))
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not `.disabled`: that made "Language" look switched off (R01 B-074).
        .allowsHitTesting(action != nil)
        .accessibilityRemoveTraits(action == nil ? .isButton : [])
    }

    // MARK: Bindings

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in
                services.haptics.tap()
                save.update { $0.settings[keyPath: path] = isOn }
                services.analytics.log(.custom(name: "setting", params: ["value": isOn ? "on" : "off"]))
            }
        )
    }

    private func progressSwitch(_ path: WritableKeyPath<BooProgress, Bool>) -> Binding<Bool> {
        return Binding(
            get: { BooPerks.progress(save)[keyPath: path] },
            set: { isOn in
                services.haptics.tap()
                var progress = BooPerks.progress(save)
                progress[keyPath: path] = isOn
                save.setValue(progress, key: BooProgress.key)
            }
        )
    }

    private var reminderSwitch: Binding<Bool> {
        return Binding(
            get: { save.data.settings.reminderOn },
            set: { isOn in
                services.haptics.tap()
                if isOn {
                    Task {
                        let granted = await services.notifications.turnOn()
                        if !granted { toast.show(LMoney("settings.reminder.denied")) }
                    }
                } else {
                    services.notifications.turnOff()
                }
            }
        )
    }

    // MARK: Helpers

    private var supportURL: URL? {
        let email = services.appConfig.supportEmail
        guard !email.isEmpty else { return nil }
        return URL(string: "mailto:\(email)")
    }

    private var appVersion: String {
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private func restore() async {
        let found = await store.restore()
        if !found, store.wasRestoreCancelled { return }
        toast.show(found ? L("toast.restored") : LMoney(store.wasRestoreOffline ? "shop.offline" : "shop.restore.none"))
    }

    private func tap() {
        services.audio.play(.button)
        services.haptics.tap()
    }
}
