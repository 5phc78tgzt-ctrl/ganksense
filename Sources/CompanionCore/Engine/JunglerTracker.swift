/// an informational "enemy jungler last seen" line. built only from live client data (kill feed, objective
/// events, dead state); it never claims a position. all fields are coarse on purpose so the value (and the
/// hud text) changes rarely: age buckets and 5 s respawn steps.
public struct JunglerStatus: Sendable, Hashable {
    public enum Place: Sendable, Hashable {
        case top, mid, bot, fighting, dragon, baron, topSide
    }

    public enum Age: Sendable, Hashable {
        case justNow, underMinute, aboutMinute

        var phrase: String {
            switch self {
            case .justNow: "just now"
            case .underMinute: "<1 min ago"
            case .aboutMinute: "1 min ago"
            }
        }
    }

    public enum State: Sendable, Hashable {
        case dead(seconds: Int)
        case seen(Place, Age)
    }

    public var champion: String
    public var state: State
    /// Time of a lane-related event, never an inferred location or predicted path.
    public var laneEvent: Double?
    public var eventTime: Double?
    public var ageSeconds: Int?

    public init(champion: String, state: State) {
        self.champion = champion; self.state = state
    }

    public var isDead: Bool {
        if case .dead = state { true } else { false }
    }

    public var headline: String {
        switch state {
        case .dead: "\(champion) dead"
        case .seen(.top, _): "\(champion) vs top laner"
        case .seen(.mid, _): "\(champion) vs mid laner"
        case .seen(.bot, _): "\(champion) vs bot lane"
        case .seen(.dragon, _): "\(champion) · Dragon"
        case .seen(.baron, _): "\(champion) · Baron"
        case .seen(.topSide, _): "\(champion) · top objective"
        case .seen(.fighting, _): "\(champion) · takedown"
        }
    }

    public var detail: String {
        if let ageSeconds, let eventTime, let time = Int(exactly: eventTime.rounded(.down)), (0...86400).contains(time) {
            let seconds = time % 60
            return "\(time / 60):" + (seconds < 10 ? "0" : "") + "\(seconds) · \(ageSeconds)s ago"
        }
        return switch state {
        case .dead(let s): "back in ~\(s) s"
        case .seen(_, let age): age.phrase
        }
    }

    public var text: String { "\(headline) · \(detail)" }
}

/// Only the quiet highlight has memory, to avoid repeated alerts during a skirmish.
public struct JunglerTracker: Sendable {
    public static let maxAge: Double = 90
    private var lastHighlight: Double?
    /// after the laning phase the victim's assigned lane says nothing about where a kill happened.
    static let laningEnd: Double = 840
    static let objectiveEvents: [String: JunglerStatus.Place] = [
        "DragonKill": .dragon, "BaronKill": .baron, "HeraldKill": .topSide, "HordeKill": .topSide,
    ]

    public init() {}

    public mutating func update(_ snapshot: LiveGameSnapshot, highlight: Bool = true) -> JunglerStatus? {
        guard let jungler = Self.enemyJungler(in: snapshot) else { return nil }
        let name = jungler.championName
        if jungler.isDead {
            let secs = Int((max(jungler.respawnTimer, 0) / 5).rounded(.up)) * 5
            return JunglerStatus(champion: name, state: .dead(seconds: max(secs, 5)))
        }
        func player(_ id: String?) -> Player? {
            guard let id, !id.isEmpty else { return nil }
            let matches = snapshot.allPlayers.filter { $0.isSameAs(id) }
            return matches.count == 1 ? matches.first : nil
        }
        let now = snapshot.gameData?.gameTime ?? 0

        var best: (time: Double, place: JunglerStatus.Place, event: GameEvent)?
        for e in snapshot.events {
            guard e.time > 0, e.time <= now, now - e.time <= Self.maxAge else { continue }
            // only an event the jungler took part in: a teammate's dragon says nothing about them.
            guard player(e.killer) == jungler || e.assisters.contains(where: { player($0) == jungler }) else { continue }
            var place: JunglerStatus.Place?
            if e.name == "ChampionKill" {
                let victim = player(e.victim)
                place = (e.time < Self.laningEnd ? Self.lane(of: victim) : nil) ?? .fighting
            } else {
                place = Self.objectiveEvents[e.name]
            }
            if let place, best.map({ e.time >= $0.time }) ?? true { best = (e.time, place, e) }
        }
        guard let best else { return nil }
        let age = max(now - best.time, 0)
        let bucket: JunglerStatus.Age = age < 30 ? .justNow : age < 60 ? .underMinute : .aboutMinute
        var status = JunglerStatus(champion: name, state: .seen(best.place, bucket))
        status.eventTime = best.time
        status.ageSeconds = Int(age)
        guard highlight, snapshot.isSummonersRift || snapshot.isPracticeTool,
              best.time > 0, best.time <= now, age < 6, now < Self.laningEnd,
              let me = snapshot.me, !snapshot.localPlayerDead, let lane = Self.lane(of: me),
              me.team != .unknown else { return status }
        let relevant: Bool
        switch best.place {
        case .dragon: relevant = lane == .bot || lane == .mid
        case .topSide: relevant = lane == .top || lane == .mid
        case .top, .mid, .bot:
            let victim = player(best.event.victim)
            relevant = lane == best.place && victim?.team == me.team && victim != me
        default: relevant = false
        }
        if relevant, lastHighlight.map({ $0 == best.time || best.time - $0 >= 20 }) ?? true {
            lastHighlight = best.time
            status.laneEvent = best.time
        }
        return status
    }

    /// enemy with position jungle; else (position unknown) the enemy carrying smite.
    static func enemyJungler(in snapshot: LiveGameSnapshot) -> Player? {
        let enemies = snapshot.enemies
        let assigned = enemies.filter { $0.position?.uppercased() == "JUNGLE" }
        if !assigned.isEmpty { return assigned.count == 1 ? assigned.first : nil }
        let smite = enemies.filter { p in
            (p.position ?? "").isEmpty && p.summonerSpellNames.contains { $0.localizedCaseInsensitiveContains("smite") }
        }
        return smite.count == 1 ? smite.first : nil
    }

    private static func lane(of victim: Player?) -> JunglerStatus.Place? {
        switch victim?.position?.uppercased() {
        case "TOP": .top
        case "MIDDLE", "MID": .mid
        case "BOTTOM", "BOT", "ADC", "UTILITY", "SUPPORT": .bot
        default: nil
        }
    }
}
