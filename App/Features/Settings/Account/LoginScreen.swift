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
            LoginWaves()
            VStack(spacing: Tokens.Spacing.large) {
                field(L10n.Localizable.LoginView.Title.username, $model.username, .username)
                field(L10n.Localizable.LoginView.Title.password, $model.password, .password)
                Button { run { await model.login() } } label: {
                    Image(systemName: "chevron.forward").font(.title.weight(.semibold)).frame(width: 64, height: 64)
                        .opacity(model.loginState.isLoading ? 0 : 1)
                        .overlay { if model.loginState.isLoading { ProgressView() } }
                }
                .glassButtonStyle().buttonBorderShape(.circle)
                .disabled(model.isLoginDisabled || model.loginState.isLoading)
                .accessibilityLabel(L10n.Localizable.LoginView.Title.login)
                .padding(.top, Tokens.Spacing.xxLarge)
                if let error = model.loginState.failed, focusedField == nil {
                    failureView(error).padding(.top, Tokens.Spacing.large)
                }
            }
            .frame(maxWidth: 360).padding(.horizontal, Tokens.Spacing.xxLarge * 2)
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
            if model.isWebLoginAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.presentWebLogin() } label: {
                        Label(L10n.Localizable.LoginView.Title.login, systemImage: "globe")
                    }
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

    private func failureView(_ error: AppError) -> some View {
        let title = error == .challenged ? L10n.Localizable.LoginView.Challenge.title : error.headline
        let body = error == .challenged ? L10n.Localizable.LoginView.Challenge.body : error.alertText
        return VStack(spacing: Tokens.Spacing.medium) {
            if let title { Text(title).font(.headline).fontDesign(look.titleDesign).foregroundStyle(look.label) }
            Text(body).font(.subheadline).foregroundStyle(look.secondaryLabel)
            if model.isWebLoginAvailable {
                Button(L10n.Localizable.LoginView.Button.webLogin, systemImage: "globe") { model.presentWebLogin() }
                    .glassButtonStyle().buttonBorderShape(.capsule).padding(.top, Tokens.Spacing.small)
            }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func run(_ work: @escaping () async -> Void) { loginTask?.cancel(); loginTask = Task { await work() } }
}

/// Draws both animated login waves in one 30fps `Canvas` without `.drawingGroup()`.
private struct LoginWaves: View {
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fill = look.fill, fill2 = look.fill2
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let offset = timeline.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 4) * size.width / 4
                Self.drawWave(in: context, size: size, amplitude: 100, offset: -offset, color: fill2)
                Self.drawWave(in: context, size: size, amplitude: 120, offset: offset, color: fill)
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }

    nonisolated private static func drawWave(
        in context: GraphicsContext, size: CGSize, amplitude: CGFloat, offset: CGFloat, color: Color
    ) {
        let midY = size.height / 2
        let path = Path { path in
            path.move(to: CGPoint(x: 0, y: midY))
            path.addCurve(
                to: CGPoint(x: size.width, y: midY),
                control1: CGPoint(x: size.width * 0.4, y: midY + amplitude),
                control2: CGPoint(x: size.width * 0.65, y: midY - amplitude)
            )
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
        }
        for shift in [-size.width, 0, size.width] {
            var shifted = context
            shifted.translateBy(x: offset + shift, y: size.height * 0.3)
            shifted.fill(path, with: .color(color))
        }
    }
}
