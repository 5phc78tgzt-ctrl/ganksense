import Foundation

/// One non-directive alert at a time. Only compare consecutive observations
/// from this GameSession. The cooldown and thresholds are UI preferences.
struct HUDAlerts {
    private var last: Double?
    private var remaining = [String:Int]()
    private var affordable = Set<Int>()
    private var announced = Set<Int>()
    private var advantage = false
    private var skillLevel: Int?
    private var laneDanger: Double?
    private var quietUntil = 0.0
    private var expires = 0.0
    private var current: SpikeAlert?

    mutating func update(_ game: LiveGameSnapshot, timers: [BuffReading], parts: [ItemRef],
                         spikes: [SpikeAlert], jungle: JunglerStatus?, skills: [String]) -> SpikeAlert? {
        guard let time = game.gameData?.gameTime, (0...86400).contains(time), let me = game.me else { return nil }
        let alive = game.allies.filter { !$0.isDead }.count + (game.localPlayerDead ? 0 : 1)
        let enemies = game.enemies
        let down = enemies.filter { $0.isDead && $0.respawnTimer > 15 }
        let ahead = down.count >= 2 && alive > enemies.filter { !$0.isDead }.count
        let gold = game.activePlayer?.currentGold ?? -1
        let buys = parts.filter { $0.cost > 0 && Double($0.cost) <= gold }
        let range = [60,25,0]
        let active = timers.filter { ["Dragon","Baron","Elder"].contains($0.label) || $0.label.hasSuffix("inhibitor") }
        let point = game.activePlayer?.spentPoints.flatMap { spent in
            (1...11).contains(me.level) && spent < me.level && !skills.isEmpty ? me.level : nil
        }
        let danger = jungle?.laneEvent
        defer {
            last = time
            remaining = Dictionary(active.map { ($0.label,$0.seconds) }, uniquingKeysWith:min)
            affordable = Set(buys.map(\.id))
            advantage = ahead
            skillLevel = point
            if let danger { laneDanger = danger }
        }
        guard let last, (0...10).contains(time - last), !game.localPlayerDead else {
            current = nil
            return nil
        }
        if time >= expires { current = nil }
        let urgent = danger != nil && danger != laneDanger
        guard urgent || time >= quietUntil else { return current }
        let jungler = JunglerTracker.enemyJungler(in:game)
        var message: String?
        if urgent, let jungle { message = "⚠ " + jungle.headline + " · " + (jungle.mapCue ?? jungle.detail) }
        for timer in active where message == nil {
            if let old = remaining[timer.label],
               range.contains(where: { old > $0 && timer.seconds <= $0 }) {
                message = timer.label + (timer.seconds == 0 ? " up" : " in \(timer.seconds)s")
                if let j = jungler, j.isDead, (1...300).contains(j.respawnTimer) {
                    message? += " · Enemy jungler down \(Int(j.respawnTimer))s"
                }
            } else if timer.label.hasSuffix("inhibitor") &&
                      (remaining[timer.label] == nil || remaining[timer.label] ?? 0 < timer.seconds) {
                message = timer.label + " back in " + timer.clock
            }
        }
        if message == nil, let back = remaining.keys.sorted().first(where: {
            $0.hasSuffix("inhibitor") && remaining[$0,default:0] <= 10
        }), !active.contains(where: { $0.label == back }) { message = back + " back" }
        if message == nil, ahead, !advantage, let seconds = down.map(\.respawnTimer).min(), seconds < 300 {
            message = "\(down.count) enemies down for \(Int(seconds))s"
            if let up = active.first(where: { $0.seconds == 0 }) { message? += " · " + up.label + " up" }
        }
        if message == nil, let spike = spikes.first(where: { spike in
            guard spike.id.hasSuffix("-level-6") || (spike.id.contains("-item-") && spike.id.hasSuffix("-1")) else { return false }
            return enemies.contains { $0.championName == spike.champion &&
                ($0 == jungler || (me.position?.isEmpty == false && me.position == $0.position)) }
        }) { message = spike.text }
        if message == nil, let buy = buys.first(where: { !affordable.contains($0.id) && !announced.contains($0.id) }) {
            announced.insert(buy.id)
            message = "Enough for " + buy.name
        }
        if message == nil, let point, point != skillLevel {
            let priority = skills.filter { ["Q","W","E","R"].contains($0) }
            if !priority.isEmpty { message = "Skill point · OP.GG priority " + priority.joined(separator:" › ") }
        }
        if let message {
            expires = time + 7
            quietUntil = expires + 20
            current = SpikeAlert(id:"hud-\(time)",champion:"",text:message)
        }
        return current
    }
}
