import EhFeatures
import EhModels
import SwiftUI

/// This view reads `model.setting` and hands each section only the values it shows. Sections
/// are `Equatable`, so an edit re-renders the section that changed and leaves the others.
struct EhSettingForm: View {
    let model: EhSettingModel
    let perform: (@escaping () async -> Void) -> Void

    var body: some View {
        if let setting = model.setting {
            Form {
                SiteAccountSection()
                Group {
                    EhSettingSections(model: model, setting: setting, perform: perform)
                }
                .settingsRow()
            }
            .settingsFormStyle()
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

/// Equal whenever the model is the same, so a section's equality depends only on the values it
/// shows.
struct EhSettingEditor: Equatable {
    let model: EhSettingModel

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model
    }

    /// Shows `value` (the section's copy) and writes to `keyPath`.
    func binding<Value>(_ keyPath: WritableKeyPath<EhSetting, Value>, _ value: Value) -> Binding<Value> {
        Binding(get: { value }, set: { model.setting?[keyPath: keyPath] = $0 })
    }

    /// `nil` when the page omits the option, which only some accounts have.
    func binding<Value>(_ keyPath: WritableKeyPath<EhSetting, Value?>, _ value: Value?) -> Binding<Value>? {
        value.map { value in
            Binding(get: { value }, set: { model.setting?[keyPath: keyPath] = $0 })
        }
    }
}

// MARK: Shared rows

struct EhSettingSection<Content: View>: View {
    let title: String
    var description: String?
    @ViewBuilder let content: Content

    var body: some View {
        Section {
            content
        } header: {
            Text(title).settingsSectionHeader()
        } footer: {
            if let description {
                Text(LocalizedStringKey(description)).settingsFootnote()
            }
        }
    }
}

/// The section of one setting. Everything in it but `value` is fixed, so it is drawn again only
/// when that changes.
struct SingleSettingSection<Value: Equatable, Control: View>: View, Equatable {
    let editor: EhSettingEditor
    let keyPath: WritableKeyPath<EhSetting, Value>
    let value: Value
    let title: String
    var description: String?
    @ViewBuilder let control: (Binding<Value>) -> Control

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.editor == rhs.editor && lhs.value == rhs.value
    }

    var body: some View {
        EhSettingSection(title: title, description: description) {
            control(editor.binding(keyPath, value))
        }
    }
}

struct OptionPicker<Value: Hashable>: View {
    let title: String
    let selection: Binding<Value>
    let options: [Value]
    let name: (Value) -> String

    /// `options` is left out where every case is offered.
    init(title: String, selection: Binding<Value>, options: [Value]? = nil, name: @escaping (Value) -> String)
    where Value: CaseIterable {
        self.title = title
        self.selection = selection
        self.options = options ?? Array(Value.allCases)
        self.name = name
    }

    var body: some View {
        Picker(title, selection: selection) {
            ForEach(options, id: \.self) { option in
                Text(name(option)).tag(option)
            }
        }
        .pickerStyle(.menu)
    }
}

struct ValueSlider: View {
    let title: String
    let value: Binding<Float>
    let range: ClosedRange<Float>
    var unit = ""

    var body: some View {
        LabeledContent(title) {
            Text(verbatim: format(value.wrappedValue))
                .monospacedDigit()
                .foregroundStyle(.tint)
        }
        // Continuous, rounded in the binding: on iOS 26 a stepped slider draws a tick for every
        // step, and these ranges have up to 65,536 of them, which never finishes laying out.
        Slider(value: wholeNumber, in: range) {
            Text(title)
        } minimumValueLabel: {
            Text(verbatim: format(range.lowerBound)).font(.callout.weight(.medium))
        } maximumValueLabel: {
            Text(verbatim: format(range.upperBound)).font(.callout.weight(.medium))
        }
        .accessibilityValue(Text(verbatim: format(value.wrappedValue)))
    }

    private var wholeNumber: Binding<Float> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() })
    }

    private func format(_ number: Float) -> String {
        String(Int(number)) + unit
    }
}
