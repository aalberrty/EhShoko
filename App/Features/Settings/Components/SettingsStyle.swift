import SwiftUI

// Settings on the look's tokens. The sheet is the system's: nothing here sets
// `presentationBackground`, and no row is glass. The form is the shared sheets' form
// (`LookFormStyle.swift`), so Settings, Filters and quick searches look alike.

extension View {
    func settingsFormStyle() -> some View {
        lookFormStyle(sectionSpacing: .compact)
    }

    func settingsSectionHeader() -> some View {
        lookFormHeader()
    }

    /// Unlike the Filters row it leaves the text colour to the control, so a button keeps its
    /// tint or its red; rows that draw their own text take it from the look
    /// (`SettingsRowLabel`).
    func settingsRow() -> some View {
        lookFormRow(.control)
    }

    func settingsFootnote() -> some View {
        modifier(SettingsFootnote())
    }
}

private struct SettingsFootnote: ViewModifier {
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .font(.footnote)
            .foregroundStyle(look.secondaryLabel)
    }
}

/// A monochrome line symbol without a tile, the title, and a description under it.
struct SettingsRowLabel: View {
    enum Role {
        case standard
        /// The tint: an action that leads somewhere new (Sign in).
        case tinted
        case destructive
    }

    let symbol: String
    let title: String
    var description: String?
    var role = Role.standard

    @Environment(\.look) private var look

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(title)
                    .foregroundStyle(titleStyle)
                if let description {
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .padding(.vertical, description == nil ? 0 : Tokens.Spacing.xxSmall)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(titleStyle)
                .accessibilityHidden(true)
        }
    }

    private var titleStyle: AnyShapeStyle {
        switch role {
        case .standard: AnyShapeStyle(look.label)
        case .tinted: AnyShapeStyle(.tint)
        case .destructive: AnyShapeStyle(.red)
        }
    }
}
