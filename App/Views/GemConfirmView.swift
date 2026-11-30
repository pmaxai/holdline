import SwiftUI
import HoldlineCore

/// Asks before any gem purchase. The real-money value of the gems is shown
/// only when the player taps the info button.
struct GemConfirmOverlay: View {
    @Environment(AppModel.self) var model
    /// Which presentation this overlay serves: the tabs, or a sheet.
    let inSheet: Bool
    @State private var showsMoney = false

    var body: some View {
        ZStack {
            if let request = model.gemConfirmation, request.inSheet == inSheet {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { model.cancelPendingGems() }
                    .accessibilityHidden(true)
                panel(request)
                    .padding(28)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .onAppear { showsMoney = false }
            }
        }
        .animation(.spring(duration: 0.25), value: model.gemConfirmation?.id)
    }

    private func panel(_ request: GemConfirmation) -> some View {
        VStack(spacing: 14) {
            Text(verbatim: request.title)
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                CurrencyLabel(.gems, request.gems, size: 24)
                Button {
                    showsMoney.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel(Text("Price in money"))
                .accessibilityIdentifier("gemPriceInfo")
            }

            if showsMoney {
                Group {
                    if let money = model.moneyValue(ofGems: request.gems) {
                        Text("About \(money), at the price of the smallest gem pack.")
                    } else {
                        Text("The price in money shows once the App Store is reachable.")
                    }
                }
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .transition(.opacity)
            }

            Text("You have \(BigNumber.format(Double(model.meta.save.gems))) gems.")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.tertiaryText)

            HStack(spacing: 10) {
                Button("Cancel") { model.cancelPendingGems() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Buy") { model.confirmPendingGems() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("confirmGems")
            }
        }
        .padding(20)
        .frame(maxWidth: 340)
        .panel()
        .animation(.easeOut(duration: 0.15), value: showsMoney)
    }
}
