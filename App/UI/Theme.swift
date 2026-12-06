import SwiftUI
import UIKit
import HoldlineCore

enum Theme {
    static let background = Color(hex: 0x0B0718)
    static let panel = Color(hex: 0x161029)
    static let panelRaised = Color(hex: 0x221A3D)
    static let stroke = Color.white.opacity(0.08)
    static let text = Color.white
    static let secondaryText = Color.white.opacity(0.62)
    static let tertiaryText = Color.white.opacity(0.4)

    static let player = Color(hex: 0x5EEAD4)
    static let teal = Color(hex: 0x2DD4BF)
    static let enemy = Color(hex: 0xE879F9)
    static let danger = Color(hex: 0xEF4444)
    static let coins = Color(hex: 0xFACC15)
    static let scrap = Color(hex: 0x67E8F9)
    static let gems = Color(hex: 0xA78BFA)
    static let aether = Color(hex: 0xFDE68A)
    static let success = Color(hex: 0x4ADE80)

    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// Parses "#RRGGBB".
    convenience init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        self.init(hex: UInt32(cleaned, radix: 16) ?? 0x3FA7FF)
    }
}

enum Currency {
    case coins, scrap, gems, aether

    var symbol: String {
        switch self {
        case .coins: return "circle.circle.fill"
        case .scrap: return "drop.fill"
        case .gems: return "diamond.fill"
        case .aether: return "sparkles"
        }
    }

    var color: Color {
        switch self {
        case .coins: return Theme.coins
        case .scrap: return Theme.scrap
        case .gems: return Theme.gems
        case .aether: return Theme.aether
        }
    }
}

/// An amount with its currency icon, e.g. ◆ 120.
struct CurrencyLabel: View {
    let currency: Currency
    let amount: Double
    var size: CGFloat = 15

    init(_ currency: Currency, _ amount: Double, size: CGFloat = 15) {
        self.currency = currency
        self.amount = amount
        self.size = size
    }

    init(_ currency: Currency, _ amount: Int, size: CGFloat = 15) {
        self.init(currency, Double(amount), size: size)
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: currency.symbol)
                .font(.system(size: size * 0.85, weight: .semibold))
                .foregroundStyle(currency.color)
            Text(verbatim: BigNumber.format(amount))
                .font(Theme.number(size))
                .foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Rounded pill showing a balance, used in screen headers.
struct BalancePill: View {
    let currency: Currency
    let amount: Double

    var body: some View {
        CurrencyLabel(currency, amount, size: 15)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.panelRaised))
            .overlay(Capsule().stroke(Theme.stroke))
    }
}

struct PanelBackground: ViewModifier {
    var highlighted = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(highlighted ? Theme.teal : Theme.stroke, lineWidth: highlighted ? 2 : 1)
            )
    }
}

extension View {
    func panel(highlighted: Bool = false) -> some View {
        modifier(PanelBackground(highlighted: highlighted))
    }
}

/// Main call-to-action button style.
struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.teal
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(isEnabled ? Color.black : Theme.tertiaryText)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isEnabled ? color : Theme.panelRaised)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Quiet companion to the primary button (Cancel and the like).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.stroke)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Compact price button used in lists (workshop, research).
struct PriceButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minWidth: 86)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isEnabled ? Theme.teal.opacity(0.18) : Theme.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isEnabled ? Theme.teal.opacity(0.8) : Theme.stroke)
            )
            .opacity(isEnabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

struct ProgressBar: View {
    let value: Double
    var color: Color = Theme.teal
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, proxy.size.width * min(1, max(0, value))))
                    .opacity(value <= 0 ? 0 : 1)
            }
        }
        .frame(height: height)
    }
}

/// Screen header with a title and balances.
struct ScreenHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Spacer()
            trailing
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

/// A short tutorial hint bubble.
struct HintBubble: View {
    let text: LocalizedStringKey
    var systemImage = "hand.point.up.left.fill"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.black)
            Text(text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.black)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.coins))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .accessibilityAddTraits(.isStaticText)
    }
}
