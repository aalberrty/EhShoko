import EhFeatures
import EhModels
import SwiftUI

/// Saved search keywords, presented as a sheet, on the look's
/// tokens: its surface as the ground, its raised colour for the rows, the words in its face for
/// search syntax. The sheet is the system's: no `presentationBackground`, no glass in the rows.
///
/// Tapping a word calls `onSelect` with its content; the caller closes the sheet.
struct QuickSearchSheet: View {
    let onSelect: (String) -> Void

    @State private var model = QuickSearchModel()
    @State private var saveCount = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QuickSearchList(model: model, onSelect: onSelect)
                .navigationTitle(L10n.Localizable.QuickSearchView.Title.quickSearch)
                .toolbar { toolbar }
                .navigationDestination(item: $model.editor) { editor in
                    QuickSearchWordForm(model: model, editor: editor) { saveCount += 1 }
                }
        }
        .task { await model.observe() }
        .onChange(of: model.words.isEmpty) { _, isEmpty in
            if isEmpty, model.isEditing { model.isEditing = false }
        }
        .sensoryFeedback(.selection, trigger: model.isEditing)
        .sensoryFeedback(.success, trigger: saveCount)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            SheetCloseButton { dismiss() }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button(L10n.Localizable.QuickSearchView.Title.newWord, systemImage: "plus", action: model.startAdding)
            // The symbol carries the system's localized "Edit" label for VoiceOver.
            Button(action: model.toggleEditing) {
                Image(systemName: "pencil.circle")
                    .symbolVariant(model.isEditing ? .fill : .none)
            }
            .disabled(model.words.isEmpty)
            .accessibilityAddTraits(model.isEditing ? .isSelected : [])
        }
    }
}

private struct QuickSearchList: View {
    @Bindable var model: QuickSearchModel
    let onSelect: (String) -> Void

    @State private var deleteCount = 0
    @Environment(\.look) private var look

    var body: some View {
        List {
            ForEach(model.words) { word in
                Button {
                    if model.isEditing {
                        model.startEditing(word)
                    } else {
                        onSelect(word.content)
                    }
                } label: {
                    QuickSearchWordRow(word: word, isEditing: model.isEditing)
                }
                .tint(look.label)
                .lookFormRow()
                .swipeActions(edge: .trailing) {
                    Button(L10n.Localizable.ConfirmationDialog.Button.delete, systemImage: "trash") {
                        model.requestDeletion(of: word)
                    }
                    .tint(.red)
                    Button(L10n.Localizable.QuickSearchView.Title.editWord, systemImage: "square.and.pencil") {
                        model.startEditing(word)
                    }
                }
            }
            .onDelete { offsets in
                deleteCount += 1
                Task { await model.delete(atOffsets: offsets) }
            }
            .onMove { source, destination in
                Task { await model.move(fromOffsets: source, toOffset: destination) }
            }
        }
        .lookFormStyle()
        .overlay {
            if model.words.isEmpty {
                if model.isLoading {
                    LoadingStateView()
                } else {
                    EmptyStateView(
                        title: L10n.Localizable.QuickSearchView.Empty.title,
                        message: L10n.Localizable.QuickSearchView.Empty.body,
                        systemImage: "bookmark",
                        actionTitle: L10n.Localizable.QuickSearchView.Empty.action
                    ) {
                        model.startAdding()
                    }
                }
            }
        }
        .environment(\.editMode, editMode)
        .animation(.default, value: model.words)
        .animation(.default, value: model.isEditing)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: deleteCount)
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.delete,
            isPresented: isConfirmingDeletion,
            titleVisibility: .visible,
            presenting: model.pendingDeletion
        ) { _ in
            Button(L10n.Localizable.ConfirmationDialog.Button.delete, role: .destructive) {
                deleteCount += 1
                Task { await model.confirmDeletion() }
            }
        }
    }

    private var editMode: Binding<EditMode> {
        Binding(
            get: { model.isEditing ? .active : .inactive },
            set: { model.isEditing = $0.isEditing }
        )
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { model.pendingDeletion != nil },
            set: { if !$0 { model.pendingDeletion = nil } }
        )
    }
}

private struct QuickSearchWordRow: View {
    let word: QuickSearchWord
    let isEditing: Bool

    @Environment(\.look) private var look

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                if !word.name.isEmpty {
                    Text(word.name)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                        .lineLimit(1)
                }
                Text(word.content)
                    .font(.title3.weight(.medium))
                    .lookSyntaxDesign()
                    .foregroundStyle(look.label)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: isEditing ? "pencil" : "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isEditing ? AnyShapeStyle(.tint) : AnyShapeStyle(look.tertiaryLabel))
                .accessibilityHidden(true)
        }
        .padding(.vertical, Tokens.Spacing.xSmall)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The form that adds or edits a word, pushed inside the sheet.
private struct QuickSearchWordForm: View {
    private enum Field { case name, content }

    @Bindable var model: QuickSearchModel
    let editor: QuickSearchEditor
    let onSaved: () -> Void

    @FocusState private var focusedField: Field?
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                TextField(L10n.Localizable.QuickSearchView.Placeholder.optional, text: $model.draft.name)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .name)
                    .onSubmit { focusedField = .content }
                    .lookFormRow()
            } header: {
                Text(L10n.Localizable.QuickSearchView.Title.name)
                    .lookFormHeader()
            }
            Section {
                TextEditor(text: $model.draft.content)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .lookSyntaxDesign()
                    // The row's raised colour shows through, as behind the name field.
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .content)
                    .frame(minHeight: 88)
                    .lookFormRow()
            } header: {
                Text(L10n.Localizable.QuickSearchView.Title.content)
                    .lookFormHeader()
            }
        }
        .lookFormStyle()
        .navigationTitle(title)
        .onAppear { focusedField = .name }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                SheetConfirmButton {
                    guard !isSaving else { return }
                    isSaving = true
                    onSaved()
                    Task {
                        await model.saveDraft()
                        isSaving = false
                    }
                }
                .disabled(!model.canSaveDraft || isSaving)
            }
        }
    }

    private var title: String {
        switch editor {
        case .newWord: L10n.Localizable.QuickSearchView.Title.newWord
        case .editWord: L10n.Localizable.QuickSearchView.Title.editWord
        }
    }
}
