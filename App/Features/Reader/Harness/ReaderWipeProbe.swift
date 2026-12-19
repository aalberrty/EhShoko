#if DEBUG || HARNESS
import Observation
import SwiftUI

/// Tracks Compare handle tracking accuracy during drag walks (`-ReaderWipeProbe YES`).
/// `UITests/Walks/TranslationWalks+Wipe.swift` reads `#reader.wipe.probe` and parses the four
/// numbers from `"drag %d: %d moves, worst %.1f pt, %d reversals"`; the top-leading readout
/// position also anchors Wall's controls-visibility check against the safe area top.
@MainActor
@Observable
final class ReaderWipeProbe {
    static let identifier = "reader.wipe.probe"

    static var atLaunch: ReaderWipeProbe? {
        UserDefaults.standard.bool(forKey: "ReaderWipeProbe") ? ReaderWipeProbe() : nil
    }

    private(set) var summary = "drag 0"

    @ObservationIgnored private var drags = 0
    @ObservationIgnored private var moves = 0
    @ObservationIgnored private var worst: CGFloat = 0
    @ObservationIgnored private var reversals = 0
    @ObservationIgnored private var asked: CGFloat?
    @ObservationIgnored private var askedAtLastLayout: CGFloat?
    @ObservationIgnored private var handle: CGFloat?

    func fingerAsked(for x: CGFloat) {
        moves += 1
        asked = x
    }

    func handleLaidOut(at x: CGFloat) {
        defer { handle = x }
        guard let asked else { return }
        worst = max(worst, abs(x - asked))
        if let handle, let before = askedAtLastLayout {
            let fingerStep = asked - before
            let handleStep = x - handle
            if abs(handleStep) > 0.5, fingerStep * handleStep < 0 || fingerStep == 0 {
                reversals += 1
            }
        }
        askedAtLastLayout = asked
    }

    func lifted() {
        guard asked != nil else { return }
        drags += 1
        let worstText = String(format: "%.1f", Double(worst))
        summary = "drag \(drags): \(moves) moves, worst \(worstText) pt, \(reversals) reversals"
        moves = 0
        worst = 0
        reversals = 0
        asked = nil
        askedAtLastLayout = nil
    }
}

extension View {
    @ViewBuilder
    func wipeProbeHandle(_ probe: ReaderWipeProbe?) -> some View {
        if let probe {
            onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { probe.handleLaidOut(at: $0) }
        } else {
            self
        }
    }

    @ViewBuilder
    func wipeProbeReadout(_ probe: ReaderWipeProbe?) -> some View {
        if let probe {
            overlay(alignment: .topLeading) { ReaderWipeProbeReadout(probe: probe) }
        } else {
            self
        }
    }
}

private struct ReaderWipeProbeReadout: View {
    let probe: ReaderWipeProbe

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier(ReaderWipeProbe.identifier)
            .accessibilityLabel(Text(verbatim: "Wipe probe"))
            .accessibilityValue(Text(verbatim: probe.summary))
    }
}
#endif
