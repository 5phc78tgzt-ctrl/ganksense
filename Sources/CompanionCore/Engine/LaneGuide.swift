import Foundation

/// Local observations are made by the player. The Live Client feed contains no
/// visibility, player coordinates, ward coordinates or lane occupancy.
package enum LaneMark: String, CaseIterable, Sendable {
    case missingTop = "Missing top", missingMid = "Missing mid", missingBot = "Missing bot", back = "Back", wardGone = "Ward removed"
    case top = "Top", mid = "Mid", bot = "Bot", missing = "Missing", ward = "Ward", clear = "Clear"
}

package struct LaneGuide: Equatable, Sendable {
    package let stance: String
    package let reason: String
    package let wards: [String]
    package let controlWard: String?
    package let notes: [String]
    package let caution: Bool
    package let focus: String?
    package let roleLine: String?

    package init(stance: String, reason: String, wards: [String], notes: [String], caution: Bool, focus: String? = nil, roleLine: String? = nil,
                 controlWard: String? = nil) {
        self.stance = stance
        self.reason = reason
        self.wards = wards
        self.controlWard = controlWard
        self.notes = notes
        self.caution = caution
        self.focus = focus
        self.roleLine = roleLine
    }
}

package struct LaneNotebook {
    private var sighting: (lane: LaneMark, time: Double)?
    private var missing: Double?
    private var missingLane = ""
    private var ward: Double?
    private var lowHealth = false
    private var highHealth = false
    private var levelGap = 0
    private var levelSince = 0.0
    private var lastStance: (name: String, reason: String, cautious: Bool, since: Double)?

    package init() {}

    package mutating func mark(_ mark: LaneMark, now: Double) {
        guard (0.01...86400).contains(now) else { return }
        switch mark {
        case .top, .mid, .bot: sighting = (mark, now)
        case .missing:
            missing = missing == nil ? now : nil
            missingLane = ""
        case .missingTop, .missingMid, .missingBot:
            missing = now
            missingLane = String(mark.rawValue.dropFirst(8)).capitalized + " · "
        case .back: missing = nil
        case .wardGone: ward = nil
        case .ward: ward = now
        case .clear: self = LaneNotebook()
        }
    }

    mutating func clearSightings(through death: Double) {
        if let sighting, sighting.time <= death { self.sighting = nil }
    }

    /// Keep activity and map evidence independent. A newer kill without a
    /// location cannot move or erase the player's manual sighting.
    package func indicator(_ game: LiveGameSnapshot, event: JunglerStatus?) -> JunglerStatus? {
        guard game.isSummonersRift || game.isPracticeTool, game.me != nil,
              let now = game.gameData?.gameTime, (0.01...86400).contains(now) else { return nil }
        let enemy = JunglerTracker.enemyJungler(in: game)
        let name = enemy?.championName ?? ""
        if let seen = sighting, enemy?.isDead != true, event?.isDead != true,
           seen.time >= (event?.locationTime ?? 0), (0..<90).contains(now - seen.time) {
            var line = JunglerStatus(champion: name, state: .marked(seen.lane.rawValue))
            line.eventTime = seen.time
            let age = Int(now - seen.time)
            line.ageSeconds = age
            if var activity = event, (activity.eventTime ?? 0) > seen.time, let caption = line.locationCaption {
                activity.priorLocation = .init(caption: caption, time: seen.time, age: age)
                return activity
            }
            return line
        }
        return event ?? JunglerStatus(champion: name, state: .noReport)
    }

    package mutating func guide(_ game: LiveGameSnapshot, lead: GoldLead?, jungler: JunglerStatus?,
                                objective: String?, support: Bool, objectiveSeconds: Int? = nil,
                                wardCost: Int? = nil, prioritizeItem: Bool = false) -> LaneGuide? {
        guard game.isSummonersRift || game.isPracticeTool, let me = game.me,
              let now = game.gameData?.gameTime, (0.01...86400).contains(now) else { return nil }
        let role = me.position.flatMap(Role.init(livePosition:))
        let lane: LaneMark? = switch role {
        case .top: .top
        case .mid: .mid
        case .adc, .support: .bot
        default: nil
        }
        var notes = [String]()
        var danger = jungler?.laneEvent != nil
        if let seen = sighting {
            let age = now - seen.time
            if age < 0 || age >= 90 || jungler?.isDead == true ||
                JunglerTracker.enemyJungler(in: game)?.isDead == true || (jungler?.locationTime ?? 0) > seen.time {
                sighting = nil
            } else {
                let near = lane == seen.lane && age < 10
                danger = danger || near
                notes.append("Your JG mark · \(seen.lane.rawValue) · \(Int(age))s ago" + (near ? " · Check lane" : ""))
            }
        }
        if let start = missing {
            let age = now - start
            if age < 0 || age >= 30 { missing = nil }
            else {
                notes.append(missingLane + (age < 5 ? "Missing marked · \(Int(age))s" : "Still missing? Ping missing · \(Int(age))s"))
                danger = true
            }
        }
        if let start = ward {
            if now < start || now - start >= 7 { ward = nil }
            else { notes.append("Ward marked · Ping enemy vision now") }
        }
        let stats = game.activePlayer?.championStats
        var hp: Double?
        if let health = stats?.currentHealth, let maxHP = stats?.maxHealth, maxHP > 0,
           health > 0, health <= maxHP { hp = health / maxHP }
        if !game.localPlayerDead, let hp, hp <= 0.25, let option = DefensiveTools.lowHealth(me) {
            notes.insert(option, at: 0)
        }
        let enemies = game.enemies
        let opponents = enemies.filter { role != nil && $0.position.flatMap(Role.init(livePosition:)) == role }
        let opponent = opponents.count == 1 ? opponents.first : nil
        let allies = game.allies + [me]
        let fewer = allies.count == 5 && enemies.count == 5 &&
            allies.filter { !$0.isDead }.count < enemies.filter { !$0.isDead }.count
        // Bot quest boots can be absent from the live inventory. Prefer CS and levels there.
        let laneGold = role == .adc || now >= 840 ? 0 : (lead?.lane ?? 0)
        let difference = (1...30).contains(me.level) && (1...30).contains(opponent?.level ?? 0)
            ? me.level - (opponent?.level ?? me.level) : 0
        // Display heuristics for League lanes. A transient one-level lead is often just one wave.
        if difference != levelGap || now < levelSince { levelGap = difference; levelSince = now }
        let level = now < 840 && (abs(difference) >= 2 || now - levelSince >= 10) ? difference : 0
        lowHealth = hp.map { $0 < (lowHealth ? 0.48 : 0.38) } ?? false
        highHealth = hp.map { $0 >= (highHealth ? 0.68 : 0.78) } ?? false
        var stance: String
        var reason: String
        var cautious = true
        if game.localPlayerDead {
            stance = "Reset"; reason = "Plan the next safe route after respawn"
        } else if danger {
            stance = "Play safe"; reason = "Check your flank before pushing"
        } else if lowHealth {
            stance = "Play safe"; reason = "Low health · Give up exposed trades"
        } else if fewer || laneGold <= -650 || level < 0 {
            stance = "Play safe"
            reason = fewer ? "Fewer allies alive · Wait for help" :
                (level < 0 ? "Down a level · Avoid extended trades" : "Behind in lane item value")
        } else if now < 840, highHealth, opponent != nil, laneGold >= 650 || level > 0 {
            stance = "Look for pressure"
            reason = "Lane advantage · Trade only with vision and backup"
            cautious = false
        } else {
            stance = "Play balanced"; reason = "Check the wave and vision before trading"
            cautious = false
        }
        if let last = lastStance, (0..<5).contains(now - last.since), !danger, !lowHealth,
           !fewer, !game.localPlayerDead, last.name != "Reset", last.name != stance,
           stance != "Play safe", now < 840 {
            (stance, reason, cautious) = (last.name, last.reason, last.cautious)
        } else if lastStance?.name != stance || now < (lastStance?.since ?? 0) {
            lastStance = (stance, reason, cautious, now)
        }
        let wards: [String]
        if !support { wards = [] }
        else if let role, [.top, .mid, .jungle].contains(role), now < 840 && (objective == nil || cautious) {
            switch role {
            case .top:
                wards = [cautious ? "Cover your upper jungle entrance" : "Top river brush after the push",
                         "Next · top lane brush from safety"]
            case .mid:
                wards = ["River brush on your safer side", "Next · friendly raptor entrance"]
            default:
                wards = ["River entrance beside your next camp", "Next · a jungle exit with lane cover"]
            }
        } else if cautious {
            let cover = me.team == .order ? "own bot tri-brush" : "own bot jungle entrance"
            wards = [now < 840 ? "Defend · " + cover : "Defend · jungle exit near your tower",
                     "Next · nearest lane brush from safety"]
        } else if let objective {
            let side = objective == "Baron" ? "upper" : "lower"
            switch objectiveSeconds {
            case let .some(seconds) where (61...90).contains(seconds):
                wards = ["\(objective) in \(seconds)s · Reset for wards",
                         "After push · ward \(side) river entry"]
            case .some(1...29):
                wards = ["\(objective) soon · Stay with allies", "Ward pit over wall · Avoid face-checks"]
            default:
                wards = ["\(objective) · Ward approach with allies", "Next · \(side) river pixel brush"]
            }
        } else if now < 90 {
            wards = ["Watch your bot jungle entrance", "Next · bot river brush after the wave"]
        } else if now < 840 {
            wards = ["Bot river brush after a safe push",
                     me.team == .order ? "Next · bot tri-brush behind you" : "Next · bot lane brush near your tower"]
        } else {
            wards = ["River entrance on your team's side", "Next · objective approach with allies"]
        }
        let focus: String?
        if game.localPlayerDead {
            focus = nil
        } else {
            func alive(_ team: [Player], _ target: Role) -> Player? {
                let found = team.filter { !$0.isDead && !$0.championName.isEmpty &&
                    $0.position.flatMap(Role.init(livePosition:)) == target }
                return found.count == 1 ? found.first : nil
            }
            switch role {
            case .support:
                let bot = alive(game.allies, .adc)
                let carries = game.allies.filter { !$0.isDead && !$0.championName.isEmpty }
                let carry = carries.max { ($0.scores.kills, $0.level) < ($1.scores.kills, $1.level) }
                let protect = (now < 840 ? bot : nil) ?? carry
                let enemy = alive(enemies, .adc)
                if now < 840 && bot == nil {
                    focus = "Wait for your carry before engaging"
                } else if let protect {
                    if !cautious, let enemy, now < 840 {
                        focus = "Pressure \(enemy.championName) only if \(protect.championName) can follow"
                    } else {
                        focus = "Peel for \(protect.championName) · Save control for divers"
                    }
                } else { focus = "Regroup before contesting vision" }
            case .adc:
                if cautious { focus = "Farm from cover · Keep your escape" }
                else if now >= 840 { focus = "Hit the nearest safe target · Stay in peel range" }
                else if let partner = alive(game.allies, .support) {
                    focus = "Trade when \(partner.championName) can follow · Keep a way out"
                } else { focus = "Check your support first · Farm from cover" }
            case .jungle:
                if let objective {
                    focus = cautious ? "\(objective) soon · Avoid a blind contest" : "\(objective) soon · Check priority and Smite"
                } else if cautious { focus = "Trade camps on the safe side" }
                else if now < 210 { focus = "Plan your exit before finishing the first clear" }
                else { focus = "Check wave setup and ally health before a gank" }
            case .mid:
                if cautious { focus = "Hold the wave near tower · Cover one flank" }
                else if let objective { focus = "Push mid before rotating to \(objective) with cover" }
                else if let jungle = alive(game.allies, .jungle) {
                    focus = "Push first, then check a move with \(jungle.championName)"
                } else { focus = "Push before moving · Avoid a blind river entry" }
            case .top:
                if cautious { focus = "Keep the wave on your side · Save escape" }
                else if let objective { focus = "Check the side wave and your route to \(objective)" }
                else if now >= 840 { focus = "Push a side wave only with cover · Check allies" }
                else { focus = "Build a slow push before a reset" }
            case nil: focus = nil
            }
        }
        let line = role.map { Self.roleLine($0, game, me, opponent, allies, now) }
        var pink: String?
        if support, role == .support {
            let carried = me.items.contains { $0.itemID == 2055 && $0.count > 0 }
            let slots = Set(me.items.filter { $0.itemID > 0 && (0..<6).contains($0.slot) }.map(\.slot))
            if carried {
                if game.localPlayerDead {
                    pink = "Control Ward ready · Regroup before placing"
                } else if cautious {
                    pink = "Hold pink until safe · Defend your jungle entry"
                } else if let objective {
                    pink = "Pink in \(objective) pit with allies if you can defend it"
                } else if now < 840 {
                    pink = me.team == .order ? "Pink in bot tri-brush if you can defend it" :
                        "After push · Pink in a safe bot river brush"
                } else {
                    pink = "Pink on your side of river · Protect it with allies"
                }
            } else if now < 90 {
                pink = "Starting items first · Check pink on recall"
            } else if !me.hasInventory || slots.count == 6 {
                pink = "Check your ward slot before buying a pink"
            } else if prioritizeItem {
                pink = "Finish your item first · Pink with spare gold"
            } else if let cost = wardCost, cost > 0, let gold = game.activePlayer?.currentGold,
                      gold.isFinite, gold >= 0 {
                if gold < Double(cost) {
                    pink = "Save \(cost)g for a Control Ward after core buys"
                } else if let objective {
                    pink = "Pink · \(cost)g spare on reset for \(objective) setup"
                } else {
                    pink = "Buy a pink on recall with \(cost)g to spare"
                }
            } else {
                pink = "Check Control Ward price and spare gold on recall"
            }
        }
        return LaneGuide(stance: stance, reason: reason, wards: wards, notes: notes,
                         caution: cautious, focus: focus, roleLine: line, controlWard: pink)
    }

    private static func roleLine(_ role: Role, _ game: LiveGameSnapshot, _ me: Player,
                                 _ opponent: Player?, _ allies: [Player], _ now: Double) -> String {
        var parts = [role == .adc ? "Bot" : role.rawValue.capitalized]
        func signed(_ value: Int) -> String { value > 0 ? "+\(value)" : String(value) }
        if role == .support, me.hasWardScore, let vision = Int(exactly: me.scores.wardScore.rounded(.down)), vision >= 0 {
            parts.append("Vision \(vision)")
        }
        if role == .top || role == .adc || role == .mid, let opponent,
           me.hasCreepScore, opponent.hasCreepScore, (0...9999).contains(me.scores.creepScore),
           (0...9999).contains(opponent.scores.creepScore) {
            parts.append("\(signed(me.scores.creepScore - opponent.scores.creepScore)) CS")
        }
        if role == .top || role == .adc, let opponent,
           (1...30).contains(me.level), (1...30).contains(opponent.level) {
            parts.append("\(signed(me.level - opponent.level)) levels")
        }
        if role == .jungle {
            let epics = game.events.filter { e in
                guard ["DragonKill", "BaronKill", "HeraldKill", "HordeKill"].contains(e.name),
                      e.time > 0, e.time <= now else { return false }
                return ([e.killer].compactMap { $0 } + e.assisters).contains { id in
                    let matches = game.allPlayers.filter { $0.isSameAs(id) }
                    return matches.count == 1 && matches.first == me
                }
            }
            let count = Set(epics.map(\.id)).count
            if count > 0 { parts.append("Epic events \(count)") }
            if me.hasCreepScore, now >= 60, (0...9999).contains(me.scores.creepScore) {
                parts.append(String(format: "%.1f CS/min", Double(me.scores.creepScore) * 60 / now))
            }
        }
        if role == .mid || role == .support, allies.count == 5, allies.allSatisfy(\.hasTakedowns) {
            let kills = allies.reduce(0.0) { $0 + Double($1.scores.kills) }
            let involved = Double(me.scores.kills) + Double(me.scores.assists)
            if kills > 0 && involved >= 0 && involved <= kills {
                parts.append("\(Int((involved * 100 / kills).rounded()))% KP")
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// A press that began outside the panel or before activation must never pin a card.
package struct CardClick {
    private var down = true
    package init() {}
    package mutating func sample(pressed: Bool, over card: OverlayModule?) -> OverlayModule? {
        defer { down = pressed }
        return pressed && !down ? card : nil
    }
}
