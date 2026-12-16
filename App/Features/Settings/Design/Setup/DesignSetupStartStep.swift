import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Start = L10n.Localizable.Settings.Design.Setup.Start

/// A tile sets the whole draft to its preset; "Keep what I have" sets it back to the current
/// choices, and the presets take turns on the stage again.
///
/// The stage has no glass around it and pauses itself when it is not seen; the screen says when
/// an alert covers it.
struct DesignSetupStartStep: View {
    let model: DesignSetupModel
    let isCovered: Bool

    var body: some View {
        VStack(spacing: 0) {
            DesignSetupHeading(title: Start.title, caption: Start.body)
            // Stays on the selected preset when there is one: coming back to this step, or
            // starting from the offer's choice. With "Keep what I have" the presets take turns.
            PresetStage(selection: selection, staysOnInitialSelection: true, isCovered: isCovered)
                .frame(maxWidth: .infinity)
            DesignCard(
                title: Start.keep, description: model.current.localizedSummary,
                isSelected: model.startingPoint == nil, isCompact: true
            ) {
                model.selectStartingPoint(nil)
            } picture: {
                DesignPreview(.firstScreen(model.current))
                    .frame(width: 32, height: 32 * DesignOptionCard.previewAspect)
            }
            .padding(.top, Tokens.Spacing.large)
            if model.replacesLaterChoices {
                Text(Start.replace)
                    .settingsFootnote()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Tokens.Spacing.large)
                    .padding(.top, Tokens.Spacing.small)
            }
        }
    }

    private var selection: Binding<DesignStyle?> {
        Binding(get: { model.startingPoint }, set: { model.selectStartingPoint($0) })
    }
}
