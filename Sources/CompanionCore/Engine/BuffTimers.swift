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

    public var clock: String { seconds == 0 ? "up" : String(format: "%d:%02d", seconds / 60, seconds % 60) }
}

// Summoner's Rift and Swiftplay, 26.1 season changes and 26.24 review.
// https://www.leagueoflegends.com/en-us/news/game-updates/patch-26-1-notes/
// https://wiki.leagueoflegends.com/en-us/Swiftplay and /The_Dragon, /Baron_Nashor.
// Swiftplay ends elemental spawns after two kills, even if neither team has soul.
struct RiftRules {
    let dragon = 300, dragonRespawn = 300, epicRespawn = 360
    let baron: Int, camp: Int, soul: Int, fixedElder: Int?
    static func rules(_ mode: String?) -> Self? {
        switch mode {
        case "CLASSIC", "PRACTICETOOL": Self(baron: 1200, camp: 300, soul: 4, fixedElder: nil)
        case "SWIFTPLAY": Self(baron: 720, camp: 270, soul: 2, fixedElder: 900)
        default: nil
        }
    }
}

struct BuffTimers {
    private(set) var dragonSummary: String?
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
        guard let rules = RiftRules.rules(snapshot.gameData?.gameMode), now <= 86400 else { return [] }
        dragonSummary = nil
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
            add(crest.rawValue + " camp", marks.camp, settings.campSeconds == 300 ? rules.camp : settings.campSeconds)
        }
        // Only use recorded public kills. No inference from pathing, CS, or enemy inventory.
        if settings.showObjectiveTimers {
            let recent = snapshot.events.filter { $0.time > 0 && $0.time <= now }
            func objective(_ name: String, _ spawn: Double) {
                result.append(.init(label: name, seconds: max(0, Int(ceil(spawn - now))), pickup: false))
            }
            let baron = recent.filter { $0.name == "BaronKill" }.map(\.time).max()
            objective("Baron", baron.map { $0 + Double(rules.epicRespawn) } ?? Double(rules.baron))
            var seen = Set<Int>()
            let dragons = recent.filter { $0.name == "DragonKill" && seen.insert($0.id).inserted }.sorted { $0.time < $1.time }
            let roster = LiveRoster(snapshot.allPlayers)
            var kills = [Team: Int]()
            let elementals = dragons.filter { $0.dragonType?.lowercased() != "elder" }
            for dragon in elementals {
                if let team = roster.resolve(dragon.killer).player?.team, team != .unknown {
                    kills[team, default: 0] += 1
                }
            }
            let known = kills.values.reduce(0,+) == elementals.count
            let soul = kills.values.contains { $0 >= rules.soul }
            if known, let team = snapshot.me?.team, team != .unknown {
                let us = kills[team,default:0], them = elementals.count - us
                dragonSummary = "Drakes · us \(us)/\(rules.soul) · them \(them)/\(rules.soul)" + (soul ? " · Soul" : "")
            }
            let dragon = elementals.last.map { $0.time + Double(rules.dragonRespawn) } ?? Double(rules.dragon)
            if let last = dragons.last, last.dragonType?.lowercased() == "elder" {
                objective("Elder", last.time + Double(rules.epicRespawn))
            } else if let elder = rules.fixedElder {
                if elementals.count < rules.soul, dragon < Double(elder), now < Double(elder) { objective("Dragon", dragon) }
                objective("Elder", Double(elder))
            } else if soul, let last = elementals.last {
                objective("Elder", last.time + Double(rules.epicRespawn))
            } else if elementals.count < rules.soul || known {
                objective("Dragon", dragon)
            }
            // InhibKilled identifiers and five-minute inhibitor respawn, SR 26.24.
            // Live Client Data API events and https://wiki.leagueoflegends.com/en-us/Inhibitor
            var inhibitors = [String:Double]()
            for event in recent where event.name == "InhibKilled" {
                guard let id = event.inhibitor, id.hasPrefix("Barracks_T") else { continue }
                inhibitors[id] = max(inhibitors[id] ?? 0, event.time)
            }
            for (id, time) in inhibitors where now < time + 300 {
                let side = id.hasPrefix("Barracks_T1_") ? "Blue" : "Red"
                let lane = id.contains("_C") ? "mid" : id.contains("_L") ? "top" : "bot"
                add("\(side) \(lane) inhibitor", time, 300)
            }
        }
        return result.sorted { $0.pickup != $1.pickup ? $0.pickup : ($0.seconds, $0.label) < ($1.seconds, $1.label) }
    }
}
