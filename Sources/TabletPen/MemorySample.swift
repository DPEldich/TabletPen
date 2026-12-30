import Darwin
import Foundation
import OSLog

struct MemorySample {
    let currentMiB: Double
    let peakMiB: Double

    init?() {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { return nil }
        currentMiB = Double(info.ri_phys_footprint) / 1_048_576
        peakMiB = Double(info.ri_lifetime_max_phys_footprint) / 1_048_576
    }
}

// One sample per minute plus both sides of window teardown. Keep no sample
// history in memory and never record note contents, paths or coordinates.
final class SessionDiagnostics {
    // This measures delivery to the canvas, not display latency. The event
    // timestamp and CLOCK_UPTIME_RAW both exclude time asleep.
    private var samples = 0
    private var late = 0
    private var maxDelay = 0.0

    func receivedMotion(at timestamp: TimeInterval) {
        guard timestamp > 0 else { return }
        let delay = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 - timestamp * 1000
        guard delay >= 0 else { return }
        samples += 1
        if delay > 33.33 { late += 1 }
        maxDelay = max(maxDelay, delay)
    }

    private let log = Logger(subsystem: "local.tabletpen.editor", category: "Memory")
    private var pressure: DispatchSourceMemoryPressure?
    private var timer: Timer?

    func start() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical], queue: .main)
        pressure = source
        source.setEventHandler { [weak self] in
            guard let self, let event = self.pressure?.data else { return }
            self.record(event.contains(.critical) ? "pressure-critical" :
                        event.contains(.warning) ? "pressure-warning" : "pressure-normal")
        }
        source.activate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.record("running")
        }
        record("launch")
    }

    func record(_ phase: String) {
        if samples > 0 {
            log.notice("motionEvents=\(self.samples) over33ms=\(self.late) maxDeliveryMs=\(self.maxDelay, format: .fixed(precision: 2))")
            samples = 0
            late = 0
            maxDelay = 0
        }
        guard let sample = MemorySample() else {
            log.error("Cannot read memory footprint at \(phase, privacy: .public)")
            return
        }
        log.notice("\(phase, privacy: .public) footprintMiB=\(sample.currentMiB, format: .fixed(precision: 2)) peakMiB=\(sample.peakMiB, format: .fixed(precision: 2))")
    }

    deinit {
        timer?.invalidate()
        pressure?.cancel()
    }
}
