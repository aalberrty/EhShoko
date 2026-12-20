import EhFeatures
import EhModels
import SwiftUI

struct SettingsScreen: View {
    private typealias RouteTitle = L10n.Localizable.Enum.SettingStateRoute.Value

    var body: some View {
        List {
            SettingsAccountSection()
            ExperienceSection()
            Section {
                row(.general, "gearshape", RouteTitle.general)
                row(.reading, "book", RouteTitle.reading)
                row(.pageTranslation, "translate", L10n.Localizable.Settings.translation)
                if LaboratorySettingsScreen.hasContent {
                    row(.laboratory, "flask", RouteTitle.laboratory)
                }
                row(.about, "info.circle", RouteTitle.about, Bundle.main.appVersionString)
            }
            .settingsRow()
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.SettingView.Title.setting)
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .presentationSizing(.form)
    }

    private func row(
        _ route: SettingsRoute, _ symbol: String, _ title: String, _ description: String? = nil
    ) -> some View {
        NavigationLink(value: Route.settings(route)) {
            SettingsRowLabel(symbol: symbol, title: title, description: description)
        }
    }
}

struct SettingsDestination: View {
    let route: SettingsRoute

    var body: some View {
        switch route {
        case .account: AccountSettingScreen()
        case .login: LoginScreen()
        case .ehSetting: EhSettingScreen()
        case .general: GeneralSettingsScreen()
        case .design: DesignScreen()
        case .designPart(let part): DesignOptionsScreen(part: part)
        case .designSetup(let start): DesignSetupScreen(startingPoint: start)
        case .reading: ReadingSettingsScreen()
        case .pageTranslation: PageTranslationSettingsScreen()
        case .pageTranslationChild(let route): PageTranslationChildScreen(route: route)
        case .laboratory: LaboratorySettingsScreen()
        case .logs: LogsScreen()
        case .log(let file): LogDetailScreen(file: file)
        case .about: AboutScreen()
        }
    }
}

extension View {
    func settingsFormStyle() -> some View { lookFormStyle(sectionSpacing: .compact) }
    func settingsSectionHeader() -> some View { lookFormHeader() }
    func settingsRow() -> some View { lookFormRow(.control) }
    func settingsFootnote() -> some View { modifier(SettingsFootnote()) }
}

private struct SettingsFootnote: ViewModifier {
    @Environment(\.look) private var look
    func body(content: Content) -> some View { content.font(.footnote).foregroundStyle(look.secondaryLabel) }
}

struct SettingsRowLabel: View {
    enum Role { case standard, tinted, destructive }

    let symbol: String
    let title: String
    var description: String?
    var role = Role.standard
    @Environment(\.look) private var look

    var body: some View {
        let style: AnyShapeStyle = switch role {
        case .standard: AnyShapeStyle(look.label)
        case .tinted: AnyShapeStyle(.tint)
        case .destructive: AnyShapeStyle(.red)
        }
        Label {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(title).foregroundStyle(style)
                if let description { Text(description).font(.footnote).foregroundStyle(look.secondaryLabel) }
            }
            .padding(.vertical, description == nil ? 0 : Tokens.Spacing.xxSmall)
        } icon: {
            Image(systemName: symbol).foregroundStyle(style).accessibilityHidden(true)
        }
    }
}

extension Bundle {
    var appVersionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = infoDictionary?["CFBundleVersion"] as? String ?? ""
        return L10n.Localizable.Settings.Row.About.desc(version, build)
    }
}
