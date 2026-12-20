#if DEBUG || HARNESS
import Observation
import SwiftUI

/// What Compare's handle did while a finger dragged it, for the walks that drag it
/// (`translation-wipe-*`): a launch with `-ReaderWipeProbe YES` gives the wipe one.
///
/// Where the handle rests after the finger lifts says nothing of the way there. So at every
/// layout of the handle during a drag the probe notes how far its centre stood from where
/// the finger asked for it, and whether it went back while the finger went on: a handle that
/// stands in two places on alternate frames, which the eye sees as two handles, shows in
/// both. After the lift it says so in an element the walk reads (`reader.wipe.probe`).
///
/// It belongs to the wipe's view and goes with it. Without the launch argument there is none
/// and the wipe's hooks do nothing.
@MainActor
@Observable
final class ReaderWipeProbe {
    static let identifier = "reader.wipe.probe"

    /// A probe where the launch asks for one.
    static var atLaunch: ReaderWipeProbe? {
        UserDefaults.standard.bool(forKey: "ReaderWipeProbe") ? ReaderWipeProbe() : nil
    }

    /// "drag 3: 41 moves, worst 0.0 pt, 0 reversals", set when a finger lifts.
    private(set) var summary = "drag 0"

    @ObservationIgnored private var drags = 0
    @ObservationIgnored private var moves = 0
    @ObservationIgnored private var worst: CGFloat = 0
    @ObservationIgnored private var reversals = 0
    /// Where on the screen the finger asked for the handle's centre last, and at the layout
    /// before; `nil` while no finger is on it.
    @ObservationIgnored private var asked: CGFloat?
    @ObservationIgnored private var askedAtLastLayout: CGFloat?
    @ObservationIgnored private var handle: CGFloat?

    /// The finger moved: the handle's centre belongs at `x` on the screen, limits applied.
    func fingerAsked(for x: CGFloat) {
        moves += 1
        asked = x
    }

    /// The handle was laid out with its centre at `x` on the screen.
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

    /// The finger lifted, or the system took the touch away.
    func lifted() {
        guard asked != nil else { return }
        drags += 1
        summary = "drag \(drags): \(moves) moves, worst \(String(format: "%.1f", Double(worst))) pt, \(reversals) reversals"
        moves = 0
        worst = 0
        reversals = 0
        asked = nil
        askedAtLastLayout = nil
    }
}

extension View {
    /// On the wipe's column: tells the probe where the handle's centre is laid out.
    @ViewBuilder
    func wipeProbeHandle(_ probe: ReaderWipeProbe?) -> some View {
        if let probe {
            onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { probe.handleLaidOut(at: $0) }
        } else {
            self
        }
    }

    /// On the wipe: the element the walk reads the probe's summary from.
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
