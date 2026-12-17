import EhFeatures
import EhModels
import SwiftUI

/// Edits the search filter of one `FilterRange`. Opens on the range of the list that presented
/// it. Every change is saved as it is made, so Done only closes the sheet.
struct FiltersSheet: View {
    @State private var model: FiltersModel
    @FocusState private var focusedBound: FiltersModel.Bound?
    @Environment(\.dismiss) private var dismiss

    init(range: FilterRange) {
        _model = State(initialValue: FiltersModel(range: range))
    }

    var body: some View {
        NavigationStack {
            Form {
                FiltersRangeSection(model: model)
                FiltersCategorySection(model: model)
                FiltersNarrowingSection(model: model, focusedBound: $focusedBound)
            }
            .lookFormStyle(sectionSpacing: .compact)
            .navigationTitle(L10n.Localizable.FiltersView.Title.filters)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FiltersResetButton(model: model)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetConfirmButton { dismiss() }
                }
            }
        }
        // The model decides where focus goes on return; the field reports where the user taps.
        .onChange(of: model.focusedBound) { _, bound in
            if focusedBound != bound { focusedBound = bound }
        }
        .onChange(of: focusedBound) { _, bound in
            if model.focusedBound != bound { model.focusedBound = bound }
        }
    }
}

/// Resets the edited range after a confirmation.
private struct FiltersResetButton: View {
    @Bindable var model: FiltersModel

    var body: some View {
        Button(L10n.Localizable.ConfirmationDialog.Button.reset) {
            model.presentResetConfirmation()
        }
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.reset,
            isPresented: $model.isResetConfirmationPresented, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.reset, role: .destructive) { model.reset() }
        }
    }
}

private struct FiltersRangeSection: View {
    @Bindable var model: FiltersModel

    private static let ranges: [FilterRange] = [.global, .watched, .search]

    var body: some View {
        Section {
            Picker(selection: $model.range) {
                ForEach(Self.ranges) { range in
                    Text(range.localizedName).tag(range)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}
