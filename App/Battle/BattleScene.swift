import SpriteKit
import UIKit
import HoldlineCore

/// Draws the simulation. It holds no game rules: the battle controller pushes
/// the simulation state and its events here every frame.
final class BattleScene: SKScene {
    var skin: SkinDef = BalanceLoader.bundled().skinDef(SkinDef.defaultID)! {
        didSet {
            guard skin.id != oldValue.id else { return }
            textures.removeAll()
            for (_, sprite) in sprites { sprite.body.texture = texture(for: sprite.type) }
            rebuildBastion()
        }
    }
    var showDamageNumbers = true
    var reduceMotion = false
    var aiming = false {
        didSet { aimOverlay.isHidden = !aiming; aimLabel.isHidden = !aiming }
    }
    /// Lane position (0 = Bastion, 1,000 = top) where the player tapped while aiming.
    var onTapLane: ((Double) -> Void)?

    private let world = SKNode()
    private let background = SKSpriteNode()
    private let laneNode = SKShapeNode()
    private let gridNode = SKNode()
    private let gateNode = SKSpriteNode()
    private let bastionNode = SKSpriteNode()
    private let turretNode = SKShapeNode(circleOfRadius: 7)
    private let holdLine = SKSpriteNode(color: UIColor(hex: 0x2DD4BF), size: CGSize(width: 10, height: 2))
    private let aimOverlay = SKSpriteNode(color: UIColor(hex: 0xFACC15, alpha: 0.08), size: .zero)
    private let aimLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let waveLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")

    private var laneRect = CGRect.zero
    private var baseY: CGFloat = 0
    private var unitsPerPoint: CGFloat = 1
    private var unitScale: CGFloat = 1
    private var laneLength: Double = 1000
    private var bastionFront: Double = 30

    private final class UnitSprite {
        let id: Int
        let type: UnitType
        let body: SKSpriteNode
        var bar: SKSpriteNode?
        var barFill: SKSpriteNode?
        var trail: SKSpriteNode?

        init(id: Int, type: UnitType, body: SKSpriteNode) {
            self.id = id
            self.type = type
            self.body = body
        }
    }

    private var sprites: [Int: UnitSprite] = [:]
    private var textures: [String: SKTexture] = [:]
    private var particlePool: [SKSpriteNode] = []
    private var labelPool: [SKLabelNode] = []
    private var tracerPool: [SKSpriteNode] = []
    private var ringTexture: SKTexture?
    private var damageBudget = 10.0
    private var lastRenderTime: TimeInterval = CACurrentMediaTime()
    private var seen = Set<Int>()

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = UIColor(hex: 0x0A0F1C)
        anchorPoint = .zero
        addChild(background)
        background.zPosition = -10
        background.anchorPoint = .zero
        addChild(world)
        world.addChild(laneNode)
        world.addChild(gridNode)
        world.addChild(gateNode)
        world.addChild(bastionNode)
        world.addChild(holdLine)
        laneNode.zPosition = -5
        gridNode.zPosition = -4
        gateNode.zPosition = -3
        bastionNode.zPosition = 5
        holdLine.zPosition = -2
        holdLine.alpha = 0
        holdLine.blendMode = .add
        turretNode.fillColor = UIColor(hex: 0xE2E8F0)
        turretNode.strokeColor = .clear
        turretNode.zPosition = 6
        bastionNode.addChild(turretNode)
        aimOverlay.zPosition = 40
        aimOverlay.isHidden = true
        aimOverlay.anchorPoint = .zero
        world.addChild(aimOverlay)
        aimLabel.fontSize = 15
        aimLabel.fontColor = UIColor(hex: 0xFACC15)
        aimLabel.text = String(localized: "Tap the lane to drop the Barrage")
        aimLabel.zPosition = 41
        aimLabel.isHidden = true
        world.addChild(aimLabel)
        waveLabel.fontSize = 26
        waveLabel.fontColor = .white
        waveLabel.alpha = 0
        waveLabel.zPosition = 50
        world.addChild(waveLabel)
        ringTexture = SKTexture(image: ShapeArt.ring(diameter: 128, color: UIColor(hex: 0xFACC15), width: 5))
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        layout()
    }

    // MARK: - Layout

    private func layout() {
        guard size.width > 10, size.height > 10 else { return }
        let width = min(size.width - 24, 460)
        laneRect = CGRect(x: (size.width - width) / 2, y: 14, width: width, height: size.height - 24)
        unitScale = max(0.85, min(1.35, width / 380))
        baseY = laneRect.minY + 30 * unitScale
        let top = laneRect.maxY - 14
        unitsPerPoint = CGFloat(laneLength) / max(1, top - baseY)

        background.texture = SKTexture(image: ShapeArt.gradient(
            size: CGSize(width: 8, height: 256),
            top: UIColor(hex: 0x1A1030), bottom: UIColor(hex: 0x070B16)
        ))
        background.size = size
        background.position = .zero

        laneNode.path = UIBezierPath(roundedRect: laneRect, cornerRadius: 22).cgPath
        laneNode.fillColor = UIColor(hex: 0x111A30, alpha: 0.85)
        laneNode.strokeColor = UIColor.white.withAlphaComponent(0.06)
        laneNode.lineWidth = 1

        gridNode.removeAllChildren()
        for step in 1..<10 {
            let lineY = y(for: Double(step) * laneLength / 10)
            let line = SKSpriteNode(color: UIColor.white.withAlphaComponent(step == 5 ? 0.06 : 0.035), size: CGSize(width: laneRect.width - 28, height: 1))
            line.position = CGPoint(x: laneRect.midX, y: lineY)
            gridNode.addChild(line)
        }

        gateNode.texture = SKTexture(image: ShapeArt.gradient(
            size: CGSize(width: 8, height: 64),
            top: UIColor(hex: 0xF97316, alpha: 0.35), bottom: UIColor(hex: 0xF97316, alpha: 0)
        ))
        gateNode.size = CGSize(width: laneRect.width - 8, height: 46)
        gateNode.position = CGPoint(x: laneRect.midX, y: laneRect.maxY - 25)

        holdLine.size = CGSize(width: laneRect.width - 24, height: 2)
        aimOverlay.size = laneRect.size
        aimOverlay.position = laneRect.origin
        aimLabel.position = CGPoint(x: laneRect.midX, y: laneRect.midY)
        waveLabel.position = CGPoint(x: laneRect.midX, y: laneRect.maxY - 70)
        rebuildBastion()
        for (_, sprite) in sprites { sprite.body.setScale(1) }
    }

    private func rebuildBastion() {
        guard laneRect.width > 0 else { return }
        let color = UIColor(hexString: skin.palette.first ?? "#3FA7FF")
        let width = min(laneRect.width * 0.55, 240)
        let height = 46 * unitScale
        bastionNode.texture = SKTexture(image: ShapeArt.bastionImage(style: skin.bastion, width: width, height: height, color: color))
        bastionNode.size = CGSize(width: width, height: height)
        bastionNode.position = CGPoint(x: laneRect.midX, y: laneRect.minY + height / 2 + 2)
        turretNode.position = CGPoint(x: 0, y: height * 0.05)
        turretNode.fillColor = color.withAlphaComponent(0.9)
    }

    func y(for position: Double) -> CGFloat {
        baseY + CGFloat(position) / unitsPerPoint
    }

    private func x(for lateral: Double) -> CGFloat {
        laneRect.midX + CGFloat(lateral) * laneRect.width * 0.36
    }

    private func lanePosition(atY y: CGFloat) -> Double {
        max(0, min(laneLength, Double((y - baseY) * unitsPerPoint)))
    }

    // MARK: - Textures

    private func texture(for type: UnitType) -> SKTexture {
        let look = ShapeArt.look(for: type, skin: skin, scale: unitScale)
        let key = "\(type)-\(skin.id)-\(Int(look.size))"
        if let cached = textures[key] { return cached }
        let texture = SKTexture(image: ShapeArt.image(look))
        textures[key] = texture
        return texture
    }

    private func color(for type: UnitType) -> UIColor {
        switch type {
        case .enemy(let kind): return ShapeArt.enemyColors[kind] ?? .orange
        case .troop:
            return ShapeArt.look(for: type, skin: skin, scale: 1).fill
        }
    }

    // MARK: - Run lifecycle

    func reset(for simulation: BattleSimulation) {
        laneLength = simulation.balance.lane.length
        bastionFront = simulation.balance.bastion.frontPosition
        for (_, sprite) in sprites {
            sprite.body.removeFromParent()
        }
        sprites.removeAll()
        layout()
        render(simulation, events: [])
    }

    // MARK: - Rendering

    func render(_ simulation: BattleSimulation, events: [SimEvent]) {
        guard laneRect.width > 0 else { return }
        let now = CACurrentMediaTime()
        damageBudget = min(14, damageBudget + (now - lastRenderTime) * 12)
        lastRenderTime = now

        for event in events {
            handle(event, simulation: simulation)
        }
        sync(simulation)
    }

    private func sync(_ simulation: BattleSimulation) {
        seen.removeAll(keepingCapacity: true)
        var front: Double = -1
        for unit in simulation.units where unit.alive {
            seen.insert(unit.id)
            let sprite = sprites[unit.id] ?? makeSprite(unit)
            let target = CGPoint(x: x(for: unit.lateral), y: y(for: unit.pos))
            sprite.body.position = target
            if !reduceMotion {
                let flashing = simulation.tick - unit.lastHitTick < 3
                sprite.body.colorBlendFactor = flashing ? 0.75 : 0
            }
            if let bar = sprite.bar, let fill = sprite.barFill {
                let fraction = max(0, min(1, unit.hp / unit.maxHP))
                bar.isHidden = fraction >= 0.999 && !unit.isBoss
                fill.xScale = CGFloat(fraction)
            }
            if let trail = sprite.trail {
                trail.alpha = unit.attacking ? 0 : 0.45
            }
            if unit.side == .player, unit.pos > front { front = unit.pos }
        }
        if sprites.count != seen.count {
            for (id, sprite) in sprites where !seen.contains(id) {
                sprite.body.removeFromParent()
                sprites[id] = nil
            }
        }
        if front > 0 {
            holdLine.position = CGPoint(x: laneRect.midX, y: y(for: front) + 12 * unitScale)
            holdLine.alpha = 0.35
        } else {
            holdLine.alpha = 0
        }
    }

    private func makeSprite(_ unit: SimUnit) -> UnitSprite {
        let body = SKSpriteNode(texture: texture(for: unit.type))
        body.color = .white
        body.colorBlendFactor = 0
        body.zPosition = unit.side == .enemy ? (unit.isBoss ? 12 : 11) : 10
        let sprite = UnitSprite(id: unit.id, type: unit.type, body: body)
        if unit.maxHP >= 100 || unit.isBoss {
            let width = (unit.isBoss ? 56 : 24) * unitScale
            let bar = SKSpriteNode(color: UIColor.black.withAlphaComponent(0.55), size: CGSize(width: width, height: 3))
            bar.position = CGPoint(x: 0, y: body.size.height / 2 + 4)
            bar.zPosition = 1
            let fill = SKSpriteNode(color: unit.side == .enemy ? UIColor(hex: 0xF87171) : UIColor(hex: 0x4ADE80), size: CGSize(width: width, height: 3))
            fill.anchorPoint = CGPoint(x: 0, y: 0.5)
            fill.position = CGPoint(x: -width / 2, y: 0)
            bar.addChild(fill)
            body.addChild(bar)
            bar.isHidden = !unit.isBoss
            sprite.bar = bar
            sprite.barFill = fill
        }
        if unit.side == .player, skin.trail {
            let trail = SKSpriteNode(color: color(for: unit.type).withAlphaComponent(0.5), size: CGSize(width: 3, height: 16 * unitScale))
            trail.position = CGPoint(x: 0, y: -body.size.height / 2 - 6 * unitScale)
            trail.zPosition = -1
            trail.blendMode = .add
            body.addChild(trail)
            sprite.trail = trail
        }
        world.addChild(body)
        sprites[unit.id] = sprite
        if unit.side == .player {
            body.setScale(0.3)
            body.run(.scale(to: 1, duration: 0.18))
        }
        return sprite
    }

    private func handle(_ event: SimEvent, simulation: BattleSimulation) {
        switch event {
        case .died(let id, let type, let pos, let lateral, _):
            let point = CGPoint(x: x(for: lateral), y: y(for: pos))
            burst(at: point, color: color(for: type), count: type == .enemy(.monolith) ? 18 : 7)
            sprites[id]?.body.removeFromParent()
            sprites[id] = nil
        case .attack(let from, let to, let ranged):
            guard ranged, let a = sprites[from]?.body.position, let b = sprites[to]?.body.position else { return }
            let isEnemy: Bool
            if case .enemy? = sprites[from]?.type { isEnemy = true } else { isEnemy = false }
            tracer(from: a, to: b, color: isEnemy ? UIColor(hex: 0xFDBA74) : UIColor(hex: 0x7DD3FC))
            if case .enemy(.monolith)? = sprites[from]?.type { shake(strength: 5) }
        case .turretShot(let target):
            guard let b = sprites[target]?.body.position else { return }
            let a = CGPoint(x: bastionNode.position.x + turretNode.position.x, y: bastionNode.position.y + turretNode.position.y)
            tracer(from: a, to: b, color: UIColor(hex: 0xE2E8F0))
        case .damaged(let id, let amount, let crit):
            guard showDamageNumbers, let sprite = sprites[id], case .enemy = sprite.type else { return }
            if crit || damageBudget >= 1 {
                if !crit { damageBudget -= 1 }
                floatingNumber(amount, at: sprite.body.position, crit: crit)
            }
        case .bastionHit:
            guard !reduceMotion else { return }
            if bastionNode.action(forKey: "hit") == nil {
                bastionNode.run(.sequence([
                    .colorize(with: UIColor(hex: 0xEF4444), colorBlendFactor: 0.7, duration: 0.05),
                    .colorize(withColorBlendFactor: 0, duration: 0.2),
                ]), withKey: "hit")
            }
        case .barrageHit(let pos, let radius):
            ring(at: CGPoint(x: laneRect.midX, y: y(for: pos)), radius: CGFloat(radius) / unitsPerPoint)
            shake(strength: 4)
        case .waveStarted(let wave, let boss):
            showWaveBanner(wave, boss: boss)
        case .bossSpawned:
            shake(strength: 6)
        case .revived:
            ring(at: bastionNode.position, radius: 180 / unitsPerPoint)
        case .abilityCast(let kind, _):
            if kind == .rally {
                for (_, sprite) in sprites where sprite.type.isTroop {
                    sprite.body.run(.sequence([.scale(to: 1.25, duration: 0.1), .scale(to: 1, duration: 0.2)]))
                }
            }
        default:
            break
        }
    }

    // MARK: - Effects

    private func burst(at point: CGPoint, color: UIColor, count: Int) {
        let total = reduceMotion ? max(3, count / 2) : count
        for i in 0..<total {
            let node = particlePool.popLast() ?? SKSpriteNode(color: .white, size: CGSize(width: 4, height: 4))
            node.color = color
            node.alpha = 1
            node.setScale(1)
            node.position = point
            node.zPosition = 20
            node.blendMode = .add
            world.addChild(node)
            let angle = CGFloat(i) / CGFloat(total) * 2 * .pi + CGFloat.random(in: -0.3...0.3)
            let distance = CGFloat.random(in: 14...30) * unitScale
            let move = SKAction.moveBy(x: cos(angle) * distance, y: sin(angle) * distance, duration: 0.35)
            move.timingMode = .easeOut
            node.run(.sequence([
                .group([move, .fadeOut(withDuration: 0.35), .scale(to: 0.3, duration: 0.35)]),
                .run { [weak self, weak node] in
                    guard let node else { return }
                    node.removeFromParent()
                    self?.particlePool.append(node)
                },
            ]))
        }
    }

    private func tracer(from a: CGPoint, to b: CGPoint, color: UIColor) {
        let node = tracerPool.popLast() ?? SKSpriteNode(color: .white, size: CGSize(width: 1, height: 1.5))
        let dx = b.x - a.x
        let dy = b.y - a.y
        node.color = color
        node.size = CGSize(width: max(1, hypot(dx, dy)), height: 1.5)
        node.position = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        node.zRotation = atan2(dy, dx)
        node.alpha = 0.85
        node.zPosition = 15
        node.blendMode = .add
        world.addChild(node)
        node.run(.sequence([
            .fadeOut(withDuration: 0.12),
            .run { [weak self, weak node] in
                guard let node else { return }
                node.removeFromParent()
                self?.tracerPool.append(node)
            },
        ]))
    }

    private func floatingNumber(_ amount: Double, at point: CGPoint, crit: Bool) {
        let label = labelPool.popLast() ?? SKLabelNode(fontNamed: "AvenirNext-Heavy")
        label.text = BigNumber.format(amount.rounded(.up))
        label.fontSize = (crit ? 15 : 11) * unitScale
        label.fontColor = crit ? UIColor(hex: 0xFACC15) : UIColor.white.withAlphaComponent(0.85)
        label.position = CGPoint(x: point.x + CGFloat.random(in: -8...8), y: point.y + 10)
        label.alpha = 1
        label.zPosition = 30
        label.setScale(1)
        world.addChild(label)
        let rise = SKAction.moveBy(x: 0, y: 22 * unitScale, duration: 0.6)
        rise.timingMode = .easeOut
        label.run(.sequence([
            .group([rise, .sequence([.wait(forDuration: 0.3), .fadeOut(withDuration: 0.3)])]),
            .run { [weak self, weak label] in
                guard let label else { return }
                label.removeFromParent()
                self?.labelPool.append(label)
            },
        ]))
    }

    private func ring(at point: CGPoint, radius: CGFloat) {
        guard let ringTexture else { return }
        let node = SKSpriteNode(texture: ringTexture)
        node.position = point
        node.zPosition = 25
        node.size = CGSize(width: radius * 2, height: radius * 2)
        node.setScale(0.2)
        node.blendMode = .add
        world.addChild(node)
        node.run(.sequence([
            .group([.scale(to: 1, duration: 0.25), .sequence([.wait(forDuration: 0.12), .fadeOut(withDuration: 0.3)])]),
            .removeFromParent(),
        ]))
    }

    private func shake(strength: CGFloat) {
        guard !reduceMotion, world.action(forKey: "shake") == nil else { return }
        var actions: [SKAction] = []
        for _ in 0..<5 {
            actions.append(.moveTo(x: CGFloat.random(in: -strength...strength), duration: 0.03))
            actions.append(.moveTo(y: CGFloat.random(in: -strength...strength), duration: 0.03))
        }
        actions.append(.move(to: .zero, duration: 0.04))
        world.run(.sequence(actions), withKey: "shake")
    }

    private func showWaveBanner(_ wave: Int, boss: Bool) {
        waveLabel.removeAllActions()
        waveLabel.text = boss ? String(localized: "Boss wave \(wave)") : String(localized: "Wave \(wave)")
        waveLabel.fontColor = boss ? UIColor(hex: 0xF87171) : .white
        waveLabel.alpha = 0
        waveLabel.setScale(0.9)
        waveLabel.run(.sequence([
            .group([.fadeAlpha(to: 0.9, duration: 0.2), .scale(to: 1, duration: 0.2)]),
            .wait(forDuration: 0.9),
            .fadeOut(withDuration: 0.5),
        ]))
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard aiming, let touch = touches.first else { return }
        let point = touch.location(in: self)
        guard laneRect.insetBy(dx: -20, dy: -20).contains(point) else { return }
        onTapLane?(lanePosition(atY: point.y))
    }
}

private extension UnitType {
    var isTroop: Bool {
        if case .troop = self { return true }
        return false
    }
}
