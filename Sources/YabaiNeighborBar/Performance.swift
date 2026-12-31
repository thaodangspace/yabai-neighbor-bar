import Foundation
import os

struct ResourceSample {
    let time = ProcessInfo.processInfo.systemUptime
    let cpuSeconds: Double
    let footprint: UInt64
    let threads: Int32
    let descriptors: Int

    init?() {
        var task = proc_taskinfo()
        var usage = rusage_info_v2()
        let size = Int32(MemoryLayout.size(ofValue: task))
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
            }
        }
        guard status == 0, proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &task, size) == size else { return nil }
        footprint = usage.ri_phys_footprint
        threads = task.pti_threadnum
        var cpu = rusage()
        guard getrusage(RUSAGE_SELF, &cpu) == 0 else { return nil }
        cpuSeconds = Double(cpu.ru_utime.tv_sec + cpu.ru_stime.tv_sec) + Double(cpu.ru_utime.tv_usec + cpu.ru_stime.tv_usec) / 1e6
        // Saturate at 1024 rather than allocating proportional to a potential leak.
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: 1024)
        descriptors = files.withUnsafeMutableBytes { Int(proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))) / stride }
    }
}

struct LoadGuard {
    private var strikes = 0
    private(set) var reduced = false
    mutating func observe(cpu: Double, bytes: UInt64) {
        let overloaded = cpu > 5 || bytes > 100 * 1024 * 1024
        strikes = overloaded ? min(3, strikes + 1) : 0
        if strikes == 3 { reduced = true }
        if cpu < 2 && bytes < 85 * 1024 * 1024 { reduced = false }
    }
}

@MainActor
enum Performance {
    static let logger = Logger(subsystem: "dev.local.YabaiNeighborBar", category: "performance")
    static let signposter = OSSignposter(logger: logger)
    nonisolated static let commands = OSAllocatedUnfairLock(initialState: (runs: 0, timeouts: 0))
    // At most one pending probe, even if the main queue stops responding.
    nonisolated static func probeMainQueue() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10) {
            let start = DispatchTime.now()
            let answered = OSAllocatedUnfairLock(initialState: false)
            DispatchQueue.main.async {
                answered.withLock { $0 = true }
                probeMainQueue()
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: start + 1) {
                if !answered.withLock({ $0 }) {
                    Logger(subsystem: "dev.local.YabaiNeighborBar", category: "performance").warning("Main queue unresponsive for 1s")
                }
            }
        }
    }

    static var previous: ResourceSample?
    static var load = LoadGuard()
    static var durations = [Int]()
    static var failures = 0
    static var stalls = 0

    static func record(start: Double, renderStart: Double, failed: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if durations.count < 512 { durations.append(Int((now - start) * 1000)) }
        if failed { failures += 1 }
        if now - renderStart > 0.05 { stalls += 1 }
    }

    static func report(cache: Int) {
        guard let current = ResourceSample() else { return }
        defer { previous = current }
        guard let last = previous, current.time > last.time else { return }
        let cpu = 100 * (current.cpuSeconds - last.cpuSeconds) / (current.time - last.time)
        load.observe(cpu: cpu, bytes: current.footprint)
        let counts = commands.withLock { value in defer { value = (0, 0) }; return value }
        let p95 = durations.isEmpty ? 0 : durations.sorted()[(durations.count * 95 - 1) / 100]
        let summary = "seconds=\(Int(current.time - last.time)) cpuPct=\(String(format: "%.3f", cpu)) footprintKiB=\(current.footprint / 1024) threads=\(current.threads) fd=\(current.descriptors) cache=\(cache) commands=\(counts.runs) timeouts=\(counts.timeouts) refreshes=\(durations.count) failures=\(failures) p95ms=\(p95) slowRenders=\(stalls) reduced=\(load.reduced)"
        logger.notice("\(summary, privacy: .public)")
        durations.removeAll(keepingCapacity: true)
        failures = 0
        stalls = 0
    }
}
