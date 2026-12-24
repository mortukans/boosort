#if DEBUG
import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import UserMessagingPlatform

/// Review capture only, never in a Release build. `-review <folder>` writes what the app does to files there, so a
/// test can play with real touches without asking the slow accessibility service where the jars are:
///   events.log   every analytics event (with each ad decision), route, sheet and panel, with seconds since launch
///   board.json   where the jars are on screen, and which board this is
///   plan.json    a way to win from the board on screen, and (with -stuckPlan) a way to get stuck
///   perf.log     frames per second of the main thread, longest frame and memory, every 5 seconds
/// `-showTouches` draws a dot under every touch. Nothing here changes a rule, a number or a screen.
@MainActor
enum BooReview {
    static let folder: URL? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-review"), index + 1 < arguments.count else { return nil }
        let url = URL(fileURLWithPath: arguments[index + 1])
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static let processStart: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return Date() }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }()

    private static var meter: ReviewMeter?
    private static var level = "-"

    static func start() {
        guard folder != nil, meter == nil else { return }
        watch()
        meter = ReviewMeter()
        event("launch \(ProcessInfo.processInfo.arguments.dropFirst().joined(separator: " "))")
        for seconds in [0.5, 7.0] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                let info = ConsentInformation.shared, saved = UserDefaults.standard
                event("consent state status=\(info.consentStatus.rawValue) can=\(info.canRequestAds) "
                    + "asked=\(saved.bool(forKey: "consent_flow_finished")) "
                    + "gdpr=\(saved.object(forKey: "IABTCF_gdprApplies") ?? "-") "
                    + "purposes=\((saved.string(forKey: "IABTCF_PurposeConsents") ?? "-").prefix(12))")
            }
        }
        ConsoleAnalytics.mirror = { line in
            if line.hasPrefix("level_started") { BooReview.level = String(line.dropFirst(14)) }
            BooReview.event("analytics \(line)" + (line.hasPrefix("ad_") ? " [\(BooReview.level)]" : ""))
        }
    }

    static func event(_ text: String) {
        append("events.log", String(format: "%8.2f %@", Date().timeIntervalSince(processStart), text))
    }

    static func append(_ file: String, _ line: String) {
        guard let url = folder?.appendingPathComponent(file), let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    private static func write(_ file: String, _ object: [String: Any]) {
        guard let url = folder?.appendingPathComponent(file),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Random play and the clock

    private static weak var watchedScene: BooBoardScene?
    private static var lastFault: (text: String, state: BooState, count: Int)?

    /// Twice a second: a fault that stays for two seconds with the same board is written down. And the test's clock.
    static func watch() {
        if let scene = watchedScene, scene.view != nil, let text = scene.mismatch() {
            let same = lastFault.map { $0.text == text && $0.state == scene.state } ?? false
            lastFault = (text, scene.state, same ? (lastFault?.count ?? 0) + 1 : 1)
            if lastFault?.count == 4 { event("MISMATCH \(text) | level \(level) | \(scene.state)") }
        } else {
            lastFault = nil
        }
        guard let url = folder?.appendingPathComponent("clock"),
              let text = try? String(contentsOf: url, encoding: .utf8), let offset = TimeInterval(text), offset != DayClock.offset else { return }
        let day = DayClock.key(for: DayClock.now)
        DayClock.offset = offset
        event("clock \(DayClock.now)")
        if DayClock.key(for: DayClock.now) != day { NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil) }
    }

    // MARK: Board

    private static var planned: [BooState] = []
    private static var planID = 0
    private static var work: Task<Void, Never>?

    static func board(_ scene: BooBoardScene, area: CGRect, session: PlaySession, wax: Int, score: Int, undos: Int) {
        guard folder != nil, area.width > 0 else { return }
        watchedScene = scene
        let jars: [[Double]] = scene.jarRects.map {
            [Double(area.minX + $0.midX), Double(area.minY + area.height - $0.midY)]
        }
        let state = scene.state
        write("board.json", [
            "mode": session.mode.rawValue, "level": session.level, "moves": state.moves, "freed": state.freed.count,
            "over": scene.isOver, "jars": jars, "heights": state.jars.map { $0.done ? 4 : $0.g.count },
            "wax": wax, "score": score, "undos": undos
        ])
        if ProcessInfo.processInfo.arguments.contains("-noPlan") || planned.contains(state) { return }
        planned = [state]
        planID += 1
        let id = planID
        let wantsStuck = ProcessInfo.processInfo.arguments.contains("-stuckPlan")
        work?.cancel()
        work = Task { @MainActor in
            let made = await Task.detached(priority: .userInitiated) { () -> ([BooMove], [BooMove]) in
                return (BooEngine.solve(state).moves ?? [], wantsStuck ? BooReview.wayToGetStuck(state) : [])
            }.value
            guard !Task.isCancelled, id == planID else { return }
            for path in [made.0, made.1] {
                var step = state
                for move in path {
                    guard let next = BooEngine.apply(step, move)?.state else { break }
                    step = next
                    planned.append(step)
                }
            }
            write("plan.json", [
                "id": id, "mode": session.mode.rawValue, "level": session.level,
                "jars": jars, "win": made.0.map { [$0.from, $0.to] }, "stuck": made.1.map { [$0.from, $0.to] }
            ])
        }
    }

    /// Random legal moves until nothing useful is left: the shortest way found in 3 seconds.
    nonisolated static func wayToGetStuck(_ start: BooState) -> [BooMove] {
        var best: [BooMove] = []
        let end = Date().addingTimeInterval(3)
        while Date() < end {
            var state = start
            var path: [BooMove] = []
            while path.count < 60, best.isEmpty || path.count < best.count {
                let options = BooEngine.moves(state).filter { !BooEngine.isPointless(state, $0) }
                guard let move = options.randomElement(), let next = BooEngine.apply(state, move)?.state else { break }
                state = next
                path.append(move)
                if BooEngine.isWin(state) { path = []; break }
                // isStuck is slow in Debug: only ask when hardly any move is left.
                if BooEngine.moves(state).filter({ !BooEngine.isPointless(state, $0) }).count <= 2, BooEngine.isStuck(state) {
                    if best.isEmpty || path.count < best.count { best = path }
                    break
                }
            }
        }
        return best
    }
}

/// Counts main-thread frames, and draws the touch dots.
@MainActor
final class ReviewMeter: NSObject {
    private var link: CADisplayLink?
    private var frames = 0
    private var ticks = 0
    private var longest: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var from: CFTimeInterval = 0
    private weak var watched: UIWindow?

    override init() {
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if last == 0 { from = now }
        if last > 0 { longest = max(longest, now - last) }
        last = now
        frames += 1
        if watched == nil, ProcessInfo.processInfo.arguments.contains("-showTouches"),
           let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first {
            watched = window
            window.addGestureRecognizer(ReviewTouchDots())
        }
        ticks += 1
        if ticks % 30 == 0 { BooReview.watch() }
        guard now - from >= 5 else { return }
        BooReview.append("perf.log", String(
            format: "fps=%.1f longest_frame_ms=%.0f memory_mb=%.0f", Double(frames - 1) / (now - from), longest * 1000,
            ReviewMeter.memory()))
        frames = 1
        longest = 0
        from = now
    }

    private static func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// Never recognizes anything, so every touch goes on to the game as usual.
final class ReviewTouchDots: UIGestureRecognizer {
    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { return false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { return false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let window = view else { return }
        for touch in touches {
            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
            dot.center = touch.location(in: window)
            dot.layer.cornerRadius = 22
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.55)
            dot.isUserInteractionEnabled = false
            window.addSubview(dot)
            UIView.animate(withDuration: 0.45, delay: 0.1, options: [], animations: { dot.alpha = 0 }) { _ in
                dot.removeFromSuperview()
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
}
#endif
