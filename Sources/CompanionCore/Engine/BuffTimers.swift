import Foundation

/// Manual marks are local to this game. The Live Client feed does not report who
/// claimed a shared crest, or a reliable time for ordinary camp kills.
public enum Crest: String, CaseIterable, Sendable {
    case red = "Red", blue = "Blue"
}

public enum BuffMark: Sendable { case dropped, collected, camp, clear }

public struct BuffReading: Equatable, Sendable {
    public let label: String
    public let seconds: Int
    public let pickup: Bool

    package init(label: String, seconds: Int, pickup: Bool) {
        self.label = label
        self.seconds = seconds
        self.pickup = pickup
    }

    public var clock: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
}

struct BuffTimers {
    struct Marks {
        var dropped: Double?
        var collected: Double?
        var camp: Double?
    }
    private var marks = [Crest: Marks]()

    mutating func mark(_ crest: Crest, _ action: BuffMark, at time: Double) {
        switch action {
        case .dropped:
            marks[crest] = Marks(dropped: time, camp: time)
        case .collected:
            marks[crest, default: Marks()].dropped = nil
            marks[crest, default: Marks()].collected = time
        case .camp:
            marks[crest, default: Marks()].camp = time
        case .clear:
            marks[crest] = nil
        }
    }

    mutating func readings(_ snapshot: LiveGameSnapshot, settings: Settings) -> [BuffReading] {
        guard snapshot.isSummonersRift || snapshot.isPracticeTool, snapshot.me != nil,
              let now = snapshot.gameData?.gameTime, now > 0 else { return [] }
        var result = [BuffReading]()
        func add(_ label: String, _ start: Double?, _ duration: Int, pickup: Bool = false) {
            guard let start, start <= now, start > 0,
                  let seconds = Int(exactly: (start + Double(duration) - now).rounded(.up)), seconds > 0 else { return }
            result.append(BuffReading(label: label, seconds: seconds, pickup: pickup))
        }
        let dead = snapshot.localPlayerDead
        for crest in Crest.allCases {
            guard var marks = marks[crest] else { continue }
            if dead { marks.collected = nil }
            self.marks[crest] = marks
            add(crest.rawValue + " pickup", marks.dropped, settings.pickupSeconds, pickup: true)
            add(crest.rawValue + " held", marks.collected, settings.heldSeconds)
            add(crest.rawValue + " camp", marks.camp, settings.campSeconds)
        }
        // Only use recorded public kills. No inference from pathing, CS, or enemy inventory.
        if settings.showObjectiveTimers {
            let recent = snapshot.events.filter { $0.time > 0 && $0.time <= now }
            let baron = recent.filter { $0.name == "BaronKill" }.map(\.time).max()
            add("Baron", baron, 360)
            let dragons = recent.filter { $0.name == "DragonKill" }.sorted { $0.time < $1.time }
            if let last = dragons.last {
                let roster = LiveRoster(snapshot.allPlayers)
                var kills = [Team: Set<Int>]()
                for dragon in dragons {
                    if let team = roster.resolve(dragon.killer).player?.team, team != .unknown {
                        kills[team, default: []].insert(dragon.id)
                    }
                }
                let elder = last.dragonType?.lowercased() == "elder" || kills.values.contains { $0.count >= 4 }
                if elder {
                    add("Elder", last.time, 360)
                } else if dragons.count < 4 || kills.values.reduce(0, { $0 + $1.count }) == dragons.count {
                    add("Dragon", last.time, 300)
                }
            }
        }
        return result.sorted { $0.pickup != $1.pickup ? $0.pickup : ($0.seconds, $0.label) < ($1.seconds, $1.label) }
    }
}
