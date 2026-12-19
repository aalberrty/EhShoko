import SwiftUI
#if DEBUG || HARNESS
import EhCore
import EhModels
import UIKit
#endif

/// The app's root, or a harness in its place when launched with `-Harness <name>`.
struct HarnessGate<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if DEBUG || HARNESS
        gated.onAppear { HarnessAwake.keepIfMeasuring() }
        #else
        content()
        #endif
    }

    #if DEBUG || HARNESS
    @ViewBuilder
    private var gated: some View {
        switch HarnessRequest.atLaunch {
        case .part: PartHarnessView()
        case .list: ListHarnessView(options: .atLaunch)
        case .reader: ReaderHarnessView().harnessLaunchActions { _ in }
        case .previews: PresetStageHarness()
        case .rest: HarnessRestView()
        case .translation: TranslationHarnessView()
        case nil: content()
        }
    }
    #endif
}

#if DEBUG || HARNESS
enum HarnessRequest: String {
    case part, list, reader, previews, rest, translation
    static let atLaunch = UserDefaults.standard.string(forKey: "Harness").flatMap(HarnessRequest.init(rawValue:))
}

enum HarnessAwake {
    @MainActor
    static func keepIfMeasuring() {
        let quits = UserDefaults.standard.double(forKey: "HarnessExitAfter") > 0
        if HarnessRequest.atLaunch != nil || quits { UIApplication.shared.isIdleTimerDisabled = true }
    }
}

/// Constrains a harness container to a fixed width and matching horizontal size class.
struct HarnessWidthModifier: ViewModifier {
    let width: Int
    var centers = true

    func body(content: Content) -> some View {
        if width > 0 {
            content
                .frame(width: centers ? CGFloat(width) : nil)
                .frame(maxWidth: centers ? .infinity : CGFloat(width))
                .environment(\.horizontalSizeClass, width >= 700 ? .regular : .compact)
        } else {
            content.frame(maxWidth: centers ? nil : .infinity)
        }
    }
}

/// Rest screen between measuring-session recordings (`-Harness rest`, `-HarnessRestLabel`).
struct HarnessRestView: View {
    private let label = UserDefaults.standard.string(forKey: "HarnessRestLabel") ?? ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            GeometryReader { proxy in
                let seconds = timeline.date.timeIntervalSinceReferenceDate
                Text(verbatim: label.isEmpty ? "EhShoko is being measured" : "EhShoko is being measured · \(label)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(Color(white: 0.28))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: min(proxy.size.width - 48, 420))
                    .position(Self.position(at: seconds, in: proxy.size))
                    .animation(.linear(duration: 1), value: Int(seconds))
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
    }

    private static func position(at seconds: Double, in size: CGSize) -> CGPoint {
        func sweep(_ period: Double) -> Double {
            let phase = seconds.truncatingRemainder(dividingBy: period) / period
            return phase < 0.5 ? phase * 2 : 2 - phase * 2
        }
        let inset = CGSize(width: min(size.width / 2, 234), height: 60)
        return CGPoint(
            x: inset.width + (size.width - inset.width * 2) * sweep(97),
            y: inset.height + (size.height - inset.height * 2) * sweep(61)
        )
    }
}

/// Moving preview (`PresetStage`) in a sheet for measuring (`-Harness previews`).
struct PresetStageHarness: View {
    @State private var selection: DesignStyle?
    @State private var isPresented = false
    @State private var store = SettingsStore(
        defaults: UserDefaults(suiteName: "app.ehshoko.preview-harness") ?? .standard
    )

    var body: some View {
        Button { isPresented = true } label: { Text(verbatim: "Open the moving preview") }
            .sheet(isPresented: $isPresented) {
                PresetStage(selection: $selection).lookEnvironment(.shelf, accent: .systemBlue).environment(store)
            }
            .task { isPresented = true }
    }
}
#endif
