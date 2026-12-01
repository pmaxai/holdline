import Foundation
import GameKit
import UIKit
import UserNotifications
import HoldlineCore

/// Local notifications only; there is no server.
@MainActor
final class NotificationService {
    private let center = UNUserNotificationCenter.current()
    private let researchPrefix = "research."
    private let offlineID = "offline.full"
    private let missionsID = "missions.daily"

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuilds every pending reminder from the current save. Called when the
    /// app goes to the background, and after research starts or is sped up.
    func reschedule(meta: MetaGame, now: Date) {
        center.removePendingNotificationRequests(withIdentifiers: pendingIDs(meta))
        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix("research.") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: stale)
        }
        for job in meta.save.researchJobs {
            let seconds = meta.secondsLeft(job, now: now)
            guard seconds > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Research finished")
            content.body = String(localized: "\(String(localized: job.kind.name)) is ready. Start the next project.")
            content.sound = .default
            add(id: researchPrefix + job.kind.rawValue, content: content, after: seconds)
        }

        let pending = meta.pendingOffline(now: now)
        let untilFull = pending.capSeconds - pending.seconds
        if meta.offlineScrapPerMinute > 0, untilFull > 60 {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Offline patrol is full")
            content.body = String(localized: "Your army has collected all the Essence it can carry. Come back to claim it.")
            content.sound = .default
            add(id: offlineID, content: content, after: untilFull)
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [offlineID])
        }

        if meta.save.settings.dailyReminder {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "New daily missions")
            content.body = String(localized: "Three new missions are waiting, with gems to earn.")
            var components = DateComponents()
            components.hour = 10
            components.minute = 0
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            center.add(UNNotificationRequest(identifier: missionsID, content: content, trigger: trigger))
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [missionsID])
        }
    }

    func clearDelivered() {
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0)
    }

    private func pendingIDs(_ meta: MetaGame) -> [String] {
        ResearchKind.allCases.map { researchPrefix + $0.rawValue } + [offlineID]
    }

    private func add(id: String, content: UNMutableNotificationContent, after seconds: Double) {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

/// Optional Game Center sign-in and the "Best wave – Outpost" leaderboard.
/// The game is fully playable without it.
@MainActor
@Observable
final class GameCenterService {
    private(set) var isAuthenticated = false
    private(set) var playerName: String?
    private var pendingLogin: UIViewController?
    private var started = false

    static var leaderboardID: String {
        (Bundle.main.object(forInfoDictionaryKey: "HLLeaderboardID") as? String) ?? "holdline.bestwave.outpost"
    }

    var needsSignIn: Bool { !isAuthenticated && pendingLogin != nil }

    /// Starts authentication silently. A sign-in screen is only shown when the
    /// player asks for it.
    func start() {
        guard !started else { return }
        started = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, _ in
            Task { @MainActor in
                guard let self else { return }
                self.pendingLogin = controller
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                self.playerName = self.isAuthenticated ? GKLocalPlayer.local.displayName : nil
                GKAccessPoint.shared.isActive = false
            }
        }
    }

    func signIn() {
        if let pendingLogin {
            UIApplication.shared.topViewController?.present(pendingLogin, animated: true)
        } else if !isAuthenticated, let url = URL(string: "gamecenter:") {
            UIApplication.shared.open(url)
        }
    }

    func submit(bestWave: Int) {
        guard isAuthenticated, bestWave > 0 else { return }
        Task {
            try? await GKLeaderboard.submitScore(
                bestWave, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.leaderboardID]
            )
        }
    }

    func showLeaderboard() {
        guard isAuthenticated else { return signIn() }
        let controller = GKGameCenterViewController(
            leaderboardID: Self.leaderboardID, playerScope: .global, timeScope: .allTime
        )
        controller.gameCenterDelegate = GameCenterDismisser.shared
        UIApplication.shared.topViewController?.present(controller, animated: true)
    }
}

private final class GameCenterDismisser: NSObject, GKGameCenterControllerDelegate {
    static let shared = GameCenterDismisser()

    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }
}

extension UIApplication {
    var topViewController: UIViewController? {
        let scene = connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
