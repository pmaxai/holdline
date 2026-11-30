import SwiftUI
import UIKit
import HoldlineCore

struct MissionsView: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let meta = model.meta
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("New missions every day at midnight.")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)

                    ForEach(Array(meta.save.missions.missions.enumerated()), id: \.offset) { index, mission in
                        MissionRow(mission: mission) { model.claimMission(index) }
                    }

                    HStack {
                        Image(systemName: "star.circle.fill").foregroundStyle(Theme.coins)
                        Text("Finish all three")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        Spacer()
                        if meta.save.missions.bonusClaimed {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        } else {
                            Button {
                                model.claimMissionBonus()
                            } label: {
                                CurrencyLabel(.gems, model.balance.missions.allDoneBonus, size: 14)
                            }
                            .buttonStyle(PriceButtonStyle())
                            .disabled(!meta.canClaimMissionBonus)
                        }
                    }
                    .padding(14)
                    .panel()

                    Text("Daily login")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .padding(.top, 8)
                    Text("Missing a day pauses the calendar. It never resets.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                    CalendarStrip()
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(Text("Missions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationBackground(Theme.background)
    }
}

private struct MissionRow: View {
    let mission: Mission
    let claim: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: mission.type.title(target: mission.target))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                CurrencyLabel(.gems, mission.reward, size: 14)
            }
            HStack(spacing: 10) {
                ProgressBar(value: mission.fraction, color: mission.isComplete ? Theme.success : Theme.teal)
                Text(verbatim: "\(BigNumber.format(min(mission.progress, mission.target)))/\(BigNumber.format(mission.target))")
                    .font(Theme.number(12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                if mission.claimed {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                } else {
                    Button("Claim", action: claim)
                        .buttonStyle(PriceButtonStyle())
                        .disabled(!mission.isComplete)
                }
            }
        }
        .padding(14)
        .panel(highlighted: mission.isComplete && !mission.claimed)
    }
}

private struct CalendarStrip: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let meta = model.meta
        let rewards = model.balance.loginCalendar
        let next = meta.save.loginCalendar.nextIndex
        let available = meta.loginRewardAvailable(now: model.now)
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(Array(rewards.enumerated()), id: \.offset) { index, reward in
                    VStack(spacing: 4) {
                        Text("Day \(index + 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.secondaryText)
                        Image(systemName: reward.gems > 0 ? "diamond.fill" : "gearshape.2.fill")
                            .foregroundStyle(reward.gems > 0 ? Theme.gems : Theme.scrap)
                        Text(verbatim: reward.gems > 0 ? "\(reward.gems)" : BigNumber.format(reward.scrap))
                            .font(Theme.number(11, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(index < next ? Theme.teal.opacity(0.18) : Theme.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(index == next && available ? Theme.coins : Theme.stroke, lineWidth: index == next && available ? 2 : 1)
                    )
                }
            }
            Button(available ? LocalizedStringKey("Claim today's reward") : LocalizedStringKey("Come back tomorrow")) {
                model.claimLoginReward()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!available)
        }
    }
}

struct RunSummaryView: View {
    @Environment(AppModel.self) var model
    let summary: RunSummary

    var body: some View {
        let rewards = summary.rewards
        let tutorial = model.tutorial == .openWorkshop
        ScrollView {
            VStack(spacing: 18) {
                Spacer(minLength: 30)
                Image(systemName: summary.result.retreated ? "flag.fill" : "building.columns.fill")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(summary.result.retreated ? Theme.teal : Theme.danger)
                Text(summary.recovered ? LocalizedStringKey("Your last run") : (summary.result.retreated ? LocalizedStringKey("Retreated") : LocalizedStringKey("Run over")))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                if summary.recovered {
                    Text("The app closed during a run. You keep everything you earned.")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 12) {
                    statTile(title: "Wave reached", value: "\(rewards.wave)", highlight: rewards.isNewRecord)
                    statTile(title: "Best wave", value: "\(summary.bestWave)", highlight: false)
                }
                if rewards.isNewRecord && rewards.previousBest > 0 {
                    Label("New record!", systemImage: "trophy.fill")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.coins)
                }

                VStack(spacing: 10) {
                    rewardRow(.scrap, rewards.scrap, label: rewards.overclocked ? "Scrap (overclocked 2×)" : "Scrap")
                    if rewards.bossGems > 0 { rewardRow(.gems, Double(rewards.bossGems), label: "Gems from bosses") }
                    if rewards.milestoneGems > 0 { rewardRow(.gems, Double(rewards.milestoneGems), label: "Gems for wave milestones") }
                    HStack {
                        Text("Enemies defeated")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Text(verbatim: BigNumber.format(Double(summary.result.stats.kills)))
                            .font(Theme.number(15))
                    }
                }
                .padding(16)
                .panel()

                if let suggestion = summary.suggestion {
                    HStack(spacing: 12) {
                        Image(systemName: suggestion.symbol)
                            .foregroundStyle(Theme.teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Suggested upgrade")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.secondaryText)
                            Text(suggestion.name)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        Spacer()
                        CurrencyLabel(.scrap, model.meta.workshopPurchase(suggestion, amount: .one).cost, size: 14)
                    }
                    .padding(14)
                    .panel()
                }

                if tutorial {
                    HintBubble(text: "Spend your Scrap in the Workshop to grow stronger.", systemImage: "hammer.fill")
                }

                VStack(spacing: 10) {
                    if tutorial {
                        Button("Open the Workshop") { model.continueAfterSummary(openWorkshop: true) }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.coins))
                    } else {
                        Button("Next run") { model.continueAfterSummary(openWorkshop: false) }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("nextRun")
                        Button("Workshop") { model.continueAfterSummary(openWorkshop: true) }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.panelRaised))
                            .foregroundStyle(Theme.text)
                    }
                    if model.gameCenter.isAuthenticated {
                        Button {
                            model.gameCenter.showLeaderboard()
                        } label: {
                            Label("Leaderboard", systemImage: "list.number")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func statTile(title: LocalizedStringKey, value: String, highlight: Bool) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
            Text(verbatim: value)
                .font(Theme.number(34, weight: .heavy))
                .foregroundStyle(highlight ? Theme.coins : Theme.text)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .panel(highlighted: highlight)
    }

    private func rewardRow(_ currency: Currency, _ amount: Double, label: LocalizedStringKey) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            CurrencyLabel(currency, amount, size: 17)
        }
    }
}

struct WelcomeBackView: View {
    @Environment(AppModel.self) var model
    let earnings: OfflineEarnings

    var body: some View {
        // The live amount: what Collect pays right now (it keeps counting
        // while the sheet is open, up to the patrol cap).
        let live = model.meta.pendingOffline(now: model.now)
        VStack(spacing: 18) {
            Capsule().fill(Theme.stroke).frame(width: 40, height: 5).padding(.top, 8)
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(Theme.gems)
            Text("Welcome back")
                .font(.system(size: 26, weight: .heavy, design: .rounded))
            Text("Your army patrolled for \(DurationText.format(live.seconds)).")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
            CurrencyLabel(.scrap, live.scrap, size: 34)
            if live.isFull {
                Text("Patrol was full. Research Longer offline patrol to earn for longer.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.coins)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 10) {
                Button("Collect") { model.collectOffline(doubled: false) }
                    .buttonStyle(PrimaryButtonStyle())
                Button {
                    model.collectOffline(doubled: true)
                } label: {
                    HStack(spacing: 6) {
                        Text("Double it for")
                        Image(systemName: "diamond.fill")
                        Text(verbatim: "\(model.balance.gemPrices.doubleOffline)")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: Theme.gems))
                .disabled(model.save.gems < model.balance.gemPrices.doubleOffline)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .overlay { GemConfirmOverlay(inSheet: true) }
        .presentationDetents([.medium])
        .presentationBackground(Theme.background)
        .interactiveDismissDisabled()
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL

    var body: some View {
        let settings = model.settings
        NavigationStack {
            Form {
                Section {
                    toggle("Sound effects", settings.sound) { $0.sound = $1 }
                    toggle("Music", settings.music) { $0.music = $1 }
                    toggle("Haptics", settings.haptics) { $0.haptics = $1 }
                } header: { Text("Sound and feel") }

                Section {
                    toggle("Damage numbers", settings.damageNumbers) { $0.damageNumbers = $1 }
                    toggle("Reduce motion", settings.reduceMotion) { $0.reduceMotion = $1 }
                    toggle("Keep screen on during battles", settings.keepScreenOn) { $0.keepScreenOn = $1 }
                    if model.meta.hasAutoCast {
                        toggle("Auto-cast abilities", settings.autoCast) { $0.autoCast = $1 }
                    }
                } header: { Text("Battle") } footer: { Text("Reduce motion turns off screen shake and hit flashes.") }

                Section {
                    toggle("Daily mission reminder", settings.dailyReminder) { $0.dailyReminder = $1 }
                } header: { Text("Notifications") } footer: { Text("Research and offline patrol reminders arrive when you allow notifications.") }

                Section {
                    Button("Language") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    LabeledContent("iCloud save") {
                        Text(model.isCloudAvailable ? LocalizedStringKey("On") : LocalizedStringKey("Off"))
                    }
                    if model.gameCenter.isAuthenticated {
                        Button("Leaderboard") { model.gameCenter.showLeaderboard() }
                    } else {
                        Button("Sign in to Game Center") { model.gameCenter.signIn() }
                    }
                    Button("Restore Purchases") { Task { await model.restorePurchases() } }
                } header: { Text("Account") } footer: { Text("No account needed. Your progress is saved on this device and in iCloud.") }

                Section {
                    if let url = infoURL("HLSupportURL") {
                        Button("Support") { openURL(url) }
                    }
                    if let url = infoURL("HLPrivacyPolicyURL") {
                        Button("Privacy policy") { openURL(url) }
                    }
                    LabeledContent("Version") {
                        Text(verbatim: appVersion)
                    }
                } header: { Text("About") }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(Text("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationBackground(Theme.background)
    }

    private func toggle(_ title: LocalizedStringKey, _ value: Bool, _ apply: @escaping (inout HoldlineCore.Settings, Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(
            get: { value },
            set: { newValue in model.updateSettings { apply(&$0, newValue) } }
        ))
        .tint(Theme.teal)
    }

    private func infoURL(_ key: String) -> URL? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap(URL.init(string:))
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}
