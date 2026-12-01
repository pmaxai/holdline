import SpriteKit
import UIKit
import HoldlineCore

/// Builds every battlefield texture in code: glowing rune glyphs for the
/// wardens, dark void shards for the enemies, the crystal Citadel, the rift
/// and the ward. Drawing happens in UIKit coordinates (y points down); "up"
/// on the battlefield is towards smaller y here.
enum ShapeArt {
    enum Glyph: String {
        // Wardens
        case spear, bow, shield, lance, rune
        // Void creatures
        case wisp, golem, hexer, colossus, shade, ravager
    }

    struct Look {
        var glyph: Glyph
        var size: CGFloat
        var color: UIColor
        /// Hollow glyph (the Wireframe skin).
        var outlineOnly: Bool
        var isEnemy: Bool
    }

    static let enemyColors: [EnemyKind: UIColor] = [
        .drone: UIColor(hex: 0xF472B6),
        .brute: UIColor(hex: 0xC084FC),
        .shooter: UIColor(hex: 0xE879F9),
        .monolith: UIColor(hex: 0xD946EF),
        .swarm: UIColor(hex: 0xF0ABFC),
        .breaker: UIColor(hex: 0xFB7185),
    ]

    static let voidBody = UIColor(hex: 0x12051C)

    static func look(for type: UnitType, skin: SkinDef, scale: CGFloat) -> Look {
        switch type {
        case .troop(let kind):
            let palette = skin.palette.map(UIColor.init(hexString:))
            func color(_ index: Int) -> UIColor { palette.isEmpty ? UIColor(hex: 0x5EEAD4) : palette[index % palette.count] }
            switch kind {
            case .pikeman: return Look(glyph: .spear, size: 20 * scale, color: color(0), outlineOnly: skin.outline, isEnemy: false)
            case .archer: return Look(glyph: .bow, size: 18 * scale, color: color(1), outlineOnly: skin.outline, isEnemy: false)
            case .shield: return Look(glyph: .shield, size: 23 * scale, color: color(2), outlineOnly: skin.outline, isEnemy: false)
            case .lancer: return Look(glyph: .lance, size: 22 * scale, color: color(0), outlineOnly: skin.outline, isEnemy: false)
            case .sapper: return Look(glyph: .rune, size: 21 * scale, color: color(1), outlineOnly: skin.outline, isEnemy: false)
            }
        case .enemy(let kind):
            let color = enemyColors[kind] ?? .magenta
            switch kind {
            case .drone: return Look(glyph: .wisp, size: 17 * scale, color: color, outlineOnly: false, isEnemy: true)
            case .brute: return Look(glyph: .golem, size: 28 * scale, color: color, outlineOnly: false, isEnemy: true)
            case .shooter: return Look(glyph: .hexer, size: 17 * scale, color: color, outlineOnly: false, isEnemy: true)
            case .monolith: return Look(glyph: .colossus, size: 54 * scale, color: color, outlineOnly: false, isEnemy: true)
            case .swarm: return Look(glyph: .shade, size: 9 * scale, color: color, outlineOnly: false, isEnemy: true)
            case .breaker: return Look(glyph: .ravager, size: 21 * scale, color: color, outlineOnly: false, isEnemy: true)
            }
        }
    }

    // MARK: - Glyph paths

    private static func polygon(_ center: CGPoint, _ radius: CGFloat, sides: Int, rotation: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        for i in 0..<sides {
            let angle = rotation + CGFloat(i) * 2 * .pi / CGFloat(sides)
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.close()
        return path
    }

    private static func star(_ center: CGPoint, outer: CGFloat, inner: CGFloat, points: Int, rotation: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        for i in 0..<(points * 2) {
            let radius = i.isMultiple(of: 2) ? outer : inner
            let angle = rotation + CGFloat(i) * .pi / CGFloat(points)
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.close()
        return path
    }

    /// The outline of a glyph and the rune strokes drawn inside it.
    static func glyphPaths(_ glyph: Glyph, in rect: CGRect) -> (body: UIBezierPath, detail: UIBezierPath) {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let detail = UIBezierPath()
        switch glyph {
        case .spear:
            let body = UIBezierPath()
            body.move(to: CGPoint(x: c.x, y: rect.minY))
            body.addLine(to: CGPoint(x: rect.maxX - r * 0.12, y: rect.maxY - r * 0.2))
            body.addLine(to: CGPoint(x: c.x, y: rect.maxY - r * 0.52))
            body.addLine(to: CGPoint(x: rect.minX + r * 0.12, y: rect.maxY - r * 0.2))
            body.close()
            detail.move(to: CGPoint(x: c.x, y: rect.minY + r * 0.45))
            detail.addLine(to: CGPoint(x: c.x, y: rect.maxY))
            return (body, detail)
        case .bow:
            // A drawn bow seen from behind: a thick crescent arching up, its
            // string below, an arrow pointing at the enemy.
            let centre = CGPoint(x: c.x, y: c.y + r * 0.3)
            let body = UIBezierPath()
            body.addArc(withCenter: centre, radius: r * 0.95, startAngle: .pi, endAngle: 0, clockwise: true)
            body.addQuadCurve(to: CGPoint(x: centre.x - r * 0.95, y: centre.y), controlPoint: CGPoint(x: centre.x, y: centre.y - r * 0.95))
            body.close()
            detail.move(to: CGPoint(x: centre.x - r * 0.95, y: centre.y))
            detail.addLine(to: CGPoint(x: centre.x, y: centre.y + r * 0.5))
            detail.addLine(to: CGPoint(x: centre.x + r * 0.95, y: centre.y))
            detail.move(to: CGPoint(x: centre.x, y: centre.y + r * 0.5))
            detail.addLine(to: CGPoint(x: centre.x, y: rect.minY))
            detail.move(to: CGPoint(x: centre.x - r * 0.22, y: rect.minY + r * 0.25))
            detail.addLine(to: CGPoint(x: centre.x, y: rect.minY))
            detail.addLine(to: CGPoint(x: centre.x + r * 0.22, y: rect.minY + r * 0.25))
            return (body, detail)
        case .shield:
            let body = UIBezierPath()
            body.move(to: CGPoint(x: rect.minX + r * 0.1, y: rect.minY + r * 0.12))
            body.addLine(to: CGPoint(x: rect.maxX - r * 0.1, y: rect.minY + r * 0.12))
            body.addLine(to: CGPoint(x: rect.maxX - r * 0.1, y: c.y))
            body.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), controlPoint: CGPoint(x: rect.maxX - r * 0.15, y: rect.maxY - r * 0.25))
            body.addQuadCurve(to: CGPoint(x: rect.minX + r * 0.1, y: c.y), controlPoint: CGPoint(x: rect.minX + r * 0.15, y: rect.maxY - r * 0.25))
            body.close()
            detail.move(to: CGPoint(x: c.x, y: rect.minY + r * 0.35))
            detail.addLine(to: CGPoint(x: c.x, y: rect.maxY - r * 0.35))
            detail.move(to: CGPoint(x: c.x - r * 0.45, y: c.y - r * 0.15))
            detail.addLine(to: CGPoint(x: c.x + r * 0.45, y: c.y - r * 0.15))
            return (body, detail)
        case .lance:
            let body = polygon(c, r * 0.95, sides: 4, rotation: -.pi / 2)
            detail.move(to: CGPoint(x: c.x, y: c.y - r * 0.6))
            detail.addLine(to: CGPoint(x: c.x, y: c.y + r * 0.6))
            detail.move(to: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.2))
            detail.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.5))
            detail.addLine(to: CGPoint(x: c.x + r * 0.3, y: c.y - r * 0.2))
            return (body, detail)
        case .rune:
            let body = polygon(c, r * 0.95, sides: 6, rotation: 0)
            for i in 0..<3 {
                let angle = CGFloat(i) * .pi / 3 + .pi / 2
                detail.move(to: CGPoint(x: c.x + r * 0.5 * cos(angle), y: c.y + r * 0.5 * sin(angle)))
                detail.addLine(to: CGPoint(x: c.x - r * 0.5 * cos(angle), y: c.y - r * 0.5 * sin(angle)))
            }
            return (body, detail)
        case .wisp:
            // A flame falling towards the Citadel: round head below, tail above.
            let body = UIBezierPath()
            let head = CGPoint(x: c.x, y: c.y + r * 0.25)
            let headR = r * 0.62
            body.move(to: CGPoint(x: c.x, y: rect.minY))
            body.addQuadCurve(to: CGPoint(x: head.x + headR, y: head.y), controlPoint: CGPoint(x: c.x + r * 0.65, y: c.y - r * 0.45))
            body.addArc(withCenter: head, radius: headR, startAngle: 0, endAngle: .pi, clockwise: true)
            body.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), controlPoint: CGPoint(x: c.x - r * 0.65, y: c.y - r * 0.45))
            body.close()
            detail.append(UIBezierPath(ovalIn: CGRect(x: head.x - r * 0.18, y: head.y - r * 0.18, width: r * 0.36, height: r * 0.36)))
            return (body, detail)
        case .golem:
            let inset = r * 0.32
            let body = UIBezierPath()
            body.move(to: CGPoint(x: rect.minX + inset, y: rect.minY + r * 0.05))
            body.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY + r * 0.05))
            body.addLine(to: CGPoint(x: rect.maxX - r * 0.05, y: rect.minY + inset))
            body.addLine(to: CGPoint(x: rect.maxX - r * 0.05, y: rect.maxY - inset))
            body.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - r * 0.05))
            body.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY - r * 0.05))
            body.addLine(to: CGPoint(x: rect.minX + r * 0.05, y: rect.maxY - inset))
            body.addLine(to: CGPoint(x: rect.minX + r * 0.05, y: rect.minY + inset))
            body.close()
            detail.move(to: CGPoint(x: c.x - r * 0.5, y: c.y - r * 0.45))
            detail.addLine(to: CGPoint(x: c.x - r * 0.05, y: c.y))
            detail.addLine(to: CGPoint(x: c.x + r * 0.2, y: c.y - r * 0.2))
            detail.addLine(to: CGPoint(x: c.x + r * 0.5, y: c.y + r * 0.4))
            return (body, detail)
        case .hexer:
            let body = UIBezierPath(ovalIn: rect.insetBy(dx: r * 0.08, dy: r * 0.08))
            detail.append(UIBezierPath(ovalIn: CGRect(x: c.x - r * 0.5, y: c.y - r * 0.28, width: r, height: r * 0.56)))
            detail.append(UIBezierPath(ovalIn: CGRect(x: c.x - r * 0.15, y: c.y - r * 0.15, width: r * 0.3, height: r * 0.3)))
            return (body, detail)
        case .colossus:
            let body = star(c, outer: r * 0.98, inner: r * 0.62, points: 8, rotation: .pi / 8)
            detail.append(polygon(c, r * 0.38, sides: 6, rotation: .pi / 6))
            detail.move(to: CGPoint(x: c.x, y: c.y - r * 0.38))
            detail.addLine(to: CGPoint(x: c.x, y: c.y + r * 0.38))
            return (body, detail)
        case .shade:
            return (UIBezierPath(ovalIn: rect), detail)
        case .ravager:
            let body = UIBezierPath()
            body.move(to: CGPoint(x: c.x, y: rect.maxY))
            body.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r * 0.35))
            body.addLine(to: CGPoint(x: c.x + r * 0.35, y: rect.minY + r * 0.6))
            body.addLine(to: CGPoint(x: c.x, y: rect.minY))
            body.addLine(to: CGPoint(x: c.x - r * 0.35, y: rect.minY + r * 0.6))
            body.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r * 0.35))
            body.close()
            detail.move(to: CGPoint(x: c.x, y: rect.minY + r * 0.45))
            detail.addLine(to: CGPoint(x: c.x, y: rect.maxY - r * 0.45))
            return (body, detail)
        }
    }

    // MARK: - Unit textures

    static func image(_ look: Look) -> UIImage {
        let pad = max(5, look.size * 0.3)
        let side = ceil(look.size + pad * 2)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let rect = CGRect(x: pad, y: pad, width: look.size, height: look.size)
            let stroke = max(1.6, look.size * 0.09)
            let (body, detail) = glyphPaths(look.glyph, in: rect.insetBy(dx: stroke / 2, dy: stroke / 2))
            body.lineJoinStyle = .round
            detail.lineCapStyle = .round
            detail.lineJoinStyle = .round

            if look.glyph == .shade {
                // A small hot mote of void light.
                cg.setShadow(offset: .zero, blur: look.size * 0.9, color: look.color.cgColor)
                look.color.setFill()
                body.fill()
                cg.setShadow(offset: .zero, blur: 0, color: nil)
                UIColor.white.withAlphaComponent(0.8).setFill()
                UIBezierPath(ovalIn: rect.insetBy(dx: look.size * 0.3, dy: look.size * 0.3)).fill()
                return
            }

            // Outer glow.
            cg.setShadow(offset: .zero, blur: pad * 1.1, color: look.color.withAlphaComponent(0.9).cgColor)
            if look.isEnemy {
                voidBody.withAlphaComponent(0.95).setFill()
            } else {
                look.color.withAlphaComponent(look.outlineOnly ? 0.12 : 0.32).setFill()
            }
            body.fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)

            // Bright edge.
            look.color.setStroke()
            body.lineWidth = stroke
            body.stroke()

            // Rune strokes inside.
            if !look.outlineOnly || look.isEnemy {
                (look.isEnemy ? look.color : UIColor.white).withAlphaComponent(0.9).setStroke()
                detail.lineWidth = max(1.1, stroke * 0.6)
                detail.stroke()
            }
        }
    }

    // MARK: - The Citadel

    /// The Citadel in one of four styles, tinted with the skin's first colour.
    static func citadelImage(style: Int, width: CGFloat, height: CGFloat, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let ground = height - 6
            // Stone dais.
            let dais = UIBezierPath(ovalIn: CGRect(x: width * 0.06, y: ground - 5, width: width * 0.88, height: 10))
            UIColor(hex: 0x101A30).setFill()
            dais.fill()
            color.withAlphaComponent(0.7).setStroke()
            dais.lineWidth = 1.2
            dais.stroke()

            // (x centre, crystal width, crystal height) as fractions of the image.
            let crystals: [(CGFloat, CGFloat, CGFloat)]
            switch style {
            case 1: crystals = [(0.2, 0.09, 0.45), (0.35, 0.1, 0.65), (0.5, 0.13, 0.95), (0.65, 0.1, 0.65), (0.8, 0.09, 0.45)]
            case 2: crystals = [(0.38, 0.11, 0.6), (0.5, 0.15, 0.9), (0.62, 0.11, 0.6)]
            case 3: crystals = [(0.5, 0.16, 0.98)]
            default: crystals = [(0.3, 0.12, 0.55), (0.5, 0.17, 0.95), (0.7, 0.12, 0.55)]
            }
            for (fx, fw, fh) in crystals.sorted(by: { $0.2 < $1.2 }) {
                let cx = width * fx
                let w = min(width * fw, height * 0.55) / 2
                let h = (ground - 4) * fh
                let shoulder = ground - h * 0.78
                let tip = ground - h
                let path = UIBezierPath()
                path.move(to: CGPoint(x: cx - w, y: ground))
                path.addLine(to: CGPoint(x: cx - w, y: shoulder))
                path.addLine(to: CGPoint(x: cx, y: tip))
                path.addLine(to: CGPoint(x: cx + w, y: shoulder))
                path.addLine(to: CGPoint(x: cx + w, y: ground))
                path.close()
                cg.setShadow(offset: .zero, blur: 8, color: color.withAlphaComponent(0.7).cgColor)
                UIColor(hex: 0x0E2A3A).withAlphaComponent(0.92).setFill()
                path.fill()
                cg.setShadow(offset: .zero, blur: 0, color: nil)
                // Lit left face.
                let face = UIBezierPath()
                face.move(to: CGPoint(x: cx - w, y: ground))
                face.addLine(to: CGPoint(x: cx - w, y: shoulder))
                face.addLine(to: CGPoint(x: cx, y: tip))
                face.addLine(to: CGPoint(x: cx - w * 0.2, y: shoulder))
                face.addLine(to: CGPoint(x: cx - w * 0.2, y: ground))
                face.close()
                color.withAlphaComponent(0.35).setFill()
                face.fill()
                color.setStroke()
                path.lineWidth = 1.6
                path.lineJoinStyle = .round
                path.stroke()
                let facet = UIBezierPath()
                facet.move(to: CGPoint(x: cx - w * 0.2, y: ground))
                facet.addLine(to: CGPoint(x: cx - w * 0.2, y: shoulder))
                facet.addLine(to: CGPoint(x: cx, y: tip))
                UIColor.white.withAlphaComponent(0.7).setStroke()
                facet.lineWidth = 0.9
                facet.stroke()
            }
            if style == 2 {
                // A dome of warding light over the crystals.
                let dome = UIBezierPath(arcCenter: CGPoint(x: width / 2, y: ground), radius: min(width * 0.34, ground - 1), startAngle: .pi, endAngle: 0, clockwise: true)
                color.withAlphaComponent(0.5).setStroke()
                dome.lineWidth = 1.2
                dome.stroke()
            }
        }
    }

    // MARK: - Battlefield pieces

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

    /// Night sky: a violet-to-black gradient with faint stars.
    static func sky(size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let cg = context.cgContext
            let colors = [UIColor(hex: 0x1F1240).cgColor, UIColor(hex: 0x0D0820).cgColor, UIColor(hex: 0x05040F).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            var generator = SplitMix(seed: 42)
            let count = Int(size.width * size.height / 2_600)
            for _ in 0..<count {
                let x = generator.next() * size.width
                let y = generator.next() * size.height
                let radius = 0.4 + generator.next() * 1.1
                UIColor.white.withAlphaComponent(0.15 + generator.next() * 0.45).setFill()
                UIBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
            }
        }
    }

    /// A faint summoning circle drawn on the lane.
    static func runeCircle(diameter: CGFloat, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter), format: format)
        return renderer.image { _ in
            let c = CGPoint(x: diameter / 2, y: diameter / 2)
            let r = diameter / 2 - 2
            color.setStroke()
            for (fraction, width) in [(1.0, 1.4), (0.86, 0.8), (0.42, 1.0)] as [(CGFloat, CGFloat)] {
                let ring = UIBezierPath(arcCenter: c, radius: r * fraction, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
                ring.lineWidth = width
                ring.stroke()
            }
            // Ticks and small rune marks between the outer rings.
            for i in 0..<24 {
                let angle = CGFloat(i) * .pi / 12
                let inner = r * (i.isMultiple(of: 3) ? 0.86 : 0.92)
                let tick = UIBezierPath()
                tick.move(to: CGPoint(x: c.x + inner * cos(angle), y: c.y + inner * sin(angle)))
                tick.addLine(to: CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle)))
                tick.lineWidth = 1
                tick.stroke()
            }
            // A hexagram in the middle.
            for rotation in [CGFloat.pi / 2, -.pi / 2] {
                let triangle = polygon(c, r * 0.42, sides: 3, rotation: rotation)
                triangle.lineWidth = 0.9
                triangle.stroke()
            }
        }
    }

    /// The tear in the sky that enemies come through.
    static func riftImage(width: CGFloat, height: CGFloat) -> UIImage {
        let pad: CGFloat = 14
        let size = CGSize(width: width + pad * 2, height: height + pad * 2)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let cx = size.width / 2
            let cy = size.height / 2
            let rx = width / 2
            let ry = height / 2
            var generator = SplitMix(seed: 11)
            let steps = 16
            var top: [CGPoint] = []
            var bottom: [CGPoint] = []
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let x = cx - rx + 2 * rx * t
                let bulge = pow(sin(.pi * t), 0.8)
                let inside = i > 0 && i < steps
                top.append(CGPoint(x: x, y: cy - ry * bulge * (inside ? 0.55 + generator.next() * 0.45 : 0)))
                bottom.append(CGPoint(x: x, y: cy + ry * bulge * (inside ? 0.6 + generator.next() * 0.4 : 0)))
            }
            let tear = UIBezierPath()
            tear.move(to: top[0])
            for point in top.dropFirst() { tear.addLine(to: point) }
            for point in bottom.reversed().dropFirst() { tear.addLine(to: point) }
            tear.close()
            tear.lineJoinStyle = .round
            let magenta = UIColor(hex: 0xE879F9)
            cg.setShadow(offset: .zero, blur: 12, color: UIColor(hex: 0xA855F7).cgColor)
            UIColor(hex: 0x08000E).setFill()
            tear.fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            magenta.setStroke()
            tear.lineWidth = 2
            tear.stroke()
        }
    }

    /// The ward the troops hold: a bright line with a soft glow and rune ticks.
    static func wardImage(width: CGFloat, color: UIColor) -> UIImage {
        let height: CGFloat = 14
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let mid = height / 2
            cg.setShadow(offset: .zero, blur: 5, color: color.cgColor)
            let line = UIBezierPath(roundedRect: CGRect(x: 4, y: mid - 1, width: width - 8, height: 2), cornerRadius: 1)
            UIColor.white.withAlphaComponent(0.9).setFill()
            line.fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            color.setStroke()
            let ticks = max(5, Int(width / 34))
            for i in 0..<ticks {
                let x = 4 + (width - 8) * (CGFloat(i) + 0.5) / CGFloat(ticks)
                let tick = UIBezierPath()
                let h: CGFloat = i.isMultiple(of: 2) ? 5 : 3
                tick.move(to: CGPoint(x: x, y: mid - h))
                tick.addLine(to: CGPoint(x: x, y: mid + h))
                tick.lineWidth = 1.2
                tick.stroke()
            }
        }
    }

    /// The Citadel's ward: a glow that is brightest at the Citadel and fades
    /// out towards a dashed rune edge at the top.
    static func wardZoneImage(width: CGFloat, height: CGFloat, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let size = CGSize(width: max(8, width), height: max(8, height))
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let colors = [color.withAlphaComponent(0).cgColor, color.withAlphaComponent(0.2).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            cg.setShadow(offset: .zero, blur: 4, color: color.cgColor)
            cg.setStrokeColor(color.withAlphaComponent(0.8).cgColor)
            cg.setLineWidth(1.5)
            cg.setLineDash(phase: 0, lengths: [7, 6])
            cg.move(to: CGPoint(x: 8, y: 2))
            cg.addLine(to: CGPoint(x: size.width - 8, y: 2))
            cg.strokePath()
        }
    }

    /// A soft round glow, tinted at runtime (particles, motes, bolts).
    static func softDot(diameter: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter), format: format)
        return renderer.image { context in
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.5).cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.35, 1]) {
                let c = CGPoint(x: diameter / 2, y: diameter / 2)
                context.cgContext.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: diameter / 2, options: [])
            }
        }
    }

    /// An elongated glow for magic bolts, pointing along +x.
    static func boltImage(length: CGFloat, thickness: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: length, height: thickness), format: format)
        return renderer.image { context in
            let colors = [UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(0.6).cgColor, UIColor.white.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.6, 1]) {
                let shape = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: length, height: thickness), cornerRadius: thickness / 2)
                shape.addClip()
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: length, y: 0), options: [])
            }
        }
    }

    static func ring(diameter: CGFloat, color: UIColor, width: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter), format: format)
        return renderer.image { context in
            let path = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: diameter, height: diameter).insetBy(dx: width * 2, dy: width * 2))
            context.cgContext.setShadow(offset: .zero, blur: width * 2, color: color.cgColor)
            color.setStroke()
            path.lineWidth = width
            path.stroke()
            context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
            color.withAlphaComponent(0.12).setFill()
            path.fill()
        }
    }
}

/// Tiny deterministic generator for decoration (stars, rift edges), so the
/// battlefield looks the same every time.
struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// 0..<1
    mutating func next() -> CGFloat {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return CGFloat(z >> 11) / CGFloat(1 << 53)
    }
}
