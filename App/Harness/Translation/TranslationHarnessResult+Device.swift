#if DEBUG || HARNESS
import EhCore
import Foundation
import UIKit

nonisolated extension TranslationHarnessResult.Device {
    static var current: Self {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        let info = ProcessInfo.processInfo
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        #if DEBUG
        let isDebugBuild = true
        #else
        let isDebugBuild = false
        #endif
        let volume = try? URL.homeDirectory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        )
        return Self(
            model: info.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine,
            system: info.operatingSystemVersionString, isSimulator: isSimulator, isDebugBuild: isDebugBuild,
            isLowPowerModeEnabled: info.isLowPowerModeEnabled, processorCount: info.activeProcessorCount,
            physicalMemory: info.physicalMemory, volumeFreeBytes: volume?.volumeAvailableCapacityForImportantUsage,
            volumeBytes: volume?.volumeTotalCapacity.map(Int64.init),
            appStoreAllowsMobileData: PageTranslationModelStore.liveTransportAllowsCellularAccess
        )
    }
}

nonisolated extension TranslationHarnessResult.Power.Reading {
    @MainActor
    static func current() -> Self {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let state = switch device.batteryState {
        case .unplugged: "unplugged"
        case .charging: "charging"
        case .full: "full"
        case .unknown: "unknown"
        @unknown default: "unknown"
        }
        return Self(
            state: state, level: device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil,
            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }
}
nonisolated extension PageTranslationStatus {
    var harnessName: String {
        switch self {
        case .translated: "translated"
        case .nothingToDraw: "nothingToDraw"
        case .skipped: "skipped"
        case let .failed(failure): "failed: \(failure)"
        case .loadingModels: "loadingModels"
        case .translating: "translating"
        }
    }
}
#endif
