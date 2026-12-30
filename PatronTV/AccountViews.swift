import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var entry = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            Text("Connect your Patreon account")
                .font(.title2)
                .bold()

            if let notice = model.signInNotice {
                Text(notice)
            }

            VStack(alignment: .leading, spacing: 20) {
                step(1, "On your computer, sign in at patreon.com.")
                step(2, "Open the browser’s developer tools and find Cookies, under Application or Storage. Copy the value of session_id.")
                step(3, "Select the field below, then paste using the keyboard prompt that appears on your iPhone.")
            }
            .foregroundStyle(.secondary)

            SecureField("session_id", text: $entry)
                .onSubmit(connect)

            HStack(spacing: 30) {
                Button("Connect", action: connect)
                    .disabled(entry.isEmpty || isConnecting)
                if isConnecting { ProgressView() }
            }

            if let errorMessage {
                Text(errorMessage)
            }
        }
        .frame(maxWidth: 1100, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text("\(number)").bold().monospacedDigit()
            Text(text)
        }
    }

    private func connect() {
        guard !entry.isEmpty, !isConnecting else { return }
        isConnecting = true
        errorMessage = nil
        Task {
            do {
                try await model.signIn(with: entry)
            } catch {
                errorMessage = error.localizedDescription
            }
            isConnecting = false
        }
    }
}

struct AccountView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingSignOut = false

    var body: some View {
        VStack(spacing: 40) {
            Text(model.accountName.map { "Signed in as \($0)" } ?? "Signed in")
                .font(.title3)
                .bold()
            Button("Sign out", role: .destructive) { isConfirmingSignOut = true }
            Text("Signing out removes your session and watch history from this Apple TV. Your browser stays signed in.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 800)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog("Sign out of this Apple TV?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { model.signOut() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
