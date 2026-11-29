import SpriteKit
import UIKit
import HoldlineCore

/// Builds every battlefield texture in code from simple shapes.
enum ShapeArt {
    enum Shape: String {
        case triangleUp, triangleDown, circle, square, diamond, hexagon, octagon, dot
    }

    struct Look {
        var shape: Shape
        var size: CGFloat
        var fill: UIColor
        var outlineOnly: Bool
        var strokeWidth: CGFloat
    }

    static let enemyColors: [EnemyKind: UIColor] = [
        .drone: UIColor(hex: 0xFB923C),
        .brute: UIColor(hex: 0xEF4444),
        .shooter: UIColor(hex: 0xF59E0B),
        .monolith: UIColor(hex: 0xDC2626),
        .swarm: UIColor(hex: 0xFDBA74),
        .breaker: UIColor(hex: 0xF43F5E),
    ]

    static func look(for type: UnitType, skin: SkinDef, scale: CGFloat) -> Look {
        switch type {
        case .troop(let kind):
            let palette = skin.palette.map(UIColor.init(hexString:))
            func color(_ index: Int) -> UIColor { palette.isEmpty ? UIColor(hex: 0x3FA7FF) : palette[index % palette.count] }
            switch kind {
            case .pikeman: return Look(shape: .triangleUp, size: 18 * scale, fill: color(0), outlineOnly: skin.outline, strokeWidth: 2)
            case .archer: return Look(shape: .circle, size: 15 * scale, fill: color(1), outlineOnly: skin.outline, strokeWidth: 2)
            case .shield: return Look(shape: .square, size: 21 * scale, fill: color(2), outlineOnly: skin.outline, strokeWidth: 2.5)
            case .lancer: return Look(shape: .diamond, size: 21 * scale, fill: color(0), outlineOnly: skin.outline, strokeWidth: 2)
            case .sapper: return Look(shape: .hexagon, size: 20 * scale, fill: color(1), outlineOnly: skin.outline, strokeWidth: 2)
            }
        case .enemy(let kind):
            let fill = enemyColors[kind] ?? .orange
            switch kind {
            case .drone: return Look(shape: .triangleDown, size: 16 * scale, fill: fill, outlineOnly: false, strokeWidth: 0)
            case .brute: return Look(shape: .square, size: 27 * scale, fill: fill, outlineOnly: false, strokeWidth: 0)
            case .shooter: return Look(shape: .circle, size: 15 * scale, fill: fill, outlineOnly: false, strokeWidth: 0)
            case .monolith: return Look(shape: .octagon, size: 50 * scale, fill: fill, outlineOnly: true, strokeWidth: 4)
            case .swarm: return Look(shape: .dot, size: 8 * scale, fill: fill, outlineOnly: false, strokeWidth: 0)
            case .breaker: return Look(shape: .hexagon, size: 20 * scale, fill: fill, outlineOnly: false, strokeWidth: 0)
            }
        }
    }

    static func path(_ shape: Shape, in rect: CGRect) -> UIBezierPath {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        func polygon(_ sides: Int, rotation: CGFloat) -> UIBezierPath {
            let path = UIBezierPath()
            for i in 0..<sides {
                let angle = rotation + CGFloat(i) * 2 * .pi / CGFloat(sides)
                let point = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.close()
            return path
        }
        switch shape {
        // UIKit drawing has y pointing down; SpriteKit flips the image, so
        // "up" here means towards smaller y.
        case .triangleUp:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: c.x, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r * 0.15))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r * 0.15))
            path.close()
            return path
        case .triangleDown:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: c.x, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r * 0.15))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r * 0.15))
            path.close()
            return path
        case .circle, .dot:
            return UIBezierPath(ovalIn: rect)
        case .square:
            return UIBezierPath(roundedRect: rect.insetBy(dx: r * 0.08, dy: r * 0.08), cornerRadius: r * 0.18)
        case .diamond:
            return polygon(4, rotation: -.pi / 2)
        case .hexagon:
            return polygon(6, rotation: 0)
        case .octagon:
            return polygon(8, rotation: .pi / 8)
        }
    }

    static func image(_ look: Look) -> UIImage {
        let pad: CGFloat = 3
        let side = ceil(look.size + pad * 2)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let rect = CGRect(x: pad, y: pad, width: look.size, height: look.size)
            let shapePath = path(look.shape, in: rect.insetBy(dx: look.strokeWidth / 2, dy: look.strokeWidth / 2))
            context.cgContext.setShadow(offset: .zero, blur: 4, color: look.fill.withAlphaComponent(0.55).cgColor)
            if look.outlineOnly {
                look.fill.withAlphaComponent(0.22).setFill()
                shapePath.fill()
                context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
                look.fill.setStroke()
                shapePath.lineWidth = max(1.5, look.strokeWidth)
                shapePath.lineJoinStyle = .round
                shapePath.stroke()
            } else {
                look.fill.setFill()
                shapePath.fill()
                context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
                UIColor.white.withAlphaComponent(0.22).setStroke()
                shapePath.lineWidth = 1
                shapePath.stroke()
            }
        }
    }

    /// The Bastion in one of four styles, tinted with the skin's first colour.
    static func bastionImage(style: Int, width: CGFloat, height: CGFloat, color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { context in
            let rect = CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: 3, dy: 3)
            let path = UIBezierPath()
            switch style {
            case 1: // crenellated wall
                let teeth = 7
                let toothWidth = rect.width / CGFloat(teeth * 2 - 1)
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 8))
                for i in 0..<teeth {
                    let x = rect.minX + CGFloat(i * 2) * toothWidth
                    path.addLine(to: CGPoint(x: x, y: rect.minY))
                    path.addLine(to: CGPoint(x: x + toothWidth, y: rect.minY))
                    path.addLine(to: CGPoint(x: x + toothWidth, y: rect.minY + 8))
                    if i < teeth - 1 { path.addLine(to: CGPoint(x: x + toothWidth * 2, y: rect.minY + 8)) }
                }
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.close()
            case 2: // dome
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY), controlPoint: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.close()
            case 3: // tower
                path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.minY + rect.height * 0.25))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.3, y: rect.minY + rect.height * 0.25))
                path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.12, y: rect.maxY))
                path.close()
            default: // fortress
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.4))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.4))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.close()
            }
            context.cgContext.setShadow(offset: .zero, blur: 10, color: color.withAlphaComponent(0.6).cgColor)
            color.withAlphaComponent(0.28).setFill()
            path.fill()
            context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
            color.setStroke()
            path.lineWidth = 3
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    static func gradient(size: CGSize, top: UIColor, bottom: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []
                )
            }
        }
    }

    static func ring(diameter: CGFloat, color: UIColor, width: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter))
        return renderer.image { _ in
            let path = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: diameter, height: diameter).insetBy(dx: width, dy: width))
            color.setStroke()
            path.lineWidth = width
            path.stroke()
            color.withAlphaComponent(0.15).setFill()
            path.fill()
        }
    }
}
