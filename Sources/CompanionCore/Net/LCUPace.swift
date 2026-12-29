import Foundation

public protocol PaceSource: Sendable {
    func paceQueue() async -> Int?
    func nextTierPace(role: Role, queue: Int, tier: String?) async -> TierPace?
}

extension Role {
    var careerPosition: String {
        switch self {
        case .top: "TOP"
        case .jungle: "JUNGLE"
        case .mid: "MID"
        case .adc: "BOTTOM"
        case .support: "SUPPORT"
        }
    }
}

extension LCUClient: PaceSource {
    public func paceQueue() async -> Int? {
        guard let data = await reviewData("/lol-gameflow/v1/session") else { return nil }
        return Self.decodePaceQueue(data)
    }

    static func decodePaceQueue(_ data: Data) -> Int? {
        guard let flow = object(data), let phase = flow["phase"] as? String,
              ["GameStart", "InProgress", "Reconnect"].contains(phase),
              let game = flow["gameData"] as? Object, let queue = game["queue"] as? Object,
              let id = queue["id"] as? Int, id > 0 else { return nil }
        return id
    }

    public func nextTierPace(role: Role, queue: Int, tier: String?) async -> TierPace? {
        guard queue == 420 || queue == 440 else { return nil }
        var current = tier
        if current == nil {
            let key = queue == 420 ? Self.soloQueue : "RANKED_FLEX_SR"
            let stats = Self.object(await reviewData("/lol-ranked/v1/current-ranked-stats"))
            let entry = (stats?["queueMap"] as? [String: Object])?[key]
                ?? (stats?["queues"] as? [Object])?.first { $0["queueType"] as? String == key }
            current = entry?["tier"] as? String
        }
        guard let higher = TierPace.above(current) else { return nil }
        let name = queue == 420 ? "rank5solo" : "rank5flex"
        let path = "/lol-career-stats/v1/position-averages/\(role.careerPosition)/\(higher)/\(name)"
        guard let data = await reviewData(path) else { return nil }
        return Self.decodePace(data, role: role, queue: queue, tier: higher)
    }

    static func decodePace(_ data: Data, role: Role, queue: Int, tier: String) -> TierPace? {
        guard queue == 420 || queue == 440, let root = object(data), root["rankTier"] as? String == tier,
              root["position"] as? String == role.careerPosition,
              root["queueType"] as? String == (queue == 420 ? "rank5solo" : "rank5flex"),
              let stats = root["stats"] as? Object else { return nil }
        func rate(_ keys: [String], max: Double) -> Double? {
            for (key, value) in stats where keys.contains(key.lowercased().replacingOccurrences(of: "_", with: "")) {
                guard let number = value as? NSNumber, String(cString: number.objCType) != "c" else { continue }
                if number.doubleValue > 0 && number.doubleValue <= max { return number.doubleValue }
            }
            return nil
        }
        let cs = rate(["csperminute", "creepscoreperminute"], max: 30)
        let gold = rate(["goldperminute", "goldearnedperminute"], max: 2500)
        let cc = rate(["timeccingothersperminute"], max: 300)
        let vision = rate(["visionscoreperminute"], max: 20)
        guard cs != nil || gold != nil || cc != nil || vision != nil else { return nil }
        return TierPace(queue: queue, role: role, tier: tier, cs: cs, gold: gold, cc: cc, vision: vision)
    }
}
