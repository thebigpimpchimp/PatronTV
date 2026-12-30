import Foundation
import Observation

/// One sign-in, whether it's typed on the TV or on a phone. Both show the same step.
@MainActor
@Observable
final class SignInFlow {
    enum Step: Equatable {
        case credentials
        /// Patreon wants a code from an email, a text message or an authenticator app.
        case code
        /// Patreon emailed a link to approve this Apple TV.
        case approval
        /// Patreon wants a CAPTCHA, which a TV can't show.
        case humanCheck
    }

    private(set) var step = Step.credentials
    private(set) var isWorking = false
    private(set) var errorMessage: String?
    let notice: String?
    let phone = PhoneLink()

    @ObservationIgnored private var credentials: (email: String, password: String)?
    @ObservationIgnored private var cookies = PatreonCookies(sessionID: "")
    @ObservationIgnored private let onSignedIn: (PatreonAccount) -> Void

    init(notice: String?, onSignedIn: @escaping (PatreonAccount) -> Void) {
        self.notice = notice
        self.onSignedIn = onSignedIn
        phone.onMessage = { [weak self] message in
            await self?.handle(message) ?? PhoneReply(state: "credentials", message: nil)
        }
    }

    func signIn(email: String, password: String) async {
        credentials = (email.trimmingCharacters(in: .whitespacesAndNewlines), password)
        await attempt(code: nil)
    }

    func submit(code: String) async {
        await attempt(code: code.filter { !$0.isWhitespace })
    }

    func retry() async {
        await attempt(code: nil)
    }

    func startOver() {
        credentials = nil
        errorMessage = nil
        step = .credentials
    }

    private func attempt(code: String?) async {
        guard !isWorking, let credentials else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let result = try await PatreonAPI(cookies: cookies)
                .signIn(email: credentials.email, password: credentials.password, code: code)
            cookies = result.cookies
            switch result.outcome {
            case .signedIn(let account):
                finish(account)
            case .needsCode(let detail):
                // The first request for a code isn't an error. A second means the code was wrong.
                errorMessage = code == nil ? nil : detail ?? "That code didn’t work. Try the newest one."
                step = .code
            case .needsApproval:
                errorMessage = step == .approval ? "Patreon is still waiting for you to approve it from the email." : nil
                step = .approval
            case .needsHumanCheck:
                step = .humanCheck
            case .rejected(let detail):
                errorMessage = detail
                if step != .code { step = .credentials }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func finish(_ account: PatreonAccount) {
        credentials = nil
        phone.stopSoon()
        onSignedIn(account)
        isFinished = true
    }

    @ObservationIgnored private var isFinished = false

    private func handle(_ message: PhoneMessage) async -> PhoneReply {
        switch message {
        case .password(let email, let password): await signIn(email: email, password: password)
        case .code(let code): await submit(code: code)
        case .retry: await retry()
        case .session(let sessionID, let deviceID): await adopt(PatreonCookies(sessionID: sessionID, deviceID: deviceID))
        }
        if isFinished { return PhoneReply(state: "done", message: nil) }
        let state = switch step {
        case .credentials: "credentials"
        case .code: "code"
        case .approval: "approve"
        case .humanCheck: "human"
        }
        return PhoneReply(state: state, message: errorMessage)
    }

    /// The phone app signs in on Patreon's own page and hands over the finished session.
    private func adopt(_ cookies: PatreonCookies) async {
        guard !isWorking, !isFinished, cookies.sessionID.count >= 16,
              (cookies.sessionID + (cookies.deviceID ?? "")).allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != ";" })
        else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        if let account = try? await PatreonAPI(cookies: cookies).account() { finish(account) }
    }
}
