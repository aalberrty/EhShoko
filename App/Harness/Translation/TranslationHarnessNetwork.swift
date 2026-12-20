#if DEBUG || HARNESS
import Foundation
import Network
import os

/// What the harness can tell of the device's network: which kind it is on, so a download does
/// not start on mobile data, and how many bytes each interface has received, so a download's
/// size can be read off the device as well as off the store.
nonisolated enum TranslationHarnessNetwork {
    struct Path: Codable, Sendable {
        /// `satisfied`, `unsatisfied` or `requiresConnection`.
        var status: String
        /// The interfaces the system would use, the preferred one first: `wifi`, `cellular`,
        /// `wiredEthernet`, `loopback`, `other`.
        var interfaces: [String]
        /// Mobile data or a personal hotspot.
        var isExpensive: Bool
        /// Low Data Mode.
        var isConstrained: Bool
        /// The path goes over Wi-Fi or a cable.
        var usesWiFi: Bool

        /// A network a large download may use on someone's phone: Wi-Fi (or a cable) that the
        /// system does not call expensive.
        var isWiFi: Bool {
            status == "satisfied" && !isExpensive && usesWiFi
        }

        var summary: String {
            "\(status), \(interfaces.joined(separator: "+"))\(isExpensive ? ", expensive" : "")\(isConstrained ? ", constrained" : "")"
        }
    }

    /// The path the system has now. A monitor's first report comes at once.
    static func path() async -> Path {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let isReported = OSAllocatedUnfairLock(initialState: false)
            monitor.pathUpdateHandler = { path in
                let isFirst = isReported.withLock { reported in
                    defer { reported = true }
                    return !reported
                }
                guard isFirst else { return }
                monitor.cancel()
                continuation.resume(returning: Path(path))
            }
            monitor.start(queue: DispatchQueue(label: "TranslationHarness.Network", qos: .utility))
        }
    }

    /// Bytes received by each network interface since the device started, by its name: `en…`
    /// (Wi-Fi, or a cable to a Mac) and `pdp_ip…` (mobile data). The system's counters are 32
    /// bits wide and wrap; whoever reads two of them takes the difference modulo 2^32.
    static func received() -> [String: UInt64] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [:] }
        defer { freeifaddrs(first) }
        var counters: [String: UInt64] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK, let data = entry.ifa_data
            else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let bytes = UInt64(data.assumingMemoryBound(to: if_data.self).pointee.ifi_ibytes)
            if bytes > 0 { counters[name] = bytes }
        }
        return counters
    }
}

nonisolated extension TranslationHarnessNetwork.Path {
    init(_ path: NWPath) {
        status = switch path.status {
        case .satisfied: "satisfied"
        case .unsatisfied: "unsatisfied"
        case .requiresConnection: "requiresConnection"
        @unknown default: "unknown"
        }
        interfaces = path.availableInterfaces.map { interface in
            switch interface.type {
            case .wifi: "wifi"
            case .cellular: "cellular"
            case .wiredEthernet: "wiredEthernet"
            case .loopback: "loopback"
            case .other: "other"
            @unknown default: "unknown"
            }
        }
        isExpensive = path.isExpensive
        isConstrained = path.isConstrained
        usesWiFi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
    }
}
#endif
