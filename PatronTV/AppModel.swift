import Foundation
import Observation

/// Who's signed in, what's open and what's been watched. Shared through the environment.
@MainActor
@Observable
final class AppModel {
    private(set) var api: PatreonAPI?
    private(set) var accountName: String?
    private(set) var signIn: SignInFlow?
    /// Set while a creator's search page is showing, so its stack can move clear of the menu label.
    var isSearchingCreator = false
    var openedPost: Post?
    let history = WatchHistory()
    let library = Library()

    init() {
        #if DEBUG
        // For the Simulator: set PATREON_SESSION_ID in the scheme's environment variables.
        if let sessionID = ProcessInfo.processInfo.environment["PATREON_SESSION_ID"], !sessionID.isEmpty {
            SessionStore.save(PatreonCookies(sessionID: sessionID))
        }
        #endif
        if let cookies = SessionStore.load() {
            api = PatreonAPI(cookies: cookies)
        } else {
            startSignIn(notice: nil)
        }
    }

    /// Checks the saved session on launch. Nothing but a clear, repeated "signed out" from Patreon ends it:
    /// being offline, a busy server or a single odd reply never does.
    func refreshAccount() async {
        guard let api else { return }
        for attempt in 1...2 {
            do {
                let account = try await api.account()
                accountName = account.name
                if account.cookies != api.cookies {
                    // Patreon renewed the session, so keep the new one.
                    SessionStore.save(account.cookies)
                }
                return
            } catch PatreonError.signedOut where attempt == 1 {
                try? await Task.sleep(for: .seconds(4))
            } catch PatreonError.signedOut {
                endSession(notice: "Patreon ended your last session. Your place in every video is saved.")
            } catch {
                return
            }
        }
    }

    func signOut() {
        history.clear()
        library.clear()
        endSession(notice: nil)
    }

    private func endSession(notice: String?) {
        SessionStore.delete()
        accountName = nil
        openedPost = nil
        api = nil
        startSignIn(notice: notice)
    }

    private func startSignIn(notice: String?) {
        signIn = SignInFlow(notice: notice) { [weak self] account in
            guard let self else { return }
            SessionStore.save(account.cookies)
            accountName = account.name
            api = PatreonAPI(cookies: account.cookies)
            signIn = nil
        }
    }
}
