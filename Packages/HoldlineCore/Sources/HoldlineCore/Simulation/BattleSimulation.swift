import Foundation

/// One run on one lane. Pure Swift, no UI, fixed 30 ticks per second.
/// The same seed and the same inputs always give the same result.
///
/// Positions run along one axis: 0 is the Bastion at the bottom, the lane
/// length (1,000) is where enemies enter at the top.
public final class BattleSimulation {
    public let balance: Balance
    public let setup: RunSetup

    /// Live workshop bonuses. Buying workshop levels mid-run applies at once.
    public var workshop: WorkshopBonuses {
        didSet { refreshBastionCap() }
    }

    /// Ticks per frame chosen by the player (1×, 2×, 3×). Only used to track
    /// how much real time the run took.
    public var speed: Int = 1
    /// Player toggle for auto-cast (only matters once auto-cast is researched).
    public var autoCastEnabled = true
    /// Turn off to skip per-hit events when nothing renders (balancing bot).
    public var emitsDetailedEvents = true

    public private(set) var state: RunState = .running
    public private(set) var tick = 0
    public private(set) var time: Double = 0
    public private(set) var realSeconds: Double = 0
    public private(set) var wave: Int
    public private(set) var units: [SimUnit] = []
    public private(set) var bastionHP: Double = 0
    /// True while an enemy stands inside the Citadel's ward: troops there
    /// fight harder and the barracks send reinforcements faster.
    public private(set) var wardActive = false
    public private(set) var bastionMaxHP: Double = 0
    public private(set) var coins: Double
    public private(set) var stats = RunStats()
    public private(set) var revivesUsed = 0
    public private(set) var aliveTroops = 0
    public private(set) var aliveEnemies = 0
    public private(set) var retreated = false
    /// Waves the player started early by paying coins.
    public private(set) var wavesCalled = 0

    /// Events since the last `drainEvents()`.
    public private(set) var events: [SimEvent] = []

    public let dt: Double
    public var ticksPerSecond: Int { balance.lane.ticksPerSecond }

    private var rng: SeededRandom
    private var nextID = 1
    private var freeSlots: [Int] = []
    private var levels: [InRunUpgradeKind: Int] = [:]
    private var cooldowns: [AbilityKind: Double] = [:]
    private var activeUntil: [AbilityKind: Double] = [:]
    private var spawnTimers: [TroopKind: Double] = [:]
    private let troopKinds: [TroopKind]
    private var pendingSpawns: [(time: Double, kind: EnemyKind)] = []
    private var turretCooldown: Double = 0
    private var enemyOrder: [Int] = []   // alive enemies, lowest position first
    private var troopOrder: [Int] = []   // alive troops, highest position first
    private var startTime: Double = 0
    private var waveStartTime: Double = 0

    public init(balance: Balance, setup: RunSetup) {
        self.balance = balance
        self.setup = setup
        self.workshop = setup.workshop
        self.rng = SeededRandom(seed: setup.seed)
        self.dt = 1.0 / Double(balance.lane.ticksPerSecond)
        self.wave = setup.startWave
        self.coins = setup.workshop.startingCoins
        self.troopKinds = TroopKind.allCases.filter { kind in
            setup.troops.contains(kind) && balance.troopDef(kind).enabled
        }
        units.reserveCapacity(160)
        bastionMaxHP = computedBastionMax()
        bastionHP = bastionMaxHP
        for (index, kind) in troopKinds.enumerated() {
            // Stagger the first spawns so troops don't all appear at once.
            spawnTimers[kind] = 0.5 + Double(index) * 1.5
        }
        beginWave(setup.startWave, at: 0)
    }

    // MARK: - Derived values

    public func level(_ kind: InRunUpgradeKind) -> Int { levels[kind] ?? 0 }

    private func effect(_ kind: InRunUpgradeKind) -> Double {
        let def = balance.inRunDef(kind)
        let level = Double(self.level(kind))
        if let step = def.levelsPerStep, step > 1 {
            return (level / Double(step)).rounded(.down) * def.effectPerLevel
        }
        return level * def.effectPerLevel
    }

    public var troopDamageMultiplier: Double {
        (1 + workshop.troopDamage) * (1 + effect(.troopDamage)) * (1 + workshop.armyPower)
    }

    public var troopHPMultiplier: Double {
        (1 + workshop.troopHP) * (1 + effect(.troopHP)) * (1 + workshop.armyPower)
    }

    public var attackSpeedMultiplier: Double {
        var value = 1 + workshop.attackSpeed
        if isActive(.rally) { value *= 1 + balance.abilityDef(.rally).magnitude }
        return value
    }

    public var spawnSpeedMultiplier: Double { 1 + effect(.spawnSpeed) }

    public var fieldCap: Int {
        balance.lane.fieldCap + workshop.fieldCap + Int(effect(.fieldCap))
    }

    public var bastionRegen: Double {
        balance.bastion.regen + workshop.bastionRegen + effect(.bastionRegen)
    }

    public var turretDamage: Double {
        balance.bastion.turretDamage * (1 + workshop.turretDamage) * (1 + effect(.turretDamage)) * (1 + workshop.citadelPower)
    }

    public var coinMultiplier: Double {
        (1 + workshop.coinsPerKill) * (1 + effect(.coinBonus))
    }

    private func computedBastionMax() -> Double {
        balance.bastion.hp * (1 + workshop.bastionHP) * (1 + effect(.bastionHP)) * (1 + workshop.citadelPower)
    }

    private func refreshBastionCap() {
        let newMax = computedBastionMax()
        if newMax > bastionMaxHP { bastionHP += newMax - bastionMaxHP }
        bastionMaxHP = newMax
        bastionHP = min(bastionHP, bastionMaxHP)
    }

    /// How far the current wave is, 0…1.
    public var waveProgress: Double {
        let elapsed = time - waveStartTime
        return min(1, max(0, elapsed / balance.waves.duration))
    }

    public var isBossWave: Bool { Formulas.isBossWave(wave, balance: balance) }

    // MARK: - Player actions

    public func upgradeCost(_ kind: InRunUpgradeKind) -> Double {
        Formulas.inRunCost(level: level(kind), balance: balance)
    }

    public func isMaxed(_ kind: InRunUpgradeKind) -> Bool {
        guard let max = balance.inRunDef(kind).maxLevel else { return false }
        return level(kind) >= max
    }

    public func canBuy(_ kind: InRunUpgradeKind) -> Bool {
        state == .running && !isMaxed(kind) && coins >= upgradeCost(kind)
    }

    @discardableResult
    public func buy(_ kind: InRunUpgradeKind) -> Bool {
        guard canBuy(kind) else { return false }
        coins -= upgradeCost(kind)
        levels[kind, default: 0] += 1
        stats.upgradesBought += 1
        if kind == .bastionHP { refreshBastionCap() }
        events.append(.upgradeBought(kind))
        return true
    }

    /// Coins to start the next wave now.
    public var nextWaveCost: Double {
        Formulas.nextWaveCost(wave: wave, battlefield: setup.battlefield, balance: balance)
    }

    /// Boss waves can't be skipped; the boss has to be faced.
    public var canCallNextWave: Bool {
        state == .running && !isBossWave && coins >= nextWaveCost
    }

    /// Pays coins to start the next wave at once. Enemies of the current wave
    /// that haven't entered yet don't come; those on the field stay.
    @discardableResult
    public func callNextWave() -> Bool {
        guard canCallNextWave else { return false }
        coins -= nextWaveCost
        pendingSpawns.removeAll()
        wavesCalled += 1
        beginWave(wave + 1, at: time)
        return true
    }

    public func hasAbility(_ kind: AbilityKind) -> Bool {
        setup.abilities.contains(kind) && balance.abilityDef(kind).enabled
    }

    /// Seconds until `kind` can be cast again (0 = ready).
    public func cooldownRemaining(_ kind: AbilityKind) -> Double { cooldowns[kind] ?? 0 }

    public func isActive(_ kind: AbilityKind) -> Bool { (activeUntil[kind] ?? -1) > time }

    public func canCast(_ kind: AbilityKind) -> Bool {
        state == .running && hasAbility(kind) && cooldownRemaining(kind) <= 0
    }

    /// Casts an ability. Barrage lands at `position` (lane units), or on the
    /// best target if `nil`.
    @discardableResult
    public func cast(_ kind: AbilityKind, at position: Double? = nil) -> Bool {
        guard canCast(kind) else { return false }
        let def = balance.abilityDef(kind)
        cooldowns[kind] = def.cooldown
        switch kind {
        case .rally:
            activeUntil[.rally] = time + def.duration
            stats.rallyUses += 1
            events.append(.abilityCast(.rally, pos: nil))
        case .holdFast:
            activeUntil[.holdFast] = time + def.duration
            stats.holdFastUses += 1
            events.append(.abilityCast(.holdFast, pos: nil))
        case .barrage:
            let radius = def.radius ?? 80
            let target = position ?? bestBarrageTarget(radius: radius) ?? balance.bastion.turretRange
            let damage = def.magnitude * troopDamageMultiplier
            for index in units.indices where units[index].alive && units[index].side == .enemy {
                if abs(units[index].pos - target) <= radius {
                    damageEnemy(index, amount: damage, crit: false)
                }
            }
            stats.barrageUses += 1
            events.append(.abilityCast(.barrage, pos: target))
            events.append(.barrageHit(pos: target, radius: radius))
        }
        return true
    }

    /// Ends the run now, keeping everything earned.
    public func retreat() {
        guard state != .finished else { return }
        retreated = true
        state = .finished
    }

    /// Brings the Bastion back to half HP after a defeat and pushes nearby enemies back.
    @discardableResult
    public func revive() -> Bool {
        guard state == .defeated else { return false }
        revivesUsed += 1
        bastionHP = bastionMaxHP * balance.gemPrices.reviveHPFraction
        let pushTo = balance.bastion.frontPosition + 160
        for index in units.indices where units[index].alive && units[index].side == .enemy {
            if units[index].pos < pushTo { units[index].pos = pushTo }
        }
        state = .running
        events.append(.revived)
        return true
    }

    /// Accepts the defeat and ends the run.
    public func endRun() {
        state = .finished
    }

    public var result: RunResult {
        RunResult(
            wave: wave,
            battlefield: setup.battlefield,
            simSeconds: time,
            realSeconds: realSeconds,
            retreated: retreated,
            stats: stats
        )
    }

    public func drainEvents() -> [SimEvent] {
        let drained = events
        events.removeAll(keepingCapacity: true)
        return drained
    }

    public func discardEvents() {
        events.removeAll(keepingCapacity: true)
    }

    // MARK: - Tick

    public func step() {
        guard state == .running else { return }
        // Drop units that died since the last tick (including barrage kills
        // between ticks) before their slots can be reused by new spawns.
        enemyOrder.removeAll { !units[$0].alive }
        troopOrder.removeAll { !units[$0].alive }
        tick += 1
        time += dt
        realSeconds += dt / Double(max(1, speed))

        let duration = balance.waves.duration
        while time >= waveStartTime + duration {
            beginWave(wave + 1, at: waveStartTime + duration)
        }

        while let next = pendingSpawns.first, next.time <= time {
            pendingSpawns.removeFirst()
            spawnEnemy(next.kind)
        }

        runBarracks()
        tickAbilities()
        sortOrders()
        troopsAct()
        enemiesAct()
        turretAct()

        if state == .running {
            bastionHP = min(bastionMaxHP, bastionHP + bastionRegen * dt)
        }
    }

    /// Runs `seconds` of simulation at once (used for demo states and tests).
    public func advance(seconds: Double) {
        let ticks = Int(seconds / dt)
        for _ in 0..<ticks where state == .running {
            step()
        }
    }

    // MARK: - Waves and spawning

    private func beginWave(_ number: Int, at start: Double) {
        wave = number
        waveStartTime = start
        let kinds = Formulas.waveComposition(number, battlefield: setup.battlefield, balance: balance)
        let duration = balance.waves.duration
        let spacing = duration / Double(max(1, kinds.count))
        for (index, kind) in kinds.enumerated() where balance.enemyDef(kind).enabled {
            pendingSpawns.append((start + spacing * (Double(index) + 0.25), kind))
        }
        let boss = Formulas.isBossWave(number, balance: balance)
        if boss, balance.enemyDef(.monolith).enabled {
            pendingSpawns.append((start + balance.waves.bossSpawnDelay, .monolith))
        }
        pendingSpawns.sort { $0.time < $1.time }
        events.append(.waveStarted(wave: number, boss: boss))
    }

    private func allocate(_ unit: SimUnit) -> Int {
        if let slot = freeSlots.popLast() {
            units[slot] = unit
            return slot
        }
        units.append(unit)
        return units.count - 1
    }

    private func spawnEnemy(_ kind: EnemyKind) {
        let def = balance.enemyDef(kind)
        let group = max(1, def.groupSize ?? 1)
        let hp = Formulas.enemyHP(def, wave: wave, battlefield: setup.battlefield, balance: balance)
        let damage = Formulas.enemyDamage(def, wave: wave, battlefield: setup.battlefield, balance: balance)
        let coins = Formulas.enemyCoins(def, wave: wave, balance: balance)
        if !(def.isBoss ?? false), let limit = balance.waves.maxEnemiesOnField,
           aliveEnemies + group > limit, let elite = rearmostEnemy(of: kind) {
            // The field is full: the newcomers join an enemy at the back.
            let count = Double(group)
            units[elite].hp += hp * count
            units[elite].maxHP += hp * count
            units[elite].damage += damage * count
            units[elite].coins += coins * count
            units[elite].merges += group
            return
        }
        for member in 0..<group {
            let id = nextID
            nextID += 1
            let unit = SimUnit(
                id: id,
                type: .enemy(kind),
                side: .enemy,
                pos: balance.lane.enemySpawnPosition + Double(member) * 8,
                lateral: rng.range(-1, 1),
                hp: hp,
                maxHP: hp,
                range: def.range,
                alive: true,
                isBoss: def.isBoss ?? false,
                attacking: false,
                lastHitTick: -100,
                damage: damage,
                attackInterval: def.attackInterval,
                speed: def.speed,
                cooldown: def.attackInterval * 0.5,
                firstHitPending: false,
                firstHitMultiplier: 1,
                splashRadius: 0,
                coins: coins,
                ignoresTroops: def.ignoresTroops ?? false
            )
            let slot = allocate(unit)
            enemyOrder.append(slot)
            aliveEnemies += 1
            events.append(.spawned(id: id, type: .enemy(kind)))
            if unit.isBoss { events.append(.bossSpawned(id: id)) }
        }
    }

    /// The alive non-boss enemy of `kind` farthest from the Citadel.
    private func rearmostEnemy(of kind: EnemyKind) -> Int? {
        for index in enemyOrder.reversed() where units[index].alive && !units[index].isBoss {
            if case .enemy(kind) = units[index].type { return index }
        }
        return nil
    }

    private func spawnTroop(_ kind: TroopKind) {
        let def = balance.troopDef(kind)
        let hp = def.hp * troopHPMultiplier
        let range = kind == .archer ? def.range * (1 + workshop.archerRange) : def.range
        let id = nextID
        nextID += 1
        let unit = SimUnit(
            id: id,
            type: .troop(kind),
            side: .player,
            pos: balance.lane.troopSpawnPosition,
            lateral: rng.range(-1, 1),
            hp: hp,
            maxHP: hp,
            range: range,
            alive: true,
            isBoss: false,
            attacking: false,
            lastHitTick: -100,
            damage: def.damage,
            attackInterval: def.attackInterval,
            speed: def.speed,
            cooldown: 0,
            firstHitPending: def.firstHitMultiplier != nil,
            firstHitMultiplier: def.firstHitMultiplier ?? 1,
            splashRadius: def.splashRadius ?? 0,
            coins: 0,
            ignoresTroops: false
        )
        let slot = allocate(unit)
        troopOrder.append(slot)
        aliveTroops += 1
        stats.troopsSpawned += 1
        events.append(.spawned(id: id, type: .troop(kind)))
    }

    private func runBarracks() {
        let cap = fieldCap
        let speedUp = spawnSpeedMultiplier
        let edge = balance.bastion.wardEdge
        wardActive = balance.bastion.wardRange > 0
            && enemyOrder.contains { units[$0].alive && units[$0].pos <= edge }
        let rush = wardActive ? 1 + balance.bastion.wardSpawnSpeed : 1
        for kind in troopKinds {
            var timer = (spawnTimers[kind] ?? 0) - dt * rush
            if timer <= 0 {
                if aliveTroops < cap {
                    spawnTroop(kind)
                    timer += balance.troopDef(kind).spawnInterval / speedUp
                    if timer < 0 { timer = 0 }
                } else {
                    timer = 0
                }
            }
            spawnTimers[kind] = timer
        }
    }

    // MARK: - Abilities

    private func tickAbilities() {
        for kind in AbilityKind.allCases {
            if let remaining = cooldowns[kind], remaining > 0 {
                cooldowns[kind] = max(0, remaining - dt)
            }
        }
        guard setup.autoCast, autoCastEnabled, aliveEnemies > 0 else { return }
        let front = frontEnemyPosition() ?? .infinity
        let line = (troopOrder.first.map { units[$0].pos }) ?? balance.bastion.frontPosition
        let bossAlive = units.contains { $0.alive && $0.isBoss }

        if canCast(.rally), front - line < 150, aliveEnemies >= 3 || bossAlive {
            cast(.rally)
        }
        if canCast(.barrage) {
            let radius = balance.abilityDef(.barrage).radius ?? 80
            if let target = bestBarrageTarget(radius: radius) {
                let hits = units.reduce(0) { count, unit in
                    count + ((unit.alive && unit.side == .enemy && abs(unit.pos - target) <= radius) ? 1 : 0)
                }
                if hits >= 3 || (bossAlive && hits >= 1) { cast(.barrage, at: target) }
            }
        }
        if canCast(.holdFast), bastionHP < bastionMaxHP * 0.5,
           units.contains(where: { $0.alive && $0.side == .enemy && $0.attacking && $0.pos <= balance.bastion.frontPosition + $0.range + 1 }) {
            cast(.holdFast)
        }
    }

    private func frontEnemyPosition() -> Double? {
        var best: Double?
        for unit in units where unit.alive && unit.side == .enemy {
            if best == nil || unit.pos < best! { best = unit.pos }
        }
        return best
    }

    /// Centre of the stretch of lane holding the most enemies, starting at the front.
    private func bestBarrageTarget(radius: Double) -> Double? {
        guard let front = frontEnemyPosition() else { return nil }
        return front + radius * 0.75
    }

    // MARK: - Combat

    private func sortOrders() {
        // Insertion sort: positions change a little each tick, so the orders
        // are nearly sorted and this stays close to linear.
        if enemyOrder.count > 1 {
            for i in 1..<enemyOrder.count {
                let item = enemyOrder[i]
                let key = units[item].pos
                var j = i - 1
                while j >= 0 && units[enemyOrder[j]].pos > key {
                    enemyOrder[j + 1] = enemyOrder[j]
                    j -= 1
                }
                enemyOrder[j + 1] = item
            }
        }
        if troopOrder.count > 1 {
            for i in 1..<troopOrder.count {
                let item = troopOrder[i]
                let key = units[item].pos
                var j = i - 1
                while j >= 0 && units[troopOrder[j]].pos < key {
                    troopOrder[j + 1] = troopOrder[j]
                    j -= 1
                }
                troopOrder[j + 1] = item
            }
        }
    }

    /// Troops never advance past this point: they hold the line and let enemies
    /// come to them, so the approach stays on screen. Ranged troops stand a
    /// little behind the melee line.
    func holdPosition(forRange range: Double) -> Double {
        let hold = balance.lane.troopHoldPosition
        return range > 60 ? hold - balance.lane.rangedHoldOffset : hold
    }

    /// How far apart two units are sideways, in lane units, when a troop
    /// picks the closest enemy in range.
    private static let lateralSpan = 120.0

    /// The enemy a troop attacks: the closest one in range, counting the
    /// sideways offset too, so troops spread their fire instead of all
    /// hitting the frontmost enemy. Nil when no enemy is in range.
    private func targetInRange(for index: Int, from front: Int) -> Int? {
        let pos = units[index].pos
        let range = units[index].range
        let lateral = units[index].lateral
        var best: Int?
        var bestScore = Double.infinity
        var k = front
        while k < enemyOrder.count {
            let candidate = enemyOrder[k]
            k += 1
            guard units[candidate].alive else { continue }
            let distance = units[candidate].pos - pos
            if distance > range { break }
            guard distance >= -range else { continue }
            let score = abs(distance) + abs(units[candidate].lateral - lateral) * Self.lateralSpan
            if score < bestScore {
                bestScore = score
                best = candidate
            }
        }
        return best
    }

    /// True when a troop stands inside the Citadel's ward.
    private func inWard(_ index: Int) -> Bool {
        balance.bastion.wardRange > 0 && units[index].pos <= balance.bastion.wardEdge
    }

    private func troopsAct() {
        let speedFactor = attackSpeedMultiplier
        var front = 0
        for index in troopOrder {
            guard units[index].alive else { continue }
            if units[index].cooldown > 0 { units[index].cooldown -= dt }
            while front < enemyOrder.count && !units[enemyOrder[front]].alive { front += 1 }
            let hold = holdPosition(forRange: units[index].range)

            guard front < enemyOrder.count else {
                units[index].attacking = false
                units[index].targetID = -1
                if units[index].pos < hold {
                    units[index].pos = min(hold, units[index].pos + units[index].speed * dt)
                }
                continue
            }

            let inRange = targetInRange(for: index, from: front)
            let target = inRange ?? enemyOrder[front]
            let distance = units[target].pos - units[index].pos
            let range = units[index].range
            if inRange != nil {
                units[index].attacking = true
                units[index].targetID = units[target].id
                if units[index].cooldown <= 0 {
                    troopAttack(index, target: target)
                    units[index].cooldown += units[index].attackInterval / speedFactor
                    if units[index].cooldown < 0 { units[index].cooldown = 0 }
                }
            } else {
                units[index].attacking = false
                units[index].targetID = -1
                let step = min(units[index].speed * dt, abs(distance) - range * 0.9)
                if distance > 0 {
                    // Walk up to the hold line at most; a troop already past it stays put.
                    let limit = max(hold, units[index].pos)
                    units[index].pos = min(limit, units[index].pos + step)
                } else {
                    units[index].pos -= step
                }
            }
        }
    }

    private func troopAttack(_ index: Int, target: Int) {
        var damage = units[index].damage * troopDamageMultiplier
        if inWard(index) { damage *= 1 + balance.bastion.wardDamageBonus }
        var crit = false
        if rng.chance(workshop.critChance) {
            damage *= 2
            crit = true
        }
        if units[index].firstHitPending {
            damage *= units[index].firstHitMultiplier
            units[index].firstHitPending = false
        }
        if emitsDetailedEvents {
            events.append(.attack(from: units[index].id, to: units[target].id, ranged: units[index].range > 60))
        }
        let splash = units[index].splashRadius
        if splash > 0 {
            let center = units[target].pos
            for other in enemyOrder where units[other].alive && abs(units[other].pos - center) <= splash {
                damageEnemy(other, amount: damage, crit: crit)
            }
        } else {
            damageEnemy(target, amount: damage, crit: crit)
        }
    }

    private func damageEnemy(_ index: Int, amount: Double, crit: Bool) {
        guard units[index].alive else { return }
        units[index].hp -= amount
        units[index].lastHitTick = tick
        stats.damageDealt += amount
        if emitsDetailedEvents {
            events.append(.damaged(id: units[index].id, amount: amount, crit: crit))
        }
        if units[index].hp <= 0 { killEnemy(index) }
    }

    private func killEnemy(_ index: Int) {
        units[index].alive = false
        aliveEnemies -= 1
        var earned = units[index].coins * coinMultiplier
        if units[index].isBoss {
            earned *= 1 + workshop.bossBounty
            stats.bossKills += 1
        }
        coins += earned
        stats.coinsEarned += earned
        stats.kills += 1
        let unit = units[index]
        events.append(.died(id: unit.id, type: unit.type, pos: unit.pos, lateral: unit.lateral, coins: earned))
        freeSlots.append(index)
    }

    private func enemiesAct() {
        let bastionFront = balance.bastion.frontPosition
        var wallSlots = balance.bastion.wallAttackers
        var troopPointer = 0
        for index in enemyOrder {
            guard state == .running else { return }
            guard units[index].alive else { continue }
            if units[index].cooldown > 0 { units[index].cooldown -= dt }

            let pos = units[index].pos
            let range = units[index].range
            // The nearest troop ahead blocks the way; the one to attack is the
            // closest in range counting the sideways offset, so a crowd spreads
            // its blows instead of all hitting the same troop.
            var target: Int?
            if !units[index].ignoresTroops {
                var k = troopPointer
                while k < troopOrder.count {
                    let candidate = troopOrder[k]
                    if !units[candidate].alive {
                        if k == troopPointer { troopPointer += 1 }
                        k += 1
                        continue
                    }
                    if units[candidate].pos <= pos + 1 { break }
                    k += 1
                }
                if k < troopOrder.count {
                    target = troopOrder[k]
                    var bestScore = Double.infinity
                    let lateral = units[index].lateral
                    while k < troopOrder.count {
                        let candidate = troopOrder[k]
                        k += 1
                        guard units[candidate].alive else { continue }
                        let distance = pos - units[candidate].pos
                        if distance > range { break }
                        let score = distance + abs(units[candidate].lateral - lateral) * Self.lateralSpan
                        if score < bestScore {
                            bestScore = score
                            target = candidate
                        }
                    }
                }
            }

            if let blocker = target, let ratio = balance.waves.trampleRatio,
               units[index].damage >= units[blocker].maxHP * ratio {
                // Far too strong to be held: the troop falls in passing.
                if pos - units[blocker].pos <= range, units[index].cooldown <= 0 {
                    damageTroop(blocker, amount: units[index].damage)
                    units[index].cooldown += units[index].attackInterval
                    if units[index].cooldown < 0 { units[index].cooldown = 0 }
                }
                target = nil
            }
            if let target, pos - units[target].pos <= range {
                units[index].attacking = true
                units[index].targetID = units[target].id
                if units[index].cooldown <= 0 {
                    damageTroop(target, amount: units[index].damage)
                    if emitsDetailedEvents {
                        events.append(.attack(from: units[index].id, to: units[target].id, ranged: range > 60))
                    }
                    units[index].cooldown += units[index].attackInterval
                    if units[index].cooldown < 0 { units[index].cooldown = 0 }
                }
            } else if pos - bastionFront <= range {
                units[index].attacking = true
                units[index].targetID = -1
                // The nearest enemies take the places at the wall; the rest
                // wait and only add some pressure.
                var share = 1.0
                if wallSlots > 0 {
                    wallSlots -= 1
                } else {
                    share = balance.bastion.wallQueueDamage
                    guard share > 0 else { continue }
                }
                if units[index].cooldown <= 0 {
                    damageBastion(units[index].damage * share)
                    units[index].cooldown += units[index].attackInterval
                    if units[index].cooldown < 0 { units[index].cooldown = 0 }
                }
            } else {
                units[index].attacking = false
                units[index].targetID = -1
                var stop = bastionFront + range * 0.9
                if let target { stop = max(stop, units[target].pos + range * 0.9) }
                units[index].pos = max(stop, pos - units[index].speed * dt)
            }
        }
    }

    private func damageTroop(_ index: Int, amount: Double) {
        guard units[index].alive else { return }
        if case .troop(.shield) = units[index].type, rng.chance(workshop.shieldBlock) {
            if emitsDetailedEvents { events.append(.blocked(id: units[index].id)) }
            return
        }
        let taken = inWard(index) ? amount * (1 - balance.bastion.wardDamageReduction) : amount
        units[index].hp -= taken
        units[index].lastHitTick = tick
        if units[index].hp <= 0 {
            units[index].alive = false
            aliveTroops -= 1
            stats.troopsLost += 1
            let unit = units[index]
            events.append(.died(id: unit.id, type: unit.type, pos: unit.pos, lateral: unit.lateral, coins: 0))
            freeSlots.append(index)
        }
    }

    private func damageBastion(_ amount: Double) {
        var damage = amount * balance.bastion.damageTaken
        if isActive(.holdFast) { damage *= 1 - balance.abilityDef(.holdFast).magnitude }
        bastionHP -= damage
        events.append(.bastionHit(amount: damage))
        if bastionHP <= 0 {
            bastionHP = 0
            state = .defeated
            events.append(.defeated)
        }
    }

    private func turretAct() {
        guard state == .running else { return }
        if turretCooldown > 0 { turretCooldown -= dt }
        guard turretCooldown <= 0 else { return }
        // The nearest enemies in range, up to the crystal's target count.
        var targets: [Int] = []
        for index in enemyOrder where units[index].alive {
            if units[index].pos > balance.bastion.turretRange { break }
            targets.append(index)
            if targets.count == balance.bastion.turretTargets { break }
        }
        guard !targets.isEmpty else { return }
        turretCooldown += balance.bastion.turretInterval
        if turretCooldown < 0 { turretCooldown = 0 }
        let killsBefore = stats.kills
        for target in targets {
            if emitsDetailedEvents { events.append(.turretShot(target: units[target].id)) }
            damageEnemy(target, amount: turretDamage, crit: false)
        }
        if stats.kills > killsBefore { stats.turretKills += stats.kills - killsBefore }
    }
}
