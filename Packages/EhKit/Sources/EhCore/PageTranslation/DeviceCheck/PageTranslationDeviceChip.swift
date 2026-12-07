import Darwin
import Foundation

/// The chips that are turned down before anything is downloaded: the A12 generation and older.
///
/// On 2026-12-05 an iPad Pro 12.9-inch of 2018 (A12X) took 20.7 s a page on average and 1,325 MB
/// above reading without translation, about nine times the iPhone 14 Pro Max's time and three
/// times its memory (README section 12), and the owner judged it unusable. The devices iOS and
/// iPadOS 18 still run on with an A10, A12, A12X or A12Z are listed here by model identifier;
/// any identifier not listed (every newer device, and every future one) goes on to the check
/// that translates a page (`PageTranslationModelStore`'s device check).
public enum PageTranslationDeviceChip {
    /// Model identifier to chip. Names and identifiers as Xcode's device database has them
    /// (`Platforms/iPhoneOS.platform/usr/standalone/device_traits.db`, `ProductType` and
    /// `ProductDescription`); the chip of each model as Apple's specifications give it.
    static let turnedDown: [String: String] = [
        // iPhone XS, iPhone XS Max (two identifiers), iPhone XR: A12 Bionic.
        "iPhone11,2": "A12", "iPhone11,4": "A12", "iPhone11,6": "A12", "iPhone11,8": "A12",
        // iPad (7th generation), 2019: A10 Fusion, the one A10 device iPadOS 18 runs on.
        "iPad7,11": "A10", "iPad7,12": "A10",
        // iPad mini (5th generation) and iPad Air (3rd generation), 2019: A12 Bionic.
        "iPad11,1": "A12", "iPad11,2": "A12", "iPad11,3": "A12", "iPad11,4": "A12",
        // iPad (8th generation), 2020: A12 Bionic.
        "iPad11,6": "A12", "iPad11,7": "A12",
        // iPad Pro 11-inch (1st generation) and 12.9-inch (3rd generation), 2018: A12X Bionic.
        "iPad8,1": "A12X", "iPad8,2": "A12X", "iPad8,3": "A12X", "iPad8,4": "A12X",
        "iPad8,5": "A12X", "iPad8,6": "A12X", "iPad8,7": "A12X", "iPad8,8": "A12X",
        // iPad Pro 11-inch (2nd generation) and 12.9-inch (4th generation), 2020: A12Z Bionic.
        "iPad8,9": "A12Z", "iPad8,10": "A12Z", "iPad8,11": "A12Z", "iPad8,12": "A12Z",
    ]

    /// The chip of a device that is turned down, or `nil` for every other identifier.
    public static func turnedDownChip(modelIdentifier: String) -> String? {
        turnedDown[modelIdentifier]
    }

    /// This device's model identifier ("iPhone15,3"); in the simulator, the identifier of the
    /// device it simulates.
    public static func currentModelIdentifier(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let simulated = environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
