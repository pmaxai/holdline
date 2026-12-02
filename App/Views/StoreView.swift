import StoreKit
import SwiftUI
import HoldlineCore

struct StoreView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let meta = model.meta
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Store") {
                    BalancePill(currency: .gems, amount: Double(meta.save.gems))
                }
                Text("Every purchase shows exactly what you get. Nothing that affects play is paid-only.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 20)

                if let message = model.storeMessage {
                    Text(verbatim: message)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.coins)
                        .padding(.horizontal, 20)
                }

                // Both one-time offers stay listed; bought ones move below the
                // others and say so instead of showing a price.
                VStack(spacing: 10) {
                    ForEach(offerOrder(meta.save), id: \.self) { id in
                        OfferCard(productID: id)
                    }
                }
                .padding(.horizontal, 16)

                Text("Gems")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .id("gems")

                if !model.store.hasCatalog {
                    HStack(spacing: 10) {
                        if model.store.isLoading { ProgressView() }
                        Text(model.store.isLoading ? LocalizedStringKey("Loading the store…") : LocalizedStringKey("The store isn't available right now."))
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.secondaryText)
                        Spacer()
                        if !model.store.isLoading {
                            Button("Retry") { Task { await model.store.loadProducts() } }
                                .buttonStyle(PriceButtonStyle())
                        }
                    }
                    .padding(14)
                    .panel()
                    .padding(.horizontal, 16)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(StoreService.gemPackIDs, id: \.self) { id in
                            GemPackCard(productID: id)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                Text("Spend gems")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                VStack(spacing: 10) {
                    GemUseRow(
                        title: "Overclock",
                        detail: meta.save.overclockNextRun ? "Ready: your next run pays 2× Essence." : "2× Essence for your next run.",
                        price: model.balance.gemPrices.overclock,
                        enabled: !meta.save.overclockNextRun
                    ) { model.buyOverclock() }
                    GemUseRow(
                        title: "Skins",
                        detail: "Colour palettes, trails and Citadel styles in the Army tab.",
                        price: nil,
                        enabled: true
                    ) { model.tab = .army }
                }
                .padding(.horizontal, 16)

                Button {
                    Task { await model.restorePurchases() }
                } label: {
                    Label("Restore Purchases", systemImage: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .panel()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Text("Gems are a virtual currency for use in Holdline only. Purchases are final except where the law says otherwise.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
            }
        }
        .onAppear {
            if let anchor = model.demo?.storeAnchor {
                DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
            }
        }
        }
        // Scrolled content slides under a solid strip behind the status bar.
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .background(Theme.background.ignoresSafeArea(edges: .top))
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            if model.store.products.isEmpty { await model.store.loadProducts() }
        }
    }
}

private struct GemPackCard: View {
    @Environment(AppModel.self) var model
    let productID: String

    var body: some View {
        let gems = model.balance.productDef(productID)?.gems ?? 0
        let price = model.store.price(productID)
        Button {
            Task { await model.buy(productID) }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: gems >= 2_600 ? "shippingbox.fill" : "diamond.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.gems)
                    .frame(height: 34)
                Text(verbatim: BigNumber.format(Double(gems)))
                    .font(Theme.number(20, weight: .heavy))
                Text(verbatim: model.store.displayName(productID))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                Text(verbatim: price ?? "–")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.gems))
            }
            .padding(12)
            .panel()
        }
        .buttonStyle(.plain)
        .disabled(price == nil || model.store.purchasing != nil)
        .accessibilityLabel(Text("\(gems) gems"))
        .accessibilityValue(Text(verbatim: price ?? ""))
    }
}

/// Starter Pack and Commander's Charter, in the store and as one-time pop-ups.
extension StoreView {
    /// The one-time offers, the ones still to buy first.
    func offerOrder(_ save: SaveData) -> [String] {
        let offers = [StoreService.starterPackID, StoreService.charterID]
        return offers.filter { !owns($0, save) } + offers.filter { owns($0, save) }
    }

    private func owns(_ id: String, _ save: SaveData) -> Bool {
        id == StoreService.charterID ? save.ownsCharter : save.ownsStarterPack
    }
}

struct OfferCard: View {
    @Environment(AppModel.self) var model
    let productID: String

    var body: some View {
        let isCharter = productID == StoreService.charterID
        let owned = isCharter ? model.meta.save.ownsCharter : model.meta.save.ownsStarterPack
        let def = model.balance.productDef(productID)
        let price = model.store.price(productID)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: isCharter ? "seal.fill" : "gift.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(isCharter ? Theme.coins : Theme.gems)
                Text(isCharter ? LocalizedStringKey("Commander's Charter") : LocalizedStringKey("Starter Pack"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                Spacer()
                Text("One time")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
            }
            VStack(alignment: .leading, spacing: 6) {
                if isCharter {
                    bullet("square.stack.3d.up.fill", "A second research slot, for good")
                    bullet("moon.stars.fill", "Double Essence from offline patrol")
                    bullet("forward.fill", "3× game speed in battle")
                } else {
                    bullet("diamond.fill", "\(def?.gems ?? 0) gems")
                    bullet("drop.fill", "\(Int(def?.scrap ?? 0)) Essence")
                    bullet("paintpalette.fill", "The Vanguard skin, only in this pack")
                }
            }
            if owned {
                Label("Already bought", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.teal)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.teal.opacity(0.5), lineWidth: 1.5)
                    )
                    .accessibilityElement(children: .combine)
            } else {
                Button {
                    Task { await model.buy(productID) }
                } label: {
                    Text(verbatim: price ?? "–")
                }
                .buttonStyle(PrimaryButtonStyle(color: isCharter ? Theme.coins : Theme.gems))
                .disabled(price == nil || model.store.purchasing != nil)
                .accessibilityLabel(Text("Buy for \(price ?? "")"))
            }
        }
        .padding(16)
        .panel(highlighted: !owned)
    }

    private func bullet(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.teal)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text)
        }
    }
}

private struct GemUseRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let price: Int?
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .bold, design: .rounded))
                Text(detail)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button(action: action) {
                if let price {
                    CurrencyLabel(.gems, price, size: 14)
                } else {
                    Image(systemName: "chevron.right")
                }
            }
            .buttonStyle(PriceButtonStyle())
            .disabled(!enabled)
        }
        .padding(12)
        .panel()
    }
}

/// One-time pop-up offer (Starter Pack after run 3, Charter when a research slot is busy).
struct OfferView: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    let productID: String

    var body: some View {
        VStack(spacing: 16) {
            Text(productID == StoreService.charterID ? LocalizedStringKey("All research slots are busy") : LocalizedStringKey("A boost for your army"))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
            OfferCard(productID: productID)
            Button("Not now") { dismiss() }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(20)
        .padding(.top, 12)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }
}
