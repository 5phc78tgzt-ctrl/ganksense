import Foundation

/// Practice suggestions, not attributions. A point is only a reason to check a replay.
public struct ReviewFocus: Equatable, Sendable {
    public let seconds: Double
    public let observation: String
    public let goal: String

    private struct Candidate {
        let priority: Double
        let focus: ReviewFocus
    }

    /// Take one moment per topic, then rank by relative shortfall. No fabricated goals to
    /// fill empty slots when the scoreboard, observations or comparisons are unavailable.
    public static func suggestions(for record: GameRecord, timeline: PaceTimeline?) -> [Self] {
        guard !record.isVoid, (300...86400).contains(record.durationSec) else { return [] }
        var options = [Candidate]()
        var hasGold = false
        for line in timeline?.series ?? [] {
            if line.metric == .cs && (record.role == .support || record.role == nil) { continue }
            let targets = Dictionary(uniqueKeysWithValues: line.projected.map { ($0.minute, $0.value) })
            let history = Dictionary(uniqueKeysWithValues: line.previous.map { ($0.minute, $0) })
            var best: Candidate?
            for point in line.actual where point.minute >= 10 && point.minute.isMultiple(of: 5) {
                guard Double(point.minute * 60) <= record.durationSec else { continue }
                let target: Int, source: String
                if let projected = targets[point.minute], let label = timeline?.tierLabel {
                    target = projected
                    source = "\(label) linear estimate"
                } else if let own = history[point.minute], let size = own.sampleSize, size >= 5 {
                    target = own.value
                    source = "\(size) previous games"
                } else { continue }
                let gap = target - point.value
                let step: Int, action: String
                switch line.metric {
                case .cs:
                    guard gap >= 5 else { continue }
                    step = 5
                    action = record.role == .jungle ? "Check time between camps." : "Check the waves around your recalls."
                case .vision:
                    guard gap >= 2 else { continue }
                    step = 2
                    action = "Review ward uptime near objectives."
                case .gold:
                    guard gap >= 250 else { continue }
                    step = 250
                    action = "Check your income and item sales before this point."
                }
                let priority = Double(gap) / Double(target)
                if let best, best.priority >= priority { continue }
                let metric = line.metric.rawValue
                let focus = Self(seconds: Double(point.minute * 60),
                                 observation: "\(metric) \(point.value) vs \(target) · \(source)",
                                 goal: "Aim for \(metric) \(point.value + step) by \(point.minute):00. \(action)")
                best = Candidate(priority: priority, focus: focus)
            }
            if let best {
                if line.metric == .gold { hasGold = true }
                options.append(best)
            }
        }
        // Direct lane differences are useful even before there are enough historical games.
        if !hasGold, let low = record.timeline?.lane.filter({
            (300...record.durationSec).contains($0.seconds) && (-1_000_000 ... -500).contains($0.gold)
        }).min(by: { $0.gold < $1.gold }) {
            let focus = Self(seconds: low.seconds, observation: "\(-low.gold) gold behind your lane opponent",
                             goal: "Aim to halve this gap to \(-low.gold / 2) gold at the same time. Review the preceding rotation.")
            options.append(Candidate(priority: min(1, Double(-low.gold) / 4000), focus: focus))
        }
        if record.hasDeathLog {
            let deaths = record.deaths.filter { (1...record.durationSec).contains($0.time) }.sorted { $0.time < $1.time }
            let early = deaths.filter { $0.time < 840 }
            let group = early.isEmpty ? deaths : early
            if let last = group.last {
                let deadline = early.isEmpty ? "this game" : "before 14:00"
                let count = group.count
                let observation = "\(count) \(count == 1 ? "death" : "deaths") \(deadline)"
                let focus = Self(seconds: last.time, observation: observation,
                                 goal: "Aim for at most \(count - 1) next time. Check vision and nearby allies before this fight.")
                options.append(Candidate(priority: min(1, 0.25 * Double(count)), focus: focus))
            }
        }
        return options.sorted { $0.priority > $1.priority }.prefix(3).map(\.focus)
    }
}
