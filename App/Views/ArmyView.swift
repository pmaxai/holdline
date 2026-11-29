import SwiftUI
import UIKit
import HoldlineCore

struct ArmyView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let meta = model.meta
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Army") {
                    BalancePill(currency: .gems, amount: Double(meta.save.gems))
                }
                Text("Your troops, with all permanent upgrades applied.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 20)

                VStack(spacing: 10) {
                    ForEach(TroopKind.allCases.filter { model.balance.troopDef($0).enabled }, id: \.self) { kind in
                        TroopCard(kind: kind, unlocked: meta.unlockedTroops.contains(kind))
                    }
                }
                .padding(.horizontal, 16)

                HStack {
                    Text("Skins")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                    Spacer()
                    Text("Looks only. They never change stats.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(model.balance.skins) { skin in
                        SkinCard(skin: skin)
                    }
                }
                .padding(.horizontal, 16)

                Text("Lifetime: \(BigNumber.format(Double(meta.save.totalKills))) enemies defeated in \(meta.save.runsPlayed) runs.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct TroopCard: View {
    @Environment(AppModel.self) var model
    let kind: TroopKind
    let unlocked: Bool

    var body: some View {
        let def = model.balance.troopDef(kind)
        let bonuses = model.meta.workshopBonuses
        let hp = def.hp * (1 + bonuses.troopHP)
        let damage = def.damage * (1 + bonuses.troopDamage)
        let attacksPerSecond = (1 + bonuses.attackSpeed) / def.attackInterval
        let range = kind == .archer ? def.range * (1 + bonuses.archerRange) : def.range
        HStack(alignment: .top, spacing: 14) {
            ShapeIcon(type: .troop(kind), skin: model.meta.equippedSkin)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panelRaised))
                .opacity(unlocked ? 1 : 0.35)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(kind.name)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Spacer()
                    if !unlocked {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.tertiaryText)
                    }
                }
                Text(kind.role)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                if unlocked {
                    HStack(spacing: 14) {
                        stat("heart.fill", BigNumber.format(hp))
                        stat("bolt.fill", BigNumber.format(damage))
                        stat("speedometer", formatDecimal(attacksPerSecond) + "/s")
                        stat("scope", BigNumber.format(range))
                        stat("clock", formatDecimal(def.spawnInterval) + "s")
                    }
                } else {
                    Text(kind.unlockHint)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.coins.opacity(0.85))
                }
            }
        }
        .padding(12)
        .panel()
    }

    private func stat(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiaryText)
            Text(verbatim: value)
                .font(Theme.number(12, weight: .semibold))
                .foregroundStyle(Theme.text)
        }
    }
}

private struct SkinCard: View {
    @Environment(AppModel.self) var model
    let skin: SkinDef

    var body: some View {
        let meta = model.meta
        let owned = meta.save.skinsOwned.contains(skin.id)
        let equipped = meta.save.equippedSkin == skin.id
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ShapeIcon(type: .troop(.pikeman), skin: skin).frame(width: 28, height: 28)
                ShapeIcon(type: .troop(.archer), skin: skin).frame(width: 26, height: 26)
                ShapeIcon(type: .troop(.shield), skin: skin).frame(width: 28, height: 28)
            }
            .frame(height: 40)
            Text(verbatim: SkinNames.name(skin.id))
                .font(.system(size: 14, weight: .bold, design: .rounded))
            if equipped {
                Text("Equipped")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.success)
                    .frame(height: 30)
            } else if owned {
                Button("Equip") { model.equipSkin(skin.id) }
                    .buttonStyle(PriceButtonStyle())
            } else if skin.exclusive != nil {
                Text("Starter Pack")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 30)
            } else {
                Button {
                    model.buySkin(skin.id)
                } label: {
                    CurrencyLabel(.gems, skin.price, size: 13)
                }
                .buttonStyle(PriceButtonStyle())
                .disabled(meta.save.gems < skin.price)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .panel(highlighted: equipped)
    }
}

/// A unit shape drawn with the same code as the battlefield.
struct ShapeIcon: View {
    let type: UnitType
    let skin: SkinDef

    var body: some View {
        let look = ShapeArt.look(for: type, skin: skin, scale: 1.6)
        Image(uiImage: ShapeArt.image(look))
            .resizable()
            .scaledToFit()
            .padding(4)
            .accessibilityHidden(true)
    }
}
