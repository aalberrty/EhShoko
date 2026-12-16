import Darwin
import Foundation
import Synchronization

/// Reads the process's memory, as the system counts it against the app (`phys_footprint`),
/// every `interval` on a thread of its own, and keeps the highest reading. A gap between two
/// readings much longer than the interval means the process was suspended.
final class ProcessFootprintSampler: Sendable {
    struct Summary: Sendable, Equatable {
        /// The reading when the sampler started.
        var start: Int64
        var peak: Int64
        /// The longest time between two readings, in seconds.
        var longestGap: Double
    }

    private struct State {
        var start: Int64
        var peak: Int64
        var longestGap: Double = 0
        var isStopped = false
    }

    private let state: Mutex<State>
    private let interval: Duration

    /// Starts reading at once.
    init(interval: Duration = .milliseconds(50)) {
        let start = Self.footprint()
        state = Mutex(State(start: start, peak: start))
        self.interval = interval
        let thread = Thread { [self] in self.sample() }
        thread.qualityOfService = .userInitiated
        thread.name = "EhCore.ProcessFootprintSampler"
        thread.start()
    }

    /// Stops the readings and gives what they found, a last reading included.
    func stop() -> Summary {
        let last = Self.footprint()
        return state.withLock { state in
            state.isStopped = true
            state.peak = max(state.peak, last)
            return Summary(start: state.start, peak: state.peak, longestGap: state.longestGap)
        }
    }

    private func sample() {
        let clock = ContinuousClock()
        var previous = clock.now
        let pause = interval.seconds
        while true {
            Thread.sleep(forTimeInterval: pause)
            let now = clock.now
            let reading = Self.footprint()
            let gap = (now - previous).seconds
            previous = now
            let isStopped = state.withLock { state in
                guard !state.isStopped else { return true }
                state.peak = max(state.peak, reading)
                state.longestGap = max(state.longestGap, gap)
                return false
            }
            if isStopped { return }
        }
    }

    /// The process's footprint now, in bytes; 0 when the system does not say.
    static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}

extension Duration {
    /// The duration in seconds, as a number.
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
