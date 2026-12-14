import Observation
import os

/// The device's plan and limits from `GET /v1/me`, shared by every tab.
@MainActor @Observable
final class Account {
    private(set) var me: MeDTO?

    private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "account")

    var isPlus: Bool { me?.plan == "PLUS" }

    func refresh() async {
        do {
            me = try await APIClient.shared.me()
        } catch {
            Account.log.error("couldn't load plan: \(error.localizedDescription, privacy: .public)")
        }
    }

    func update(_ me: MeDTO) {
        self.me = me
    }

    /// Kids live only on the phone, so this limit can't be checked by the server.
    func canAddKid(currentCount: Int) -> Bool {
        guard let me else { return true }
        return currentCount < me.maxKids
    }
}
