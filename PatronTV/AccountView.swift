import SwiftUI

struct AccountView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingClear = false

    var body: some View {
        VStack(spacing: 44) {
            VStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 130))
                    .symbolRenderingMode(.hierarchical)
                Text(model.accountName ?? "Signed in")
                    .font(.title3)
                    .fontWeight(.bold)
                Text("This Apple TV stays signed in to Patreon, even after you close the app.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 24) {
                Button { isConfirmingClear = true } label: {
                    Text("Clear Watch History").frame(width: 520)
                }
                .disabled(model.history.entries.isEmpty)
                Button(role: .destructive) { isConfirmingSignOut = true } label: {
                    Text("Sign Out").frame(width: 520)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
        .alert("Clear your watch history?", isPresented: $isConfirmingClear) {
            Button("Clear", role: .destructive) { model.history.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every video on this Apple TV will start from the beginning.")
        }
        .alert("Sign out of this Apple TV?", isPresented: $isConfirmingSignOut) {
            Button("Sign Out", role: .destructive) { model.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also clears your watch history here. Your phone and other devices stay signed in.")
        }
    }
}
