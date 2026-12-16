#if DEBUG || HARNESS
import Foundation

/// What the runs that drive the model store write: `download`, `delete` and `store`.
nonisolated extension TranslationHarnessResult {
    /// A `download` run. Times are seconds since the run began; sizes are bytes.
    struct Download: Codable, Sendable {
        /// What was asked for, in the store's order.
        var artifacts: [Artifact] = []
        /// The model set the store resolved the run's choices to, when the run named no artifact.
        var modelSetKey: String?
        /// The host of a private store, when the run named one. Never a token: the run has none.
        var privateSourceHost: String?
        var network: TranslationHarnessNetwork.Path?
        /// False: every transfer this run started waits for Wi-Fi rather than use mobile data.
        var allowsMobileData = false
        var totalBytes: Int64 = 0
        /// What was left to fetch when the store had read its folder, before anything was asked.
        var bytesLeftAtStart: Int64 = 0
        /// What earlier launches left on disk for files that are not whole yet.
        var onDiskAtStart: [PartialFile] = []
        /// Every change of an artifact's state the run saw (looked at ten times a second).
        var timeline: [Event] = []
        /// Once a second: the bytes here, and the device's network counters.
        var samples: [Sample] = []
        /// Every range the store asked of its transport in this launch, and how it was met.
        var transfers: [Transfer] = []
        /// Every package built on the device in this launch, from its author's file.
        var builds: [Build] = []
        /// Files hashed again by the harness after the install, against the catalog.
        var verified: [Verified] = []
        /// When every byte was here, and when every artifact was installed and prepared.
        var downloadedAfterS: Double?
        var installedAfterS: Double?
        /// For a download begun with nothing here; one taken up again has no speed of its own.
        var meanBytesPerSecond: Double?

        struct Artifact: Codable, Sendable {
            var id: String
            var bytes: Int64
            var sharing: String
            var stateAtStart: String
            var bytesHereAtStart: Int64
            var stateAtEnd: String?
            var bytesOnDisk: Int64?
        }

        /// A file of the catalog that a download left unfinished.
        struct PartialFile: Codable, Sendable {
            var artifact: String
            var path: String
            var bytes: Int64
            /// The length of `<path>.part`: ranges joined in the file's order.
            var partBytes: Int64
            /// Ranges that arrived whole before their turn (`<path>.chunk-<n>`).
            var chunksWaiting: [Int]
        }

        struct Event: Codable, Sendable {
            var artifact: String
            var state: String
            var atS: Double
        }

        struct Sample: Codable, Sendable {
            var atS: Double
            var bytesHere: Int64
            /// Bytes each interface has received since the device started, as 32-bit counters
            /// that wrap: `en…` is Wi-Fi (or a cable), `pdp_ip…` is mobile data.
            var received: [String: UInt64]
        }

        struct Transfer: Codable, Sendable {
            /// The artifact and the file's path in it.
            var file: String
            /// Which range of 32 MiB of the file, from 0.
            var chunk: Int
            var firstByte: Int64
            var bytes: Int64
            var host: String
            /// `started`: a new request. `joined`: the system still had the transfer from an
            /// earlier launch. `delivered`: the range was in place. `nil`: never reached the
            /// session (cancelled first).
            var met: String?
            var askedAtS: Double
            /// The first progress reported: far from zero when the transfer was already under way.
            var firstBytesSeen: Int64?
            var endedAtS: Double?
            /// `finished`, `refused <status>`, `cancelled` or the error.
            var outcome: String?
        }

        /// A package the app's builder made. The store shows no state of its own for it: on
        /// the timeline it is a part of `installing`.
        struct Build: Codable, Sendable {
            var artifact: String
            var startedAtS: Double
            /// The builder alone: not the download before it, not the compiling after it.
            var seconds: Double
            /// The process's highest footprint since it started, before the build and after:
            /// the build raised it when the second is the larger.
            var lifetimeFootprintPeakBefore: UInt64
            var lifetimeFootprintPeakAfter: UInt64
            /// The files of the package, hashed by the harness before the store compiled it.
            var files: [File]
            /// `built`, `cancelled` or the error.
            var outcome: String

            struct File: Codable, Sendable {
                /// The file's path in the catalog.
                var path: String
                var bytes: Int64
                var sha256: String?
                var isTheCatalogs: Bool
            }
        }

        struct Verified: Codable, Sendable {
            var artifact: String
            /// Plain files of the catalog still on disk: hashed here and compared.
            var filesHashed: Int
            var filesMatching: Int
            var mismatched: [String]
            /// Files of Core ML packages: the store checks them, compiles the package and
            /// deletes it, so only the compiled model can be looked for afterwards.
            var packageFiles: Int
            var compiledModels: Int
            var compiledModelsPresent: Int
            var hashingMs: Double
        }
    }

    /// One artifact of a `delete` run.
    struct Deleted: Codable, Sendable {
        var id: String
        var stateBefore: String
        var bytesBefore: Int64
        var folderIsGone: Bool
    }

    /// A `store` run: the first look at the model store in a process, as a reader takes it
    /// after its first page (`ReaderTranslationModel.readCount`). All on the main actor.
    struct StoreStart: Codable, Sendable {
        /// Seconds from the run's start to the look: the launch's own work is over by then.
        var lookedAtS: Double
        /// Making the store: its first read makes the app's store, which opens the background
        /// download session. Wall time on the main actor, and the main thread's own CPU time in it.
        var makingMs: Double
        var makingCPUMs: Double
        /// Resolving the model set from the choices and the sources: what the reader reads next.
        var resolvingMs: Double
        var modelSetKey: String?
        /// A second read of the store, for scale.
        var secondReadMs: Double
        /// Reading the store's folder, which the first press of Translate waits for; not on the
        /// main actor, so this is a wait and not a stall.
        var refreshMs: Double
        var installedAfterRefresh: [String]
    }
}
#endif
