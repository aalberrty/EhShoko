import EhModels
import SwiftUI

/// A sheet over a gallery page, at the medium height first: its rows once there are any, and
/// until then what went wrong or a spinner.
struct RowsSheet<Rows: View, Failure: View>: View {
    let title: String
    let hasCloseButton: Bool
    let hasRows: Bool
    let error: AppError?
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let failure: (AppError) -> Failure

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if hasRows {
                    rows()
                } else if let error {
                    failure(error)
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hasCloseButton {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// What went wrong, for Shelf's and Ledger's sheets. Its button is filled, as a sheet below
/// full height is glass.
struct SheetFailure: View {
    let error: AppError
    let retry: () -> Void

    var body: some View {
        ErrorStateView(error: error, retry: retry)
            .statusActionForm(.filled)
    }
}
