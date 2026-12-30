import Foundation

/// A snapshot-only card. It stays useful before catalogs load and when the inventory is full.
public struct MatchInsights: Equatable, Sendable {
    public let dead: Bool
    public let respawnSeconds: Int?
    public let gold: Int?
    public let pace: String
    public let lastDeath: String?
    public let alive: String?

    public init?(_ snapshot: LiveGameSnapshot, previewDeath: Bool = false) {
        guard snapshot.hasLiveFeatures, let time = snapshot.gameData?.gameTime, time > 0,
              let me = snapshot.me else { return nil }
        dead = previewDeath || snapshot.localPlayerDead
        let seconds = previewDeath ? 23 : me.respawnTimer
        respawnSeconds = dead && seconds > 0 && seconds <= 300 ? Int(seconds.rounded(.up)) : nil
        gold = snapshot.activePlayer?.currentGold.flatMap { Int(exactly: $0.rounded(.down)) }
        let allies = snapshot.allPlayers.filter { $0.team == me.team && me.team != .unknown }
        let enemies = snapshot.enemies
        var parts = [String]()
        if me.hasCreepScore, time >= 60 {
            parts.append(String(format: "%.1f CS/min", Double(me.scores.creepScore) * 60 / time))
        }
        if !allies.isEmpty, allies.allSatisfy(\.hasTakedowns) {
            let teamKills = allies.reduce(0.0) { $0 + Double($1.scores.kills) }
            let takedowns = Double(me.scores.kills) + Double(me.scores.assists)
            if teamKills > 0, (0...teamKills).contains(takedowns) {
                parts.append("\(Int((100 * takedowns / teamKills).rounded()))% kill participation")
            }
        }
        pace = parts.joined(separator: "  ·  ")
        if !enemies.isEmpty, !previewDeath {
            let ours = allies.filter { !$0.isDead }.count - (dead && !me.isDead ? 1 : 0)
            let theirs = enemies.filter { !$0.isDead }.count
            alive = "Alive   Us \(ours)  ·  Them \(theirs)"
        } else {
            alive = nil
        }
        if dead, let death = DeathRecorder.deaths(in: snapshot).last, let killer = death.killer {
            let count = death.assisters.count
            lastDeath = "Last death · \(killer)" + (count > 0 ? " + \(count)" : "")
        } else {
            lastDeath = nil
        }
    }
}
