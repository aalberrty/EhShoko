import SwiftUI

// MARK: - State Views

struct LoadingStateView: View {
    var title = L10n.Localizable.LoadingView.Title.loading
    @Environment(\.look) private var look

    var body: some View {
        ProgressView { Text(title).foregroundStyle(look.secondaryLabel) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyStateView: View {
    var body: some View {
        ErrorStateView(message: L10n.Localizable.ErrorView.Title.notFound, systemImage: "questionmark.circle.fill")
    }
}

struct ErrorStateView: View {
    var title: String?
    let message: String
    let systemImage: String
    var retryTitle = L10n.Localizable.ErrorView.Button.retry
    var retry: (() -> Void)?

    @Environment(\.look) private var look
    @Environment(\.statusActionForm) private var actionForm

    var body: some View {
        ContentUnavailableView {
            Label {
                if let title {
                    Text(title).fontDesign(look.titleDesign).foregroundStyle(look.label)
                }
            } icon: {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(look.tertiaryLabel)
                    .accessibilityHidden(title == nil)
            }
        } description: {
            Text(message).foregroundStyle(look.secondaryLabel)
        } actions: {
            if let retry {
                let button = Button(retryTitle, action: retry).buttonBorderShape(.capsule)
                switch actionForm {
                case .glass: button.glassButtonStyle()
                case .filled: button.modifier(FilledActionButtonStyle())
                }
            }
        }
    }
}

private struct FilledActionButtonStyle: ViewModifier {
    @Environment(\.onTint) private var onTint
    func body(content: Content) -> some View {
        content.buttonStyle(.borderedProminent).foregroundStyle(onTint)
    }
}

enum StatusActionForm { case glass, filled }

extension EnvironmentValues {
    @Entry var statusActionForm: StatusActionForm = .glass
}

extension View {
    func statusActionForm(_ form: StatusActionForm) -> some View {
        environment(\.statusActionForm, form)
    }

    func lookFormStyle(sectionSpacing: ListSectionSpacing = .default) -> some View {
        modifier(LookFormGround(sectionSpacing: sectionSpacing))
    }

    func lookFormRow(_ text: LookFormRowText = .label) -> some View {
        modifier(LookFormRow(text: text))
    }

    func lookFormHeader() -> some View {
        modifier(LookFormHeader())
    }
}

// MARK: - Look Form Style

enum LookFormRowText {
    case label
    case labelDimmedBySystem
    case control
}

private struct LookFormGround: ViewModifier {
    let sectionSpacing: ListSectionSpacing
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(look.surface)
            .listSectionSpacing(sectionSpacing)
    }
}

private struct LookFormRow: ViewModifier {
    let text: LookFormRowText
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        switch text {
        case .label, .labelDimmedBySystem:
            content
                .foregroundStyle(isEnabled || text == .labelDimmedBySystem ? look.label : look.tertiaryLabel)
                .listRowBackground(look.raised)
                .listRowSeparatorTint(Look.traitSeparator)
        case .control:
            content
                .listRowBackground(look.raised)
                .listRowSeparatorTint(Look.traitSeparator)
        }
    }
}

private struct LookFormHeader: ViewModifier {
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(look.secondaryLabel)
    }
}

// MARK: - LabeledSlider

/// Shared labeled slider row for settings screens (e.g. zoom scale factors).
struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.5
    var format: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(1))) + "x" }

    var body: some View {
        let label = format(value)
        VStack(alignment: .leading) {
            LabeledContent(title) {
                Text(verbatim: label).foregroundStyle(.tint).monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range, step: step) {
                Text(title)
            } minimumValueLabel: {
                Text(verbatim: format(range.lowerBound)).font(.callout.weight(.medium))
            } maximumValueLabel: {
                Text(verbatim: format(range.upperBound)).font(.callout.weight(.medium))
            }
            .accessibilityValue(label)
        }
        .padding(.vertical, Tokens.Spacing.xSmall)
    }
}
