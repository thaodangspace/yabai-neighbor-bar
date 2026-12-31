import Foundation

/// Schedules snapshots without overlapping requests. A pending trigger is coalesced
/// into one additional fetch when the in-flight fetch finishes.
@MainActor
final class RefreshCoordinator<Snapshot: Sendable> {
    private let fetch: @Sendable () async throws -> Snapshot
    private let receive: @MainActor (Result<Snapshot, Error>) -> Void
    private var inFlight = false
    private var pending = false
    private var stopped = false
    private var cooldown: Task<Void, Never>?
    private var failures = 0

    nonisolated static func delay(failures: Int) -> Double {
        failures == 0 ? 0 : Double(min(120, 1 << min(7, failures - 1)))
    }

    init(fetch: @escaping @Sendable () async throws -> Snapshot,
         receive: @escaping @MainActor (Result<Snapshot, Error>) -> Void) {
        self.fetch = fetch
        self.receive = receive
    }

    func refresh() {
        guard !stopped else { return }
        if inFlight { pending = true; return }
        guard cooldown == nil else { pending = true; return }
        inFlight = true
        let start = ProcessInfo.processInfo.systemUptime
        let interval = Performance.signposter.beginInterval("Refresh")
        Task { [weak self, fetch] in
            let result: Result<Snapshot, Error>
            do { result = .success(try await fetch()) }
            catch { result = .failure(error) }
            defer { Performance.signposter.endInterval("Refresh", interval) }
            guard let self, !self.stopped else { return }
            let renderStart = ProcessInfo.processInfo.systemUptime
            self.receive(result)
            if case .failure = result { self.failures += 1 } else { self.failures = 0 }
            Performance.record(start: start, renderStart: renderStart, failed: self.failures > 0)
            self.inFlight = false
            let delay = Self.delay(failures: self.failures)
            if delay > 0 {
                self.cooldown = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    self?.cooldown = nil
                    self?.flush()
                }
            } else { self.flush() }
        }
    }

    private func flush() {
        guard pending else { return }
        pending = false
        refresh()
    }

    func stop() {
        cooldown?.cancel()
        stopped = true
        pending = false
    }
}
