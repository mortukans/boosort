import SwiftUI

/// The tutorial of levels 1 to 3 (screens 02, 03, 04), as data plus two small views the play screen places.
///
/// Level 1: six guided taps. Step `s` (0...5) wants a tap on jar `level1[s].jar`; only that jar answers.
///          Show the bubble `text(level: 1, step: s, moves: _)` and the hand over that jar. After the right tap, step += 1.
///          When step reaches `level1.count` the tutorial is over (no bubble, no hand).
/// Level 2: one bubble ("own color or an empty jar") until more than 2 moves are made.
/// Level 3: one bubble ("undo is free three times") until the first move.
/// The prototype source is COACH and coach() in main.js.
enum BooCoach {
    struct Step: Equatable {
        /// Index of the jar to tap, in the order of the level's jars.
        let jar: Int
        /// Key in strings.en.json.
        let key: String
    }

    static let level1: [Step] = [
        Step(jar: 0, key: "coach.1"),
        Step(jar: 2, key: "coach.2"),
        Step(jar: 1, key: "coach.3"),
        Step(jar: 0, key: "coach.4"),
        Step(jar: 2, key: "coach.5"),
        Step(jar: 1, key: "coach.4")
    ]

    /// True for the level with guided taps (only the right jar answers).
    static func isGuided(level: Int, mode: GameMode = .journey) -> Bool {
        return mode == .journey && level == 1
    }

    /// The jar the guided step wants, or nil (no hand, every jar answers).
    static func guidedJar(level: Int, step: Int, mode: GameMode = .journey) -> Int? {
        guard isGuided(level: level, mode: mode), step >= 0, step < level1.count else { return nil }
        return level1[step].jar
    }

    /// The bubble text for now, or nil for no bubble.
    /// - Parameters:
    ///   - step: level 1 only, the guided step 0...5 (6 or more = done).
    ///   - moves: moves made so far on this board.
    static func text(level: Int, step: Int, moves: Int, mode: GameMode = .journey) -> String? {
        guard mode == .journey else { return nil }
        switch level {
        case 1:
            guard step >= 0, step < level1.count else { return nil }
            return L(level1[step].key)
        case 2:
            return moves > 2 ? nil : L("coach.l2")
        case 3:
            return moves > 0 ? nil : L("coach.l3")
        default:
            return nil
        }
    }

    /// The hand picture's finger tip is at this unit point of the picture (sprites.json anchor 0.3, 0.94 from the bottom).
    static let handTip = UnitPoint(x: 0.3, y: 0.06)
}

/// The cream bubble of the prototype (.coach). Place it over the board, between the lowest shelf and the
/// boosters, never over a booster or a jar mouth. It does not take touches.
///
///     BooCoachOverlay(level: 1, step: step, moves: moves)
///         .frame(maxWidth: .infinity)
///         .padding(.bottom, 8)          // the play screen picks the spot
///
/// It is empty (zero size) when there is nothing to say, so it can always be in the view tree.
struct BooCoachOverlay: View {
    @Environment(\.theme) var theme
    @EnvironmentObject var services: GameServices

    let level: Int
    let step: Int
    let moves: Int
    var mode: GameMode = .journey

    init(level: Int, step: Int, moves: Int, mode: GameMode = .journey) {
        self.level = level
        self.step = step
        self.moves = moves
        self.mode = mode
    }

    var body: some View {
        ZStack {
            if let text = BooCoach.text(level: level, step: step, moves: moves, mode: mode) {
                BooCoachBubble(text: text)
                    .id(text + String(step))
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.62), value: step)
        .animation(.easeOut(duration: 0.2), value: moves > 2)
        .allowsHitTesting(false)
        .onAppear { logStep() }
        .onChange(of: step) { _, _ in logStep() }
        .onChange(of: BooCoach.text(level: level, step: step, moves: moves, mode: mode), initial: true) { _, text in
            // The bubble is a picture for the eyes only: VoiceOver says it.
            if let text = text { UIAccessibility.post(notification: .announcement, argument: text) }
        }
    }

    private func logStep() {
        guard BooCoach.isGuided(level: level, mode: mode), step < BooCoach.level1.count else { return }
        services.analytics.log(.tutorialStep(step + 1))
    }
}

/// Just the bubble, for any coach text.
struct BooCoachBubble: View {
    @Environment(\.theme) var theme
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Text(text)
            .font(theme.font(.bodyBold, size: 19))
            .foregroundStyle(Color(shellHex: 0x3A1C78))
            .multilineTextAlignment(.center)
            .lineSpacing(1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 11)
            .background(shape.fill(Color(shellHex: 0xFFF6E6)))
            .background(shape.fill(Color(shellHex: 0xC9A7F0)).offset(y: 5))
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 14)
            .padding(.horizontal, 18)
    }
}

/// The pointing hand that bobs over the jar to tap. Put its finger tip on the jar with
/// `.position(x: tip.x + size * 0.2, y: tip.y + size * 0.44)` for the default size, or use `BooCoach.handTip`.
/// Board agents may draw their own hand in SpriteKit instead; this is for SwiftUI overlays.
struct BooCoachHand: View {
    var size: CGFloat = 72
    @State var isDown = false

    init(size: CGFloat = 72) {
        self.size = size
    }

    var body: some View {
        Image("hand")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .offset(y: isDown ? 9 : 0)
            .shadow(color: Color.black.opacity(0.35), radius: 4, x: 0, y: 4)
            .allowsHitTesting(false)
            .onAppear {
                guard !ShellArt.isStill else { return }
                withAnimation(Animation.easeInOut(duration: 0.3).repeatForever(autoreverses: true)) {
                    isDown = true
                }
            }
    }
}
