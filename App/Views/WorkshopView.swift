import SwiftUI
import HoldlineCore

struct WorkshopView: View {
    @Environment(AppModel.self) var model
    @State var group: WorkshopGroup = .attack
    @State var amount: BuyAmount = .one

    var body: some View {
        let meta = model.meta
        VStack(spacing: 0) {
            ScreenHeader(title: "Workshop") {
                HStack(spacing: 8) {
                    BalancePill(currency: .gems, amount: Double(meta.save.gems))
                    BalancePill(currency: .scrap, amount: meta.save.scrap)
                }
            }
            Text("Permanent upgrades, paid with Scrap or gems.")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)

            HStack(spacing: 10) {
                Picker("Group", selection: $group) {
                    ForEach(WorkshopGroup.allCases, id: \.self) { group in
                        Text(group.name).tag(group)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Amount", selection: $amount) {
                    Text(verbatim: "×1").tag(BuyAmount.one)
                    Text(verbatim: "×10").tag(BuyAmount.ten)
                    Text("Max").tag(BuyAmount.max)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if model.tutorial == .openWorkshop {
                HintBubble(text: "Buy Troop damage. Workshop upgrades last forever.", systemImage: "arrow.down")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(WorkshopKind.allCases.filter { model.balance.workshopDef($0).group == group }, id: \.self) { kind in
                        WorkshopRow(kind: kind, amount: amount, highlighted: model.tutorial == .openWorkshop && kind == .troopDamage)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct WorkshopRow: View {
    @Environment(AppModel.self) var model
    let kind: WorkshopKind
    let amount: BuyAmount
    let highlighted: Bool

    var body: some View {
        let meta = model.meta
        let def = model.balance.workshopDef(kind)
        let level = meta.workshopLevel(kind)
        let maxLevel = meta.workshopMaxLevel(kind)
        let purchase = meta.workshopPurchase(kind, amount: amount)
        let maxed = level >= maxLevel
        let total = Double(level) * def.effectPerLevel

        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.teal)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.name)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("\(kind.effectText(def.effectPerLevel)) per level · now \(kind.effectText(total))")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                Text("Level \(level) of \(maxLevel)")
                    .font(Theme.number(12, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 4)
            if maxed {
                Text("MAX")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundStyle(Theme.success)
                    .frame(minWidth: 86)
            } else {
                VStack(spacing: 6) {
                    Button {
                        model.buyWorkshop(kind, amount: amount)
                    } label: {
                        VStack(spacing: 1) {
                            CurrencyLabel(.scrap, purchase.cost, size: 14)
                            if amount != .one, purchase.levels > 0 {
                                Text(verbatim: "+\(purchase.levels)")
                                    .font(Theme.number(11, weight: .semibold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .buttonStyle(PriceButtonStyle())
                    .disabled(!meta.canBuyWorkshop(kind, amount: amount))
                    .accessibilityLabel(Text("Buy \(String(localized: kind.name))"))
                    .accessibilityIdentifier("workshop.\(kind.rawValue)")

                    // Not enough Scrap: offer the same upgrade for gems.
                    if !meta.canBuyWorkshop(kind, amount: amount) {
                        let offer = model.workshopGemOffer(kind, amount: amount)
                        Button {
                            model.buyWorkshopWithGems(kind, amount: amount)
                        } label: {
                            HStack(spacing: 4) {
                                CurrencyLabel(.gems, offer.gems, size: 13)
                                if offer.levels > 1 {
                                    Text(verbatim: "+\(offer.levels)")
                                        .font(Theme.number(11, weight: .semibold))
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                        .buttonStyle(PriceButtonStyle())
                        .accessibilityLabel(Text("Buy \(String(localized: kind.name)) with gems"))
                        .accessibilityIdentifier("workshopGems.\(kind.rawValue)")
                    }
                }
            }
        }
        .padding(12)
        .panel(highlighted: highlighted)
    }
}
