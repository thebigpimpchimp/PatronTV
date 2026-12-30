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
                    Text("Automatic follows your connection and can change while you watch. The others stay fixed, at the nearest quality the video has.")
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
            .settingsList()
            .padding(.top, 20)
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
            Text("This also clears your watch history, Watch Later, filters and hidden creators here. Your other devices stay signed in.")
        }
    }
}

private struct QualityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// The player can also set one that isn't usually offered, such as 540p.
    private var choices: [VideoQuality] {
        let current = model.library.quality
        return VideoQuality.choices.contains(current) ? VideoQuality.choices : VideoQuality.choices + [current]
    }

    var body: some View {
        List(choices) { quality in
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
        .settingsList()
        .padding(.top, 20)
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
                .settingsList()
            } else if let errorMessage {
                Text(errorMessage)
            } else {
                ProgressView()
            }
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
        .task {
            do { creators = try await api.creators() } catch { errorMessage = error.localizedDescription }
        }
    }
}

private extension View {
    /// A centred column of rows, with room at the sides because the selected row grows.
    func settingsList() -> some View {
        contentMargins(.horizontal, 40, for: .scrollContent)
            .scrollClipDisabled()
            .frame(maxWidth: 1180)
    }
}
