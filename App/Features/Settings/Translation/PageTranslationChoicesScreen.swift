import EhFeatures
import EhModels
import SwiftUI

/// A card for every choice of the catalog, comparing it with the others. A tap applies an
/// installed model at once; a missing one downloads and applies when it is installed. A choice
/// this user's sources cannot provide is listed and cannot be chosen. The footer is the one
/// place that says what the figures were measured on; a card marks only what was run on a Mac.
struct PageTranslationChoicesScreen: View {
    let model: PageTranslationSettingsModel
    let role: ModelRole

    @State private var choices = 0

    var body: some View {
        List {
            Section {
                ForEach(model.cards(for: role)) { card in
                    PageTranslationChoiceCardView(card: card) {
                        if willChange(card) { choices += 1 }
                        Task { await model.choose(card.choice) }
                    }
                    .equatable()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            } footer: {
                Text(L10n.Localizable.Settings.Translation.Measured.footer(
                    PageTranslationMeasurements.testPageCount, PageTranslationMeasurements.phoneName
                ))
                .settingsFootnote()
            }
        }
        .settingsFormStyle()
        .navigationTitle(role.title)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: choices)
    }

    private func willChange(_ card: PageTranslationChoiceCard) -> Bool {
        if card.isSelected { return model.pending[role] != nil }
        if !card.isPending { return true }
        switch card.availability {
        case .failed, .paused: return true
        default: return false
        }
    }
}

struct PageTranslationChildScreen: View {
    let route: PageTranslationChildRoute

    var body: some View {
        switch route.destination {
        case .choices(let role): PageTranslationChoicesScreen(model: route.parent, role: role)
        case .licences: PageTranslationLicencesScreen(model: route.parent)
        }
    }
}
