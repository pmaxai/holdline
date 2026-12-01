import SwiftUI
import UIKit

/// The Battle tab's icon. While a battle runs and the player looks at another
/// tab, the icon shimmers through the arcane colours so they know the fight
/// goes on.
enum BattleTabIcon {
    static let symbol = "shield.lefthalf.filled"
    static let frameCount = 36

    /// Teal, violet and magenta, the game's spell colours.
    private static let palette: [UIColor] = [
        UIColor(red: 0x5E / 255, green: 0xEA / 255, blue: 0xD4 / 255, alpha: 1),
        UIColor(red: 0xA7 / 255, green: 0x8B / 255, blue: 0xFA / 255, alpha: 1),
        UIColor(red: 0xE8 / 255, green: 0x79 / 255, blue: 0xF9 / 255, alpha: 1),
    ]

    /// One coloured icon per animation frame, made once.
    private static let frames: [UIImage] = (0..<frameCount).map { index in
        let phase = Double(index) / Double(frameCount)
        let configuration = UIImage.SymbolConfiguration(paletteColors: [color(at: phase), color(at: phase + 0.4)])
        let image = UIImage(systemName: symbol, withConfiguration: configuration) ?? UIImage()
        return image.withRenderingMode(.alwaysOriginal)
    }

    /// The icon for a frame counter that keeps counting up.
    static func image(frame: Int) -> Image {
        Image(uiImage: frames[((frame % frameCount) + frameCount) % frameCount])
            .renderingMode(.original)
    }

    /// A colour that runs smoothly around the palette as `phase` goes 0 → 1.
    private static func color(at phase: Double) -> UIColor {
        let wrapped = phase - phase.rounded(.down)
        let position = wrapped * Double(palette.count)
        let index = Int(position) % palette.count
        let next = (index + 1) % palette.count
        let mix = CGFloat(position - Double(Int(position)))
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var b: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        palette[index].getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        palette[next].getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        // Ease between the stops so the colour lingers on each one a little.
        let t = mix * mix * (3 - 2 * mix)
        return UIColor(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t, alpha: 1)
    }
}
