import SwiftUI

/// Which posts to show, everywhere except Watch Later. Lengths are in minutes.
struct PostFilter: Codable, Equatable {
    var hidesAudio = false
    var shortest: Int? {
        didSet { if let shortest, let longest, longest <= shortest { self.longest = nil } }
    }
    var longest: Int? {
        didSet { if let shortest, let longest, longest <= shortest { self.shortest = nil } }
    }

    var isOn: Bool { self != PostFilter() }

    /// Patreon doesn't give a length for videos hosted elsewhere, so those always pass the length test.
    func matches(_ post: Post) -> Bool {
        if hidesAudio, post.media == .audio { return false }
        guard let duration = post.duration else { return true }
        if let shortest, duration < Double(shortest * 60) { return false }
        if let longest, duration > Double(longest * 60) { return false }
        return true
    }
}

enum PostOrder: String, CaseIterable, Identifiable {
    case newest, oldest, longest, shortest

    var id: Self { self }

    var title: String {
        switch self {
        case .newest: "Newest First"
        case .oldest: "Oldest First"
        case .longest: "Longest First"
        case .shortest: "Shortest First"
        }
    }
}

struct FilterMenu: View {
    /// Left out where the order can't change.
    var order: Binding<PostOrder>?
    /// Set on a creator's own page.
    var creatorID: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var library = model.library

        Menu {
            if let order {
                Picker("Order", selection: order) {
                    ForEach(PostOrder.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Section("Hide") {
                Toggle("Audio Only", isOn: $library.filter.hidesAudio)
                lengths("Shorter Than", selection: $library.filter.shortest, choices: [5, 10, 20, 30, 60])
                lengths("Longer Than", selection: $library.filter.longest, choices: [20, 30, 60, 120])
            }
            if let creatorID {
                let isHidden = library.isHidden(creatorID: creatorID)
                Button(isHidden ? "Show This Creator" : "Hide This Creator", systemImage: isHidden ? "eye" : "eye.slash") {
                    library.setHidden(!isHidden, creatorID: creatorID)
                }
            }
            if library.filter.isOn {
                Button("Clear Filters", systemImage: "xmark") { library.filter = PostFilter() }
            }
        } label: {
            Label(
                order == nil ? "Filter" : "Sort and Filter",
                systemImage: library.filter.isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
            )
        }
    }

    private func lengths(_ title: String, selection: Binding<Int?>, choices: [Int]) -> some View {
        Menu(selection.wrappedValue.map { "\(title) \(Self.name($0))" } ?? "\(title)…") {
            Picker(title, selection: selection) {
                Text("Off").tag(Int?.none)
                ForEach(choices, id: \.self) { Text(Self.name($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline)
        }
    }

    private static func name(_ minutes: Int) -> String {
        switch minutes {
        case 60: "1 Hour"
        case 120: "2 Hours"
        default: "\(minutes) Minutes"
        }
    }
}

/// Shown when there are posts, but the filters hide them all.
struct NothingMatchesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.library.filter.isOn {
            StatusView(
                title: "Everything Is Hidden",
                symbol: "line.3.horizontal.decrease.circle",
                message: "Your filters leave nothing to show here.",
                actionTitle: "Clear Filters"
            ) { model.library.filter = PostFilter() }
        } else {
            StatusView(title: "Everything Is Hidden", symbol: "eye.slash", message: "Choose which creators to show in Settings.")
        }
    }
}
