import Foundation

/// Holds one preloaded ad: loads it, forgets it when it is too old, and retries with growing pauses.
@MainActor
final class AdSlot<Ad> {
    private let lifetime: TimeInterval
    private let loader: @MainActor () async throws -> Ad
    private let onError: @MainActor (String) -> Void
    private let onChange: @MainActor () -> Void

    private var ad: Ad?
    private var loadedAt: Date?
    private var isLoading = false
    private var isEnabled = true
    private var failures = 0
    private var retryTask: Task<Void, Never>?

    init(
        lifetime: TimeInterval,
        loader: @escaping @MainActor () async throws -> Ad,
        onError: @escaping @MainActor (String) -> Void,
        onChange: @escaping @MainActor () -> Void
    ) {
        self.lifetime = lifetime
        self.loader = loader
        self.onError = onError
        self.onChange = onChange
    }

    var isReady: Bool {
        guard ad != nil, let loadedAt = loadedAt else { return false }
        return Date().timeIntervalSince(loadedAt) < lifetime
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            loadIfNeeded()
        } else {
            retryTask?.cancel()
            retryTask = nil
            ad = nil
            loadedAt = nil
            onChange()
        }
    }

    /// Safe to call often. An outside call also restarts a slot that had given up.
    func loadIfNeeded() {
        guard isEnabled, !isLoading, !isReady else { return }
        retryTask?.cancel()
        retryTask = nil
        ad = nil
        loadedAt = nil
        isLoading = true
        let load = loader
        Task { [weak self] in
            do {
                let loaded = try await load()
                self?.didLoad(loaded)
            } catch {
                self?.didFail(error)
            }
        }
    }

    /// Hands out the ad once and empties the slot.
    func take() -> Ad? {
        guard isReady, let current = ad else {
            ad = nil
            loadedAt = nil
            return nil
        }
        ad = nil
        loadedAt = nil
        onChange()
        return current
    }

    private func didLoad(_ loaded: Ad) {
        isLoading = false
        failures = 0
        guard isEnabled else { return }
        ad = loaded
        loadedAt = Date()
        onChange()
    }

    private func didFail(_ error: Error) {
        isLoading = false
        failures += 1
        onError(error.localizedDescription)
        // 4, 8, 16, 32, 64 seconds, then stop until the next loadIfNeeded() call.
        guard isEnabled, failures <= 5 else {
            failures = 0
            return
        }
        let seconds = UInt64(4) << UInt64(failures - 1)
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if Task.isCancelled { return }
            self?.retry()
        }
    }

    private func retry() {
        retryTask = nil
        loadIfNeeded()
    }
}
