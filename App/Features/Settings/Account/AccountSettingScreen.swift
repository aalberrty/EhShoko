import EhCore
import EhFeatures
import EhModels
import SwiftUI

struct AccountSettingScreen: View {
    @State private var model = AccountSettingModel()
    @State private var hud: HUDConfiguration?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            CookieSection(model: model, host: .ehentai, cookies: $model.ehCookies)
            CookieSection(model: model, host: .exhentai, cookies: $model.exCookies)
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.Account.cookies)
        .hud($hud)
        .sensoryFeedback(.success, trigger: model.copyCount)
        .onChange(of: model.copyCount) { hud = .copiedToClipboard }
        .onChange(of: model.cookieRevision, initial: true) { model.syncCookies() }
        // Back, closing the sheet or backgrounding with a field focused may not end its editing.
        .onDisappear { model.commitPendingEdits() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.commitPendingEdits() }
        }
    }
}
