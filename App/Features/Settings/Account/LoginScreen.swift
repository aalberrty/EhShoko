import EhFeatures
import EhModels
import SwiftUI

struct LoginScreen: View {
    @State private var model = LoginModel()
    @State private var loginTask: Task<Void, Never>?
    @FocusState private var focusedField: LoginModel.Field?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    var body: some View {
        ZStack {
            look.surface.ignoresSafeArea()
            LoginWaves(isCovered: model.webLoginURL != nil)
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: Tokens.Spacing.large) {
                        field(L10n.Localizable.LoginView.Title.username, $model.username, .username)
                        field(L10n.Localizable.LoginView.Title.password, $model.password, .password)
                        Button { run { await model.login() } } label: {
                            Image(systemName: "chevron.forward").font(.title.weight(.semibold))
                                .frame(width: 64, height: 64)
                                .opacity(model.loginState.isLoading ? 0 : 1)
                                .overlay { if model.loginState.isLoading { ProgressView() } }
                        }
                        .glassButtonStyle().buttonBorderShape(.circle)
                        .disabled(model.isLoginDisabled || model.loginState.isLoading)
                        .accessibilityLabel(L10n.Localizable.LoginView.Title.login)
                        .padding(.top, Tokens.Spacing.large)
                        if let error = model.loginState.failed, focusedField == nil {
                            failureView(error).padding(.top, Tokens.Spacing.small)
                        }
                        alternativeSignInButtons
                    }
                    .frame(maxWidth: 360)
                    .padding(.horizontal, Tokens.Spacing.xLarge)
                    .padding(.vertical, Tokens.Spacing.xLarge)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onSubmit { run { await model.submit() } }
        .onChange(of: model.focusedField) { _, val in focusedField = val }
        .onChange(of: focusedField) { _, val in model.focusedField = val }
        .onChange(of: model.didLogin) { _, didLogin in if didLogin { dismiss() } }
        .onDisappear { loginTask?.cancel() }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.attemptCount)
        .sensoryFeedback(.success, trigger: model.didLogin) { _, didLogin in didLogin }
        .sensoryFeedback(trigger: model.loginState) { _, state in state.failed == nil ? nil : .error }
        .sensoryFeedback(.impact(weight: .light), trigger: model.webLoginURL) { _, new in new != nil }
        .animation(.default, value: model.loginState)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.presentWebLogin() } label: {
                    Label(L10n.Localizable.LoginView.Button.webLogin, systemImage: "globe")
                }
            }
        }
        .sheet(isPresented: Binding(get: { model.webLoginURL != nil }, set: { if !$0 { model.webLoginURL = nil } })) {
            if let url = model.webLoginURL { AccountWebView(url: url) { model.webLoginDidFinish(cookies: $0) } }
        }
        .navigationTitle(L10n.Localizable.LoginView.Title.login)
    }

    private func field(_ title: String, _ text: Binding<String>, _ kind: LoginModel.Field) -> some View {
        let isPassword = kind == .password
        return VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            Text(title).font(.caption).foregroundStyle(look.secondaryLabel).accessibilityHidden(true)
            Group {
                if isPassword { SecureField(title, text: text, prompt: Text(verbatim: "")) } else {
                    TextField(title, text: text, prompt: Text(verbatim: ""))
                }
            }
            .focused($focusedField, equals: kind)
            .textContentType(isPassword ? .password : .username)
            .keyboardType(isPassword ? .asciiCapable : .default)
            .submitLabel(isPassword ? .done : .next)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .foregroundStyle(look.label).padding(Tokens.Spacing.medium)
            .background(look.raised, in: .rect(cornerRadius: Tokens.Radius.field))
            .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.field).strokeBorder(look.separator, lineWidth: 1) }
        }
    }

    private var alternativeSignInButtons: some View {
        let isFailed = model.loginState.failed != nil && focusedField == nil
        return VStack(spacing: Tokens.Spacing.medium) {
            if isFailed {
                Button(L10n.Localizable.LoginView.Button.webLogin, systemImage: "globe") { model.presentWebLogin() }
                    .glassButtonStyle().buttonBorderShape(.capsule)
            } else {
                Button(L10n.Localizable.LoginView.Button.webLogin, systemImage: "globe") { model.presentWebLogin() }
                    .font(.subheadline.weight(.medium))
            }
            NavigationLink(value: Route.settings(.account)) {
                Label(L10n.Localizable.LoginView.Button.useCookies, systemImage: "key")
                    .font(.subheadline)
            }
            .foregroundStyle(look.secondaryLabel)
        }
        .padding(.top, Tokens.Spacing.small)
    }

    private func failureView(_ error: AppError) -> some View {
        let title = error == .challenged ? L10n.Localizable.LoginView.Challenge.title : error.headline
        let body = error == .challenged ? L10n.Localizable.LoginView.Challenge.body : error.alertText
        return VStack(spacing: Tokens.Spacing.small) {
            if let title { Text(title).font(.headline).fontDesign(look.titleDesign).foregroundStyle(look.label) }
            Text(body).font(.subheadline).foregroundStyle(look.secondaryLabel)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func run(_ work: @escaping () async -> Void) { loginTask?.cancel(); loginTask = Task { await work() } }
}

/// Draws both animated login waves as two continuous fills in one 30fps `Canvas` without `.drawingGroup()`.
private struct LoginWaves: View {
    let isCovered: Bool
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let fill = look.fill, fill2 = look.fill2
        let isPaused = reduceMotion || isLowPowerMode || isCovered || scenePhase != .active
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isPaused)) { timeline in
            Canvas { context, size in
                let offset = timeline.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 4) * size.width / 4
                Self.drawWave(in: context, size: size, amplitude: 100, offset: -offset, color: fill2)
                Self.drawWave(in: context, size: size, amplitude: 120, offset: offset, color: fill)
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
        .task {
            let changes = NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange)
            for await enabled in changes.map({ _ in ProcessInfo.processInfo.isLowPowerModeEnabled }) {
                isLowPowerMode = enabled
            }
        }
    }

    nonisolated private static func drawWave(
        in context: GraphicsContext, size: CGSize, amplitude: CGFloat, offset: CGFloat, color: Color
    ) {
        let width = size.width
        guard width > 0, size.height > 0 else { return }
        // Start in (-width, 0] so two joined periods cover [0, width] continuously with no tile seam.
        var startX = offset.truncatingRemainder(dividingBy: width)
        if startX > 0 { startX -= width }
        let midY = size.height * 0.8
        let bottomY = max(size.height, midY + abs(amplitude))
        let path = Path { path in
            path.move(to: CGPoint(x: startX, y: midY))
            for period in 0..<2 {
                let x = startX + CGFloat(period) * width
                path.addCurve(
                    to: CGPoint(x: x + width, y: midY),
                    control1: CGPoint(x: x + width * 0.4, y: midY + amplitude),
                    control2: CGPoint(x: x + width * 0.65, y: midY - amplitude)
                )
            }
            path.addLine(to: CGPoint(x: startX + width * 2, y: bottomY))
            path.addLine(to: CGPoint(x: startX, y: bottomY))
            path.closeSubpath()
        }
        context.fill(path, with: .color(color))
    }
}
