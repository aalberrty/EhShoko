import EhCore
import EhModels
import os
import SwiftUI

/// A still picture of a design choice: a schematic of flat shapes drawn by one `Canvas` from a
/// look's tokens. It never creates a part, holds nothing after it leaves the screen, and draws
/// again only when its subject, the look, the appearance, the accent or its size changes.
///
/// It draws on a 100 × 160 grid scaled to its width; the caller gives it a width (or a frame)
/// in points that does not grow with the text size.
///
/// Which look it is drawn in: an option of Colours and type always in its own; otherwise the
/// look passed in; otherwise, for a set of choices, their look; otherwise the app's look.
struct DesignPreview: View {
    nonisolated enum Subject: Hashable, Sendable {
        case option(DesignPart, DesignOption)
        case firstScreen(DesignChoices)
        case gallery(DesignChoices)
        case reader(DesignChoices)
    }

    let subject: Subject
    /// `nil` for the app's look.
    var look: DesignStyle?

    @Environment(\.look) private var appLook
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(SettingsStore.self) private var settings

    init(_ subject: Subject, look: DesignStyle? = nil) {
        self.subject = subject
        self.look = look
    }

    var body: some View {
        let drawnLook = subject.look(given: look, app: appLook)
        let tint = drawnLook.tint(for: settings.accentColor)
        let palette = SchematicPalette(
            look: drawnLook, accent: tint.tint, onAccent: tint.onTint, colorScheme: colorScheme, contrast: contrast
        )
        SchematicView(subject: subject, palette: palette)
            .equatable()
            .aspectRatio(5 / 8, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel(Text(subject.accessibilityLabel))
            .accessibilityAddTraits(.isImage)
    }
}

nonisolated extension DesignPreview.Subject {
    func look(given look: DesignStyle?, app: Look) -> Look {
        switch self {
        case .option(.look, .style(let style)): Look(style)
        case .option: look.map(Look.init) ?? app
        case .firstScreen(let choices), .gallery(let choices), .reader(let choices): Look(look ?? choices.look)
        }
    }
}

/// The canvas itself, compared by value so that a parent's update that changes none of its
/// inputs does not draw it again.
private struct SchematicView: View, Equatable {
    let subject: DesignPreview.Subject
    let palette: SchematicPalette

    private static let signposter = OSSignposter(
        subsystem: PerformanceSignposts.subsystem, category: PerformanceSignposts.category
    )

    var body: some View {
        Canvas { context, size in
            let interval = Self.signposter.beginInterval("SchematicDraw")
            SchematicRenderer.render(subject, palette: palette, into: context, size: size)
            Self.signposter.endInterval("SchematicDraw", interval)
        }
    }
}
