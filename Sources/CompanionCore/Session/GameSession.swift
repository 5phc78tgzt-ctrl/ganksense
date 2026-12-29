import Foundation

/// one game being tracked (main actor only).
@MainActor
final class GameSession {
    let id: String
    let startDate: Date
    let champion: String
    private(set) var role: Role?
    let rosterKey: String
    var lastGameTime: Double
    var lastSnapshot: LiveGameSnapshot?
    var deaths: [Int: DeathEvent] = [:]
    var ended = false
    var win: Bool?
    var suspended = false
    var goalLatched: GoalProgress?
    /// last paced-goal reading at or before the goal's deadline (game time, raw value).
    var goalBefore: (t: Double, value: Double)?
    var checkpoints: [Int: FarmCheckpoint] = [:]
    var spikes = SpikeDetector()
    /// enemy power spikes seen live, for the death-cause estimate.
    var spikeLog: [GameContext.Spike] = []
    var jungler = JunglerTracker()
    var laneNotebook = LaneNotebook()
    var timers = BuffTimers()
    var signals = HUDAlerts()
    var freshSpikes = [SpikeAlert]()
    private(set) var paceMinutes = [Int: PaceSample]()
    var paceTimelineDirty = true
    var paceRole: Role?
    var paceQueue: Int?
    var paceFetch: Task<Void, Never>?
    // Owned by this session only. Hide these while the active player cannot be identified.
    var shoppingList: [Int] = []
    private var questBoots: (player: Player, item: PlayerItem, gold: Double?, hidden: Bool)?

    // SR, 16.24. Live Client omits the ADC quest slot (RiotGames/developer-relations#1238).
    // Only carry forward observed purchases. -1 is a local sentinel, never a game slot.
    private func inventory(_ snapshot: LiveGameSnapshot, catalog: ItemCatalog?) -> LiveGameSnapshot {
        guard snapshot.isSummonersRift, let catalog, let me = snapshot.me, me.hasInventory else { return snapshot }
        guard me.position.flatMap(Role.init(livePosition:)) == .adc else {
            questBoots = nil
            return snapshot
        }
        let gold = snapshot.activePlayer?.currentGold
        if let boots = me.items.first(where: { catalog.item($0.itemID)?.isBoots == true }) {
            questBoots = (catalog.item(boots.itemID)?.depth ?? 0) >= 2 ? (me, boots, gold, false) : nil
            return snapshot
        }
        guard let old = questBoots, old.player.matchesPlayer(me),
              let index = snapshot.allPlayers.firstIndex(of: me) else {
            questBoots = nil
            return snapshot
        }
        if !old.hidden, let sale = catalog.item(old.item.itemID)?.sellPrice, sale > 0,
           let previous = old.gold, let gold, gold - previous >= Double(sale) {
            questBoots = nil
            return snapshot
        }
        var copy = snapshot
        var item = old.item
        item.slot = -1
        copy.allPlayers[index].items.append(item)
        questBoots?.hidden = true
        return copy
    }

    var shopper: Player?
    var tierPace: TierPace? {
        didSet { if tierPace != oldValue { paceTimelineDirty = true } }
    }
    var base: BaseBuild?
    var baseIsARAM: Bool?
    var baseFetch: Task<Void, Never>?
    var augmentsRequested = false
    var augmentFetch: Task<Void, Never>?

    /// a reconnect can report a slightly earlier game time; a bigger jump back means a new game with the same roster.
    private static let gameTimeRewindTolerance: Double = 120

    init(id: String, startDate: Date, champion: String, role: Role?, rosterKey: String, gameTime: Double) {
        self.id = id
        self.startDate = startDate
        self.champion = champion
        self.role = role
        self.rosterKey = rosterKey
        self.lastGameTime = gameTime
    }

    /// true when a snapshot with this roster and game time is still this game.
    func continues(roster: String, gameTime: Double) -> Bool {
        rosterKey == roster && gameTime >= lastGameTime - Self.gameTimeRewindTolerance
    }

    /// A reconnect can briefly drop a row from an established 5v5 game. A rewind, a new
    /// player, or a switch to practice must still be allowed to start another session.
    func isTruncatedRoster(_ s: LiveGameSnapshot, gameTime: Double) -> Bool {
        guard !ended, s.isRecordable, s.allPlayers.count < 10, let last = lastSnapshot,
              last.allPlayers.count == 10, last.gameData?.gameMode == s.gameData?.gameMode,
              gameTime >= lastGameTime - Self.gameTimeRewindTolerance else { return false }
        return s.allPlayers.allSatisfy { player in last.allPlayers.contains(where: player.matchesPlayer) }
    }

    /// takes a ready summoner's rift snapshot of this game: deaths are keyed by event id, so replays never double-count.
    var excludeStats = false
    var clientID: Int64?
    var queue: Int?

    func ingest(_ raw: LiveGameSnapshot, gameTime: Double, catalog: ItemCatalog? = nil) {
        let s = inventory(raw, catalog: catalog)
        excludeStats = excludeStats || !s.isRecordable
        if !excludeStats, let me = s.me, (60...86400).contains(gameTime),
           gameTime.truncatingRemainder(dividingBy: 60) <= 5 {
            let minute = Int(gameTime / 60)
            let reading = PaceSample.reading(s, me: me, catalog: catalog)
            // A second poll can supply a missing row. Never overwrite a value on replay.
            var sample = paceMinutes[minute] ?? PaceSample()
            sample.cs = sample.cs ?? reading[.cs]
            sample.gold = sample.gold ?? reading[.gold]
            sample.vision = sample.vision ?? reading[.vision]
            if sample != PaceSample(), sample != paceMinutes[minute] {
                paceMinutes[minute] = sample
                paceTimelineDirty = true
                if FarmCheckpoint.minutes.contains(minute), let cs = sample.cs {
                    checkpoints[minute] = FarmCheckpoint(cs: cs, gold: sample.gold)
                }
            }
        }
        suspended = false
        if let position = s.me?.position, let confirmed = Role(livePosition: position) { role = confirmed }
        lastSnapshot = s
        lastGameTime = gameTime
        for death in DeathRecorder.deaths(in: s) {
            guard var recorded = deaths[death.id] else {
                deaths[death.id] = death
                continue
            }
            // A partial roster may not resolve a killer or all assisters until a later poll.
            // Retain the best attribution for the same event across reconnects and incomplete replays.
            guard recorded.time == death.time, recorded != death else { continue }
            if recorded.killer == nil { recorded.killer = death.killer }
            if death.assisters.count > recorded.assisters.count,
               recorded.assisters.allSatisfy(death.assisters.contains) {
                recorded.assisters = death.assisters
            }
            deaths[death.id] = recorded
        }
        guard let end = s.events.last(where: { $0.name == "GameEnd" }) else { return }
        ended = true
        switch end.result?.lowercased() {
        case "win": win = true
        case "lose", "loss": win = false
        default: break
        }
    }

    func logSpikes(_ alerts: [SpikeAlert], at time: Double) {
        for alert in alerts {
            let prefix = "\(alert.champion) · "
            let detail = alert.text.hasPrefix(prefix) ? String(alert.text.dropFirst(prefix.count)) : alert.text
            spikeLog.append(GameContext.Spike(time: time, champion: alert.champion, detail: detail))
        }
    }

    /// the stored result of this game. void games (remakes) get no goal result.
    func makeRecord(finalSnapshot last: LiveGameSnapshot, goal: Goal?, catalog: ItemCatalog?) -> GameRecord {
        let duration = last.gameData?.gameTime ?? lastGameTime
        let isVoid = duration < Coordinator.voidThreshold
        let goalResult: GoalProgress? = isVoid ? nil : goalLatched ?? goal.flatMap {
            let result = GoalTracker.evaluate($0, snapshot: last, catalog: catalog, final: true, before: goalBefore)
            // Missing final metrics neither break nor extend the goal streak.
            return result.state == .pending ? nil : result
        }
        let sortedDeaths = deaths.values.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
        var record = GameRecord(id: id, date: startDate, champion: champion, role: role, win: win,
                          goalResult: goalResult, deaths: sortedDeaths, durationSec: duration, isVoid: isVoid,
                          context: GameContext(snapshot: last, spikes: spikeLog))
        if let me = last.me, me.hasCreepScore, me.hasDeaths, me.hasTakedowns {
            let scores = me.scores
            record.score = Scoreline(kills: scores.kills, deaths: scores.deaths,
                                     assists: scores.assists, cs: scores.creepScore)
        }
        record.queueID = paceQueue
        if tierPace?.role == role { record.tierPace = tierPace }
        if !paceMinutes.isEmpty { record.paceMinutes = paceMinutes }
        if !checkpoints.isEmpty { record.checkpoints = checkpoints }
        return record
    }
}
