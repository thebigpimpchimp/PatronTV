import SwiftUI

struct SettingsView: View {
    let api: PatreonAPI

    @Environment(AppModel.self) private var model
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        QualityView()
                    } label: {
                        LabeledContent("Video Quality", value: model.library.quality.title)
                    }
                } footer: {
                    Text("Automatic uses the best picture your connection can manage. The others set an upper limit.")
                }
                Section {
                    NavigationLink("Choose Creators") { ChooseCreatorsView(api: api) }
                } footer: {
                    Text("Hide creators you don’t want on this TV. Your memberships don’t change.")
                }
                Section {
                    LabeledContent("Signed In As", value: model.accountName ?? "Patreon member")
                    Button("Clear Watch History") { isConfirmingClear = true }
                        .disabled(model.history.entries.isEmpty)
                    Button("Sign Out") { isConfirmingSignOut = true }
                }
            }
            .frame(maxWidth: 1100)
            .padding(.top, 50)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Backdrop() }
        }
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
            Text("This also clears your watch history, Watch Later and hidden creators here. Your other devices stay signed in.")
        }
    }
}

private struct QualityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(VideoQuality.allCases) { quality in
            Button {
                model.library.quality = quality
                dismiss()
            } label: {
                HStack {
                    Text(quality.title)
                    Spacer()
                    if quality == model.library.quality { Image(systemName: "checkmark") }
                }
            }
            .accessibilityAddTraits(quality == model.library.quality ? .isSelected : [])
        }
        .frame(maxWidth: 1100)
        .padding(.top, 50)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
    }
}

private struct ChooseCreatorsView: View {
    let api: PatreonAPI
    @Environment(AppModel.self) private var model
    @State private var creators: [Creator]?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let creators {
                List(creators) { creator in
                    Toggle(creator.name, isOn: Binding(
                        get: { !model.library.isHidden(creatorID: creator.id) },
                        set: { model.library.setHidden(!$0, creatorID: creator.id) }
                    ))
                }
                .frame(maxWidth: 1100)
            } else if let errorMessage {
                Text(errorMessage)
            } else {
                ProgressView()
            }
        }
        .padding(.top, 50)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
        .task {
            do { creators = try await api.creators() } catch { errorMessage = error.localizedDescription }
        }
    }
}
