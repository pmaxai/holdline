import SpriteKit
import SwiftUI
import HoldlineCore

struct BattleView: View {
    @Environment(AppModel.self) var model
    @State var scene: BattleScene = {
        let scene = BattleScene(size: CGSize(width: 390, height: 560))
        return scene
    }()
    @State var drawerOpen = true

    var body: some View {
        @Bindable var model = model
        let hud = model.battle.hud
        VStack(spacing: 0) {
            BattleTopBar(hud: hud)
            ZStack {
                SpriteView(scene: scene, preferredFramesPerSecond: 60, options: [.ignoresSiblingOrder])
                    .accessibilityLabel(Text("Battlefield"))
                    .accessibilityValue(Text("Wave \(hud.wave), \(hud.troops) troops"))
                overlays(hud: hud)
            }
            .overlay(alignment: .bottomTrailing) {
                if model.battle.isRunning, hud.state == .running, !hud.abilities.isEmpty {
                    AbilityBar(abilities: hud.abilities, aiming: model.barrageAiming, autoCast: model.meta.hasAutoCast && model.settings.autoCast)
                        .padding(12)
                }
            }
            UpgradeDrawer(hud: hud, open: $drawerOpen, highlight: model.tutorial == .buyUpgrade ? .troopDamage : nil)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear { model.configure(scene: scene) }
        .alert("Retreat now?", isPresented: $model.showRetreatConfirm) {
            Button("Retreat", role: .destructive) { model.retreat() }
            Button("Keep fighting", role: .cancel) {}
        } message: {
            Text("You keep everything earned in this run.")
        }
    }

    @ViewBuilder
    private func overlays(hud: HUDSnapshot) -> some View {
        if !model.battle.isRunning && model.summary == nil {
            VStack(spacing: 12) {
                Text("Your army is ready")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                Button("Start run") { model.startRun() }
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(maxWidth: 260)
                    .accessibilityIdentifier("startRun")
            }
            .padding(24)
            .panel()
            .padding(24)
        } else if hud.state == .defeated {
            DefeatPanel(hud: hud)
                .padding(24)
        } else if model.tutorial == .firstRun && hud.elapsed < 10 {
            VStack {
                HintBubble(text: "Your troops march out and fight on their own.", systemImage: "figure.walk")
                    .padding(.top, 16)
                Spacer()
            }
            .allowsHitTesting(false)
        } else if model.tutorial == .buyUpgrade {
            VStack {
                Spacer()
                HintBubble(text: "Tap Troop damage to make your army stronger.", systemImage: "arrow.down")
                    .padding(.bottom, 10)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct BattleTopBar: View {
    @Environment(AppModel.self) var model
    let hud: HUDSnapshot

    // Every row has a fixed height and every text stays on one line, so the
    // bar (and the battlefield under it) never changes size during a run.
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Wave \(hud.wave)")
                        .font(Theme.number(22, weight: .heavy))
                        .foregroundStyle(model.newRecordThisRun ? Theme.coins : Theme.text)
                        .shadow(color: model.newRecordThisRun ? Theme.coins.opacity(0.7) : .clear, radius: 8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    HStack(spacing: 5) {
                        Text("Best \(model.meta.bestWave)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.secondaryText)
                        if hud.bossWave {
                            Text("BOSS")
                                .font(.system(size: 9, weight: .black, design: .rounded))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.danger))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CurrencyLabel(.coins, hud.coins, size: 18)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 84, alignment: .trailing)
                    .accessibilityLabel(Text("Coins"))
                HStack(spacing: 5) {
                    iconButton("checklist", badge: model.missionBadge, label: "Missions") { model.sheet = .missions }
                        .accessibilityIdentifier("missionsButton")
                    speedButton
                    iconButton("flag.fill", badge: 0, label: "Retreat") { model.showRetreatConfirm = true }
                        .disabled(!model.battle.isRunning || hud.state != .running)
                    iconButton("gearshape.fill", badge: 0, label: "Settings") { model.sheet = .settings }
                }
                .fixedSize()
            }
            .frame(height: 42)
            HStack(spacing: 8) {
                Image(systemName: "building.columns.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.player)
                ProgressBar(value: hud.bastionFraction, color: hud.bastionFraction > 0.35 ? Theme.player : Theme.danger, height: 8)
                Text(verbatim: "\(BigNumber.format(hud.bastionHP.rounded(.up)))/\(BigNumber.format(hud.bastionMaxHP))")
                    .font(Theme.number(12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 78, alignment: .trailing)
            }
            .frame(height: 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Citadel HP"))
            .accessibilityValue(Text(verbatim: "\(Int(hud.bastionHP)) / \(Int(hud.bastionMaxHP))"))
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.enemy)
                ProgressBar(value: hud.waveProgress, color: hud.bossWave ? Theme.danger : Theme.enemy, height: 4)
                if model.showsNextWave {
                    nextWaveButton
                }
                Text("\(hud.troops)/\(hud.fieldCap)")
                    .font(Theme.number(12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 78, alignment: .trailing)
                    .accessibilityLabel(Text("Troops \(hud.troops) of \(hud.fieldCap)"))
            }
            .frame(height: 24)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Theme.background)
    }

    /// Pays coins to start the next wave now. Disabled on boss waves and when
    /// the player can't afford it.
    private var nextWaveButton: some View {
        let enabled = model.battle.isRunning && hud.canCallNextWave
        return Button {
            model.callNextWave()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(enabled ? Theme.text : Theme.tertiaryText)
                CurrencyLabel(.coins, hud.nextWaveCost, size: 12)
                    .lineLimit(1)
                    .opacity(enabled ? 1 : 0.5)
            }
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.panelRaised))
            .overlay(Capsule().stroke(enabled ? Theme.enemy.opacity(0.6) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text("Next wave"))
        .accessibilityValue(hud.bossWave ? Text("Not on boss waves") : Text("Costs \(BigNumber.format(hud.nextWaveCost)) coins"))
        .accessibilityIdentifier("nextWave")
    }

    private var speedButton: some View {
        Button {
            model.cycleSpeed()
        } label: {
            Text(verbatim: "\(model.meta.gameSpeed)×")
                .font(Theme.number(14, weight: .heavy))
                .foregroundStyle(model.meta.maxGameSpeed > 1 ? Theme.text : Theme.tertiaryText)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.panelRaised))
        }
        .accessibilityLabel(Text("Game speed"))
        .accessibilityValue(Text(verbatim: "\(model.meta.gameSpeed)×"))
    }

    private func iconButton(_ symbol: String, badge: Int, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.panelRaised))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(verbatim: "\(badge)")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundStyle(Color.black)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Circle().fill(Theme.coins))
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .accessibilityLabel(Text(label))
    }
}

private struct AbilityBar: View {
    @Environment(AppModel.self) var model
    let abilities: [HUDSnapshot.Ability]
    let aiming: Bool
    let autoCast: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if autoCast {
                Text("AUTO")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.teal))
                    .accessibilityLabel(Text("Auto-cast on"))
            }
            ForEach(abilities, id: \.kind) { ability in
                Button {
                    model.tapAbility(ability.kind)
                } label: {
                    ZStack {
                        Circle()
                            .fill(ability.ready ? Theme.panelRaised : Theme.panel)
                        Circle()
                            .trim(from: 0, to: 1 - ability.cooldownFraction)
                            .stroke(ability.active ? Theme.coins : Theme.teal, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if ability.ready || ability.active {
                            Image(systemName: ability.kind.symbol)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(aiming && ability.kind == .barrage ? Theme.coins : Theme.text)
                        } else {
                            Text(verbatim: "\(ability.secondsLeft)")
                                .font(Theme.number(17, weight: .heavy))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .frame(width: 62, height: 62)
                    .overlay(Circle().stroke(aiming && ability.kind == .barrage ? Theme.coins : Theme.stroke, lineWidth: 2))
                }
                .disabled(!ability.ready && !(aiming && ability.kind == .barrage))
                .accessibilityLabel(Text(ability.kind.name))
                .accessibilityValue(ability.ready ? Text("Ready") : Text("\(ability.secondsLeft) seconds"))
            }
        }
    }
}

private struct UpgradeDrawer: View {
    @Environment(AppModel.self) var model
    let hud: HUDSnapshot
    @Binding var open: Bool
    let highlight: InRunUpgradeKind?

    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { open.toggle() }
            } label: {
                HStack {
                    Text("Upgrades")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Image(systemName: open ? "chevron.down" : "chevron.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? Text("Hide upgrades") : Text("Show upgrades"))

            if open {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(hud.upgrades, id: \.kind) { upgrade in
                        UpgradeTile(upgrade: upgrade, highlighted: highlight == upgrade.kind) {
                            model.buyInRun(upgrade.kind)
                        }
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
                .fill(Theme.panel)
        )
        .disabled(!model.battle.isRunning || hud.state != .running)
    }
}

private struct UpgradeTile: View {
    let upgrade: HUDSnapshot.Upgrade
    let highlighted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: upgrade.kind.symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(upgrade.affordable ? Theme.teal : Theme.tertiaryText)
                    Text(verbatim: "\(upgrade.level)")
                        .font(Theme.number(12, weight: .bold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .lineLimit(1)
                .frame(height: 16)
                Text(upgrade.kind.name)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                    .frame(height: 26)
                if upgrade.maxed {
                    Text("MAX")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(Theme.success)
                } else {
                    CurrencyLabel(.coins, upgrade.cost, size: 12)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .opacity(upgrade.affordable ? 1 : 0.5)
                }
            }
            .frame(height: 64)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(upgrade.affordable ? Theme.panelRaised : Theme.background.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(highlighted ? Theme.coins : (upgrade.affordable ? Theme.teal.opacity(0.5) : Theme.stroke), lineWidth: highlighted ? 2.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!upgrade.affordable)
        .accessibilityLabel(Text(upgrade.kind.name))
        .accessibilityValue(Text("Level \(upgrade.level), costs \(BigNumber.format(upgrade.cost)) coins"))
        .accessibilityIdentifier("upgrade.\(upgrade.kind.rawValue)")
    }
}

private struct DefeatPanel: View {
    @Environment(AppModel.self) var model
    let hud: HUDSnapshot

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "building.columns")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Theme.danger)
            Text("The Citadel fell")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
            Text("You reached wave \(hud.wave).")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
            if model.canRevive {
                Button {
                    model.revive()
                } label: {
                    HStack(spacing: 6) {
                        Text("Revive")
                        Image(systemName: "diamond.fill")
                        Text(verbatim: "\(model.balance.gemPrices.revive)")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: Theme.gems))
                .disabled(model.save.gems < model.balance.gemPrices.revive)
            }
            Button("End run") { model.acceptDefeat() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("endRun")
        }
        .padding(22)
        .frame(maxWidth: 320)
        .panel()
    }
}
