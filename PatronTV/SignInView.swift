import SwiftUI

/// Sign in with the remote on the left, or with a phone on the right.
struct SignInView: View {
    let flow: SignInFlow

    @Environment(\.scenePhase) private var scenePhase
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""

    var body: some View {
        HStack(spacing: 120) {
            VStack(alignment: .leading, spacing: 32) {
                switch flow.step {
                case .credentials: credentials
                case .code: codeEntry
                case .approval: approval
                case .humanCheck: humanCheck
                }
            }
            .frame(width: 800, alignment: .leading)
            .focusSection()

            phonePanel
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
        .onAppear { flow.phone.start() }
        .onDisappear { flow.phone.stopSoon() }
        .onChange(of: scenePhase) { _, phase in
            // tvOS closes network connections while the app is in the background.
            if phase == .active { flow.phone.start() }
        }
    }

    // MARK: - On the TV

    @ViewBuilder
    private var credentials: some View {
        heading("Sign In to Patreon", flow.notice)
        VStack(spacing: 24) {
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .textContentType(.password)
        }
        problem
        action("Sign In", isEnabled: !email.isEmpty && !password.isEmpty) {
            await flow.signIn(email: email, password: password)
        }
        Text("Your password goes straight to Patreon and is never saved.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var codeEntry: some View {
        heading("Enter Your Code", "Patreon wants to check it’s you. The code is in your email, a text message or your authenticator app.")
        TextField("Code", text: $code)
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
        problem
        action("Continue", isEnabled: !code.isEmpty) {
            await flow.submit(code: code)
            code = ""
        }
    }

    @ViewBuilder
    private var approval: some View {
        heading("Check Your Email", "Patreon doesn’t recognise this Apple TV yet, so it has emailed you. Approve the sign-in from that email, then continue here.")
        problem
        action("Continue", isEnabled: true) { await flow.retry() }
    }

    @ViewBuilder
    private var humanCheck: some View {
        heading("Patreon Wants to Check You’re Human", "Apple TV can’t show that check. Scan the code and choose “Use the phone app” to finish on your phone.")
        action("Try Again", isEnabled: true) { await flow.retry() }
    }

    private func heading(_ title: String, _ message: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2).fontWeight(.bold)
            if let message {
                Text(message).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var problem: some View {
        if let message = flow.errorMessage {
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.orange)
        }
    }

    private func action(_ title: String, isEnabled: Bool, perform: @escaping () async -> Void) -> some View {
        HStack(spacing: 28) {
            Button(title) { Task { await perform() } }
                .disabled(!isEnabled || flow.isWorking)
            if flow.step != .credentials {
                Button("Back") {
                    password = ""
                    flow.startOver()
                }
                .disabled(flow.isWorking)
            }
            if flow.isWorking { ProgressView() }
        }
    }

    // MARK: - On a phone

    private var phonePanel: some View {
        VStack(spacing: 26) {
            Text("Or Use Your Phone").font(.headline)
            if let url = flow.phone.url {
                QRCode(url: url).frame(width: 380, height: 380)
                Text("Scan with your camera. Your phone needs to be on the same Wi-Fi as this TV.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 110))
                    .foregroundStyle(.secondary)
                    .frame(width: 380, height: 380)
                Text("Connect this Apple TV to your network to sign in from your phone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: 460)
        .padding(48)
        .glassPanel()
    }
}
