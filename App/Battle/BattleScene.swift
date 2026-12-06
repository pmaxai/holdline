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
    private let runeCircle = SKSpriteNode()
    private let motes = SKEmitterNode()
    private let bastionNode = SKSpriteNode()
    private let turretNode = SKSpriteNode()
    private let holdLine = SKSpriteNode()
    private let wardZone = SKSpriteNode()
    private let aimOverlay = SKSpriteNode(color: UIColor(hex: 0xFACC15, alpha: 0.08), size: .zero)
    private let aimLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let waveLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")

    private var laneRect = CGRect.zero
    private var baseY: CGFloat = 0
    private var unitsPerPoint: CGFloat = 1
    private var unitScale: CGFloat = 1
    private var laneLength: Double = 1000
    private var bastionFront: Double = 30
    private var wardEdge: Double = 0
    /// Most a troop leans towards its target (60°).
    private let maxTilt: CGFloat = .pi / 3

    private final class UnitSprite {
        let id: Int
        let type: UnitType
        let body: SKSpriteNode
        var bar: SKSpriteNode?
        var barFill: SKSpriteNode?
        var trail: SKSpriteNode?
        /// Enemies merged into this one (elites look bigger).
        var merges = 0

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
    private var dotTexture: SKTexture?
    private var boltTexture: SKTexture?
    private var damageBudget = 10.0
    private var lastRenderTime: TimeInterval = CACurrentMediaTime()
    private var seen = Set<Int>()

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = UIColor(hex: 0x0D0820)
        anchorPoint = .zero
        addChild(background)
        background.zPosition = -10
        background.anchorPoint = .zero
        addChild(world)
        world.addChild(laneNode)
        world.addChild(runeCircle)
        world.addChild(gridNode)
        world.addChild(gateNode)
        world.addChild(motes)
        world.addChild(bastionNode)
        world.addChild(holdLine)
        world.addChild(wardZone)
        wardZone.zPosition = -1.5
        wardZone.alpha = 0
        wardZone.blendMode = .add
        laneNode.zPosition = -5
        runeCircle.zPosition = -4.5
        gridNode.zPosition = -4
        gateNode.zPosition = -3
        motes.zPosition = -2.5
        bastionNode.zPosition = 5
        holdLine.zPosition = -2
        holdLine.alpha = 0
        holdLine.blendMode = .add
        turretNode.zPosition = 6
        turretNode.blendMode = .add
        bastionNode.addChild(turretNode)
        aimOverlay.zPosition = 40
        aimOverlay.isHidden = true
        aimOverlay.anchorPoint = .zero
        world.addChild(aimOverlay)
        aimLabel.fontSize = 15
        aimLabel.fontColor = UIColor(hex: 0xFACC15)
        aimLabel.text = String(localized: "Tap the lane to call down the Starfall")
        aimLabel.zPosition = 41
        aimLabel.isHidden = true
        world.addChild(aimLabel)
        waveLabel.fontSize = 26
        waveLabel.fontColor = .white
        waveLabel.alpha = 0
        waveLabel.zPosition = 50
        world.addChild(waveLabel)
        ringTexture = SKTexture(image: ShapeArt.ring(diameter: 128, color: UIColor(hex: 0xFDE68A), width: 4))
        let dot = SKTexture(image: ShapeArt.softDot(diameter: 24))
        dotTexture = dot
        boltTexture = SKTexture(image: ShapeArt.boltImage(length: 28, thickness: 6))
        turretNode.texture = dot
        configureMotes(texture: dot)
    }

    /// Void motes drifting down out of the rift.
    private func configureMotes(texture: SKTexture) {
        motes.particleTexture = texture
        motes.particleBirthRate = 7
        motes.particleLifetime = 2.6
        motes.particleLifetimeRange = 1
        motes.emissionAngle = -.pi / 2
        motes.emissionAngleRange = 0.5
        motes.particleSpeed = 26
        motes.particleSpeedRange = 14
        motes.particleAlpha = 0.85
        motes.particleAlphaSpeed = -0.32
        motes.particleScale = 0.28
        motes.particleScaleRange = 0.16
        motes.particleScaleSpeed = -0.06
        motes.particleColor = UIColor(hex: 0xE879F9)
        motes.particleColorBlendFactor = 1
        motes.particleBlendMode = .add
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

        background.texture = SKTexture(image: ShapeArt.sky(size: size))
        background.size = size
        background.position = .zero

        laneNode.path = UIBezierPath(roundedRect: laneRect, cornerRadius: 22).cgPath
        laneNode.fillColor = UIColor(hex: 0x140C2C, alpha: 0.72)
        laneNode.strokeColor = UIColor(hex: 0xA78BFA, alpha: 0.16)
        laneNode.lineWidth = 1

        // A slowly turning summoning circle in the middle of the lane.
        let circleSize = min(laneRect.width * 0.9, laneRect.height * 0.5)
        runeCircle.texture = SKTexture(image: ShapeArt.runeCircle(diameter: 256, color: UIColor(hex: 0xA78BFA)))
        runeCircle.size = CGSize(width: circleSize, height: circleSize)
        runeCircle.position = CGPoint(x: laneRect.midX, y: y(for: laneLength * 0.45))
        runeCircle.alpha = 0.09
        if !reduceMotion, runeCircle.action(forKey: "turn") == nil {
            runeCircle.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 140)), withKey: "turn")
        }

        // Small rune marks at the lane edges instead of grid lines.
        gridNode.removeAllChildren()
        for step in 1..<10 {
            let markY = y(for: Double(step) * laneLength / 10)
            for side in [-1.0, 1.0] as [CGFloat] {
                let mark = SKSpriteNode(color: UIColor(hex: 0xA78BFA, alpha: step == 5 ? 0.35 : 0.2), size: CGSize(width: 4, height: 4))
                mark.zRotation = .pi / 4
                mark.position = CGPoint(x: laneRect.midX + side * (laneRect.width / 2 - 10), y: markY)
                gridNode.addChild(mark)
            }
        }

        // The void rift where enemies come through.
        let riftWidth = laneRect.width * 0.82
        let riftHeight = 30 * unitScale
        let riftImage = ShapeArt.riftImage(width: riftWidth, height: riftHeight)
        gateNode.texture = SKTexture(image: riftImage)
        gateNode.size = riftImage.size
        gateNode.position = CGPoint(x: laneRect.midX, y: y(for: laneLength) + 4)
        if !reduceMotion, gateNode.action(forKey: "pulse") == nil {
            let pulse = SKAction.sequence([
                .group([.scaleY(to: 1.12, duration: 1.4), .fadeAlpha(to: 1, duration: 1.4)]),
                .group([.scaleY(to: 0.94, duration: 1.4), .fadeAlpha(to: 0.85, duration: 1.4)]),
            ])
            pulse.timingMode = .easeInEaseOut
            gateNode.run(.repeatForever(pulse), withKey: "pulse")
        }
        motes.position = gateNode.position
        motes.particlePositionRange = CGVector(dx: riftWidth * 0.7, dy: 4)
        motes.particleBirthRate = reduceMotion ? 2 : 7

        let wardColor = UIColor(hexString: skin.palette.first ?? "#5EEAD4")
        holdLine.texture = SKTexture(image: ShapeArt.wardImage(width: laneRect.width - 24, color: wardColor))
        holdLine.size = CGSize(width: laneRect.width - 24, height: 14)
        aimOverlay.size = laneRect.size
        aimOverlay.position = laneRect.origin
        aimLabel.position = CGPoint(x: laneRect.midX, y: laneRect.midY)
        waveLabel.position = CGPoint(x: laneRect.midX, y: laneRect.maxY - 70)
        rebuildBastion()
        for (_, sprite) in sprites { sprite.body.setScale(1) }
    }

    private func layoutWard(color: UIColor) {
        guard wardEdge > bastionFront, laneRect.width > 24 else {
            wardZone.isHidden = true
            return
        }
        let bottom = y(for: bastionFront)
        let top = y(for: wardEdge)
        let size = CGSize(width: laneRect.width - 12, height: top - bottom)
        wardZone.texture = SKTexture(image: ShapeArt.wardZoneImage(width: size.width, height: size.height, color: color))
        wardZone.size = size
        wardZone.position = CGPoint(x: laneRect.midX, y: (top + bottom) / 2)
        wardZone.isHidden = false
    }

    private func rebuildBastion() {
        guard laneRect.width > 0 else { return }
        let color = UIColor(hexString: skin.palette.first ?? "#5EEAD4")
        let width = min(laneRect.width * 0.6, 250)
        let height = 58 * unitScale
        bastionNode.texture = SKTexture(image: ShapeArt.citadelImage(style: skin.bastion, width: width, height: height, color: color))
        bastionNode.size = CGSize(width: width, height: height)
        bastionNode.position = CGPoint(x: laneRect.midX, y: laneRect.minY + height / 2 - 2)
        // The crystal's spark that fires at enemies, at the top of the tallest crystal.
        turretNode.size = CGSize(width: 14 * unitScale, height: 14 * unitScale)
        turretNode.color = color
        turretNode.colorBlendFactor = 0.5
        turretNode.position = CGPoint(x: 0, y: height * 0.42)
        if !reduceMotion, turretNode.action(forKey: "glow") == nil {
            turretNode.run(.repeatForever(.sequence([.fadeAlpha(to: 0.55, duration: 0.9), .fadeAlpha(to: 1, duration: 0.9)])), withKey: "glow")
        }
        if holdLine.texture != nil, laneRect.width > 24 {
            holdLine.texture = SKTexture(image: ShapeArt.wardImage(width: laneRect.width - 24, color: color))
            layoutWard(color: color)
        }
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
        case .enemy(let kind): return ShapeArt.enemyColors[kind] ?? .magenta
        case .troop:
            return ShapeArt.look(for: type, skin: skin, scale: 1).color
        }
    }

    // MARK: - Run lifecycle

    func reset(for simulation: BattleSimulation) {
        laneLength = simulation.balance.lane.length
        bastionFront = simulation.balance.bastion.frontPosition
        wardEdge = simulation.balance.bastion.wardRange > 0 ? simulation.balance.bastion.wardEdge : 0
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
            if unit.merges != sprite.merges {
                // Elites grow with every enemy that joins them.
                sprite.merges = unit.merges
                let scale = CGFloat(min(1.9, 1 + 0.22 * log2(1 + Double(unit.merges))))
                sprite.body.removeAction(forKey: "elite")
                sprite.body.run(.scale(to: scale, duration: reduceMotion ? 0 : 0.25), withKey: "elite")
                sprite.bar?.isHidden = false
            }
            if unit.side == .player {
                if unit.pos > front { front = unit.pos }
                tilt(sprite, towards: unit.attacking ? unit.targetID : -1, from: target)
            }
        }
        // The ward lights up while enemies are inside it.
        let wardTarget: CGFloat = simulation.wardActive ? 0.85 + (reduceMotion ? 0 : 0.15 * sin(CACurrentMediaTime() * 3)) : 0
        wardZone.alpha += (wardTarget - wardZone.alpha) * 0.12
        if sprites.count != seen.count {
            for (id, sprite) in sprites where !seen.contains(id) {
                sprite.body.removeFromParent()
                sprites[id] = nil
            }
        }
        if front > 0 {
            holdLine.position = CGPoint(x: laneRect.midX, y: y(for: front) + 14 * unitScale)
            let shimmer = reduceMotion ? 0 : 0.12 * sin(CACurrentMediaTime() * 2.4)
            holdLine.alpha = 0.62 + shimmer
        } else {
            holdLine.alpha = 0
        }
    }

    /// Leans a troop towards the enemy it attacks (up to 60°) and back
    /// upright when it walks; the health bar stays level.
    private func tilt(_ sprite: UnitSprite, towards targetID: Int, from point: CGPoint) {
        var goal: CGFloat = 0
        if targetID >= 0, let target = sprites[targetID]?.body.position {
            let dx = target.x - point.x
            let dy = target.y - point.y
            if dx * dx + dy * dy > 1 {
                goal = max(-maxTilt, min(maxTilt, -atan2(dx, dy)))
            }
        }
        let current = sprite.body.zRotation
        let next = reduceMotion ? goal : current + (goal - current) * 0.25
        guard abs(next - current) > 0.001 else { return }
        sprite.body.zRotation = next
        sprite.bar?.zRotation = -next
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
            let fill = SKSpriteNode(color: unit.side == .enemy ? UIColor(hex: 0xF472B6) : UIColor(hex: 0x5EEAD4), size: CGSize(width: width, height: 3))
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
            tracer(from: a, to: b, color: isEnemy ? UIColor(hex: 0xF0ABFC) : UIColor(hex: 0x99F6E4))
            if case .enemy(.monolith)? = sprites[from]?.type { shake(strength: 5) }
        case .turretShot(let target):
            guard let b = sprites[target]?.body.position else { return }
            let a = CGPoint(x: bastionNode.position.x + turretNode.position.x, y: bastionNode.position.y + turretNode.position.y)
            tracer(from: a, to: b, color: UIColor(hex: 0xE0F2FE))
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
            let point = CGPoint(x: laneRect.midX, y: y(for: pos))
            starfall(at: point, radius: CGFloat(radius) / unitsPerPoint)
            ring(at: point, radius: CGFloat(radius) / unitsPerPoint)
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
        let size = 9 * unitScale
        for i in 0..<total {
            let node = particlePool.popLast() ?? SKSpriteNode(texture: dotTexture)
            node.texture = dotTexture
            node.size = CGSize(width: size, height: size)
            node.color = color
            node.colorBlendFactor = 1
            node.alpha = 1
            node.setScale(1)
            node.position = point
            node.zPosition = 20
            node.blendMode = .add
            world.addChild(node)
            let angle = CGFloat(i) / CGFloat(total) * 2 * .pi + CGFloat.random(in: -0.3...0.3)
            let distance = CGFloat.random(in: 12...28) * unitScale
            let move = SKAction.moveBy(x: cos(angle) * distance, y: sin(angle) * distance, duration: 0.4)
            move.timingMode = .easeOut
            node.run(.sequence([
                .group([move, .fadeOut(withDuration: 0.4), .scale(to: 0.2, duration: 0.4)]),
                .run { [weak self, weak node] in
                    guard let node else { return }
                    node.removeFromParent()
                    self?.particlePool.append(node)
                },
            ]))
        }
    }

    /// A magic bolt flying from `a` to `b`.
    private func tracer(from a: CGPoint, to b: CGPoint, color: UIColor) {
        let node = tracerPool.popLast() ?? SKSpriteNode(texture: boltTexture)
        node.texture = boltTexture
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = min(28 * unitScale, max(10, hypot(dx, dy) * 0.5))
        node.size = CGSize(width: length, height: 5 * unitScale)
        node.color = color
        node.colorBlendFactor = 1
        node.position = a
        node.zRotation = atan2(dy, dx)
        node.alpha = 0.95
        node.zPosition = 15
        node.blendMode = .add
        world.addChild(node)
        let travel = SKAction.move(to: b, duration: 0.12)
        node.run(.sequence([
            travel,
            .fadeOut(withDuration: 0.06),
            .run { [weak self, weak node] in
                guard let node else { return }
                node.removeFromParent()
                self?.tracerPool.append(node)
            },
        ]))
    }

    /// Stars streaking down onto the Starfall's target.
    private func starfall(at point: CGPoint, radius: CGFloat) {
        let count = reduceMotion ? 3 : 7
        for _ in 0..<count {
            let target = CGPoint(x: point.x + CGFloat.random(in: -radius...radius) * 0.7, y: point.y + CGFloat.random(in: -radius...radius) * 0.4)
            let start = CGPoint(x: target.x + CGFloat.random(in: -20...20), y: target.y + 140 * unitScale)
            let node = SKSpriteNode(texture: boltTexture)
            node.size = CGSize(width: 34 * unitScale, height: 6 * unitScale)
            node.color = UIColor(hex: 0xFDE68A)
            node.colorBlendFactor = 1
            node.blendMode = .add
            node.zPosition = 26
            node.position = start
            node.zRotation = atan2(target.y - start.y, target.x - start.x)
            node.alpha = 0
            world.addChild(node)
            let fall = SKAction.move(to: target, duration: 0.22)
            fall.timingMode = .easeIn
            node.run(.sequence([
                .wait(forDuration: Double.random(in: 0...0.12)),
                .fadeIn(withDuration: 0.02),
                fall,
                .fadeOut(withDuration: 0.08),
                .removeFromParent(),
            ]))
        }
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
        waveLabel.fontColor = boss ? UIColor(hex: 0xF472B6) : UIColor(hex: 0xE0E7FF)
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
