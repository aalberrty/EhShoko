import EhFeatures
import EhModels
import SwiftUI

private typealias SettingStrings = L10n.Localizable.EhSettingView

struct EhProfileSection: View, Equatable {
    @Bindable var model: EhSettingModel
    let profiles: [EhProfile]
    let canCreate: Bool
    let perform: (@escaping () async -> Void) -> Void
    @FocusState private var isNameFocused: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.profiles == rhs.profiles && lhs.canCreate == rhs.canCreate
    }

    var body: some View {
        Section {
            if let selected = model.selectedProfile {
                Picker(SettingStrings.Title.selectedProfile, selection: Binding(
                    get: { selected.value }, set: { val in perform { await model.selectProfile(val) } }
                )) { ForEach(profiles) { Text($0.name).tag($0.value) } }.pickerStyle(.menu)
                if !selected.isDefault {
                    Button(SettingStrings.Button.setAsDefault) { perform { await model.setSelectedProfileAsDefault() } }
                    Button(SettingStrings.Button.deleteProfile, role: .destructive) {
                        model.isConfirmingDeletion = true
                    }
                    .confirmationDialog(
                        L10n.Localizable.ConfirmationDialog.Title.delete,
                        isPresented: $model.isConfirmingDeletion, titleVisibility: .visible
                    ) {
                        Button(L10n.Localizable.ConfirmationDialog.Button.delete, role: .destructive) {
                            perform { await model.deleteSelectedProfile() }
                        }
                    }
                }
            }
        } header: { Text(SettingStrings.Section.Title.profileSettings).settingsSectionHeader() }
        Section {
            let trimmed = model.editingProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
            TextField(text: $model.editingProfileName) { Text(SettingStrings.Title.selectedProfile) }
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($isNameFocused)
            if let selected = model.selectedProfile {
                Button(SettingStrings.Button.rename) {
                    isNameFocused = false
                    perform { await model.renameSelectedProfile() }
                }
                .disabled(trimmed.isEmpty || trimmed == selected.name)
            }
            if canCreate {
                Button(SettingStrings.Button.createNew) {
                    isNameFocused = false
                    perform { await model.createProfile() }
                }
                .disabled(trimmed.isEmpty)
            }
        }
    }
}

/// Validates and uppercases `R/G/B/Y` star colors (max 5 chars) alongside a live 5-star preview.
struct EhRatingsColorRow: View {
    let model: EhSettingModel
    let current: String
    let width: CGFloat

    var body: some View {
        let prompt = SettingStrings.Promt.ratingsColor
        let sanitized = Binding<String>(
            get: { model.setting?.ratingsColor ?? current },
            set: {
                let clean = String($0.uppercased().filter { "RGBY".contains($0) }.prefix(5))
                if model.setting?.ratingsColor != clean { model.setting?.ratingsColor = clean }
            }
        )
        let letters = Array(current.isEmpty ? "RRGGB" : current.uppercased())
        LabeledContent(SettingStrings.Title.ratingsColor) {
            HStack(spacing: Tokens.Spacing.small) {
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { idx in
                        let char: Character? = letters.indices.contains(idx) ? letters[idx] : nil
                        Image(systemName: char == nil ? "star" : "star.fill")
                            .font(.caption)
                            .foregroundStyle(char.map(Self.starColor(for:)) ?? .secondary)
                    }
                }
                .accessibilityHidden(true)
                TextField(prompt, text: sanitized, prompt: Text(prompt))
                    .keyboardType(.asciiCapable).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Tokens.Spacing.xSmall).padding(.vertical, Tokens.Spacing.xxSmall)
                    .background(.fill.tertiary, in: .rect(cornerRadius: Tokens.Radius.field, style: .continuous))
                    .frame(width: width)
            }
        }
    }

    private static func starColor(for letter: Character) -> Color {
        switch letter {
        case "R": .red
        case "G": .green
        case "B": .blue
        case "Y": .yellow
        default: .secondary
        }
    }
}

/// Holds a local draft while dragging and commits once on editing end to avoid 60Hz form rebuilds.
struct EhSliderRow: View {
    let title: String
    let value: Float
    let range: ClosedRange<Float>
    var unit = ""
    let commit: (Float) -> Void
    @State private var draft: Float
    @State private var isEditing = false

    init(
        title: String, value: Float, range: ClosedRange<Float>,
        unit: String = "", commit: @escaping (Float) -> Void
    ) {
        self.title = title; self.value = value; self.range = range; self.unit = unit; self.commit = commit
        _draft = State(initialValue: min(max(value, range.lowerBound), range.upperBound))
    }

    var body: some View {
        let shown = isEditing ? draft : clamped(value)
        let binding = Binding<Float>(
            get: { shown },
            set: { let next = clamped($0.rounded()); draft = next; if !isEditing { commit(next) } }
        )
        LabeledContent(title) { Text(verbatim: fmt(shown)).monospacedDigit().foregroundStyle(.tint) }
        Slider(value: binding, in: range) { Text(title) } minimumValueLabel: {
            Text(verbatim: fmt(range.lowerBound)).font(.callout.weight(.medium))
        } maximumValueLabel: {
            Text(verbatim: fmt(range.upperBound)).font(.callout.weight(.medium))
        } onEditingChanged: { editing in
            if editing { draft = clamped(value); isEditing = true } else {
                isEditing = false
                let finalValue = clamped(draft.rounded())
                if finalValue != value { commit(finalValue) }
            }
        }
        .accessibilityValue(Text(verbatim: fmt(shown)))
        .onChange(of: value) { _, newValue in if !isEditing { draft = clamped(newValue) } }
    }

    private func clamped(_ raw: Float) -> Float { min(max(raw, range.lowerBound), range.upperBound) }
    private func fmt(_ num: Float) -> String { String(Int(num)) + unit }
}
