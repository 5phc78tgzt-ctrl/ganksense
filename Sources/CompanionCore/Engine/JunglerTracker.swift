import Foundation

/// Enemy jungle activity from public events and separately labelled player marks.
/// The event age is relative to the game clock. It does not imply a current location.
public struct JunglerStatus: Sendable, Hashable {
    public enum Place: Sendable, Hashable {
        case top, mid, bot, fighting, dragon, baron, topSide
    }

    public enum Age: Sendable, Hashable {
        case justNow, underMinute, aboutMinute, older

        var phrase: String {
            switch self {
            case .justNow: "just now"
            case .underMinute: "<1 min ago"
            case .aboutMinute: "1 min ago"
            case .older: "Earlier event"
            }
        }
    }

    public enum State: Sendable, Hashable {
        case noReport, marked(String)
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

    /// The newest activity and the most recent map evidence can come from
    /// different events. Never give an earlier observation a new timestamp.
    package struct Location: Sendable, Hashable {
        let caption: String
        let time: Double
        let age: Int
    }
    package var priorLocation: Location?

    var locationCaption: String? {
        switch state {
        case .marked("Top"): "↑  Top · your mark"
        case .marked("Mid"): "◆  Mid · your mark"
        case .marked("Bot"): "↓  Bot · your mark"
        case .seen(.baron, _): "↑  Top side · Baron"
        case .seen(.topSide, _): "↑  Top side · objective"
        case .seen(.dragon, _): "↓  Bot side · Dragon"
        default: nil
        }
    }

    var locationTime: Double? { locationCaption != nil ? eventTime : priorLocation?.time }

    package var mapCue: String? {
        guard !isDead else { return nil }
        if let caption = locationCaption, let ageSeconds, (0..<90).contains(ageSeconds) { return caption }
        if let priorLocation, (0..<90).contains(priorLocation.age) {
            return priorLocation.caption + " · \(priorLocation.age)s ago"
        }
        return nil
    }

    public var headline: String {
        switch state {
        case .noReport: champion.isEmpty ? "Enemy JG" : "Enemy JG · " + champion
        case .marked: champion.isEmpty ? "Enemy JG · marked" : champion + " · marked"
        case .dead: "\(champion) dead"
        case .seen(.dragon, _): "\(champion) · Dragon"
        case .seen(.baron, _): "\(champion) · Baron"
        case .seen(.topSide, _): "\(champion) · top objective"
        case .seen(.top, _), .seen(.mid, _), .seen(.bot, _), .seen(.fighting, _): "\(champion) · takedown"
        }
    }

    public var detail: String {
        if let ageSeconds, let eventTime, let time = Int(exactly: eventTime.rounded(.down)), (0...86400).contains(time) {
            let seconds = time % 60
            return "\(time / 60):" + (seconds < 10 ? "0" : "") + "\(seconds) · \(ageSeconds)s ago"
        }
        return switch state {
        case .noReport: "Location unknown"
        case .marked: "Your mark"
        case .dead(let s): "back in ~\(s) s"
        case .seen(_, let age): age.phrase
        }
    }

    public var text: String { "\(headline) · \(detail)" }
}

/// Per-match death barrier and map evidence. Never infer a fight location from a role.
public struct JunglerTracker: Sendable {
    public static let maxAge: Double = 90
    private var lastHighlight: Double?
    private var lastObjective: (place: JunglerStatus.Place, time: Double)?
    private var trackedChampion: String?
    private(set) var lastDeath: Double = 0
    /// after the laning phase the victim's assigned lane says nothing about where a kill happened.
    static let laningEnd: Double = 840
    static let objectiveEvents: [String: JunglerStatus.Place] = [
        "DragonKill": .dragon, "BaronKill": .baron, "HeraldKill": .topSide, "HordeKill": .topSide,
    ]

    public init() {}

    public mutating func update(_ snapshot: LiveGameSnapshot, highlight: Bool = true, includeHistory: Bool = false) -> JunglerStatus? {
        guard let jungler = Self.enemyJungler(in: snapshot) else { return nil }
        let name = jungler.championName
        guard let now = snapshot.gameData?.gameTime, (0...86400).contains(now) else { return nil }
        if trackedChampion != name {
            self = JunglerTracker()
            trackedChampion = name
        }
        if jungler.isDead || jungler.respawnTimer > 0 {
            lastDeath = max(lastDeath, now)
            lastObjective = nil
            let timer = jungler.respawnTimer
            let secs = (0...300).contains(timer) ? Int((timer / 5).rounded(.up)) * 5 : 0
            return JunglerStatus(champion: name, state: .dead(seconds: max(secs, 5)))
        }
        let roster = LiveRoster(snapshot.allPlayers)
        // The feed can be out of order or incomplete after a reconnect.
        for e in snapshot.events.reversed() where e.name == "ChampionKill" && e.time > lastDeath && e.time <= now {
            if roster.resolve(e.victim).player == jungler { lastDeath = e.time }
        }
        if let lastObjective, lastObjective.time <= lastDeath { self.lastObjective = nil }
        var best: (time: Double, place: JunglerStatus.Place, event: GameEvent?)?
        for e in snapshot.events.reversed() {
            guard e.time > lastDeath, e.time <= now, includeHistory || now - e.time <= Self.maxAge,
                  e.name == "ChampionKill" || Self.objectiveEvents[e.name] != nil else { continue }
            // Even an older event can provide a better map clue than the latest kill.
            if e.time < (best?.time ?? 0), e.name == "ChampionKill" || e.time <= (lastObjective?.time ?? 0) { continue }
            guard roster.resolve(e.killer).player == jungler ||
                  e.assisters.contains(where: { roster.resolve($0).player == jungler }) else { continue }
            let place: JunglerStatus.Place
            if let objective = Self.objectiveEvents[e.name] {
                place = objective
                if e.time > (lastObjective?.time ?? 0) { lastObjective = (place, e.time) }
            } else {
                let victim = roster.resolve(e.victim).player
                place = (e.time < Self.laningEnd ? Self.lane(of: victim) : nil) ?? .fighting
            }
            if e.time > (best?.time ?? 0) || (e.time == best?.time && e.name != "ChampionKill") {
                best = (e.time, place, e)
            }
        }
        if includeHistory, let prior = lastObjective, prior.time > (best?.time ?? 0), (0..<Self.maxAge).contains(now - prior.time) {
            // Recover a missing event for display, without replaying its alert.
            best = (prior.time, prior.place, nil)
        }
        guard let best else { return nil }
        let age = max(now - best.time, 0)
        let bucket: JunglerStatus.Age = age < 30 ? .justNow : age < 60 ? .underMinute : age <= Self.maxAge ? .aboutMinute : .older
        var status = JunglerStatus(champion: name, state: .seen(best.place, bucket))
        status.eventTime = best.time
        status.ageSeconds = Int(age)
        if let prior = lastObjective, prior.time < best.time, now - prior.time < Self.maxAge {
            let previous = JunglerStatus(champion: name, state: .seen(prior.place, .justNow))
            if let caption = previous.locationCaption {
                status.priorLocation = .init(caption: caption, time: prior.time, age: Int(now - prior.time))
            }
        }
        guard let event = best.event, highlight, snapshot.isSummonersRift || snapshot.isPracticeTool,
              best.time > 0, best.time <= now, age < 6, now < Self.laningEnd,
              let me = snapshot.me, !snapshot.localPlayerDead, let lane = Self.lane(of: me),
              me.team != .unknown else { return status }
        let relevant: Bool
        switch best.place {
        case .dragon: relevant = lane == .bot || lane == .mid
        case .topSide: relevant = lane == .top || lane == .mid
        case .top, .mid, .bot:
            let victim = roster.resolve(event.victim).player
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
    package static func enemyJungler(in snapshot: LiveGameSnapshot) -> Player? {
        let enemies = snapshot.enemies
        let assigned = enemies.filter { $0.position?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "JUNGLE" }
        if !assigned.isEmpty { return assigned.count == 1 ? assigned.first : nil }
        let smite = enemies.filter { p in
            (p.position ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && p.carriesSmite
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
