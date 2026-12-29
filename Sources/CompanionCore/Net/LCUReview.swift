import Foundation

/// Local client data varies by patch. Require positive identity checks before accepting any result.
/// Never keep raw responses, display names, summoner IDs, PUUIDs or the other nine scorelines.
extension LCUClient: PostGameSource {
    typealias Object = [String: Any]

    func reviewData(_ path: String) async -> Data? {
        guard !Task.isCancelled, let (data, status) = try? await get(path), (200..<300).contains(status) else { return nil }
        return data
    }

    static func object(_ data: Data?) -> Object? {
        guard let data else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? Object
    }

    public func result(for record: GameRecord, championKey: Int) async -> ClientResult? {
        let flow = Self.object(await reviewData("/lol-gameflow/v1/session"))
        let game = flow?["gameData"] as? Object
        if let gameID = game?["gameId"] as? Int, gameID > 0,
           let data = await reviewData("/lol-end-of-game/v1/eog-stats-block"),
           let result = Self.decodeEnd(data, gameID: gameID, championKey: championKey,
                                       duration: record.durationSec, queue: (game?["queue"] as? Object)?["id"] as? Int) {
            return result
        }
        // Some client versions clear gameflow before making the end block available.
        guard let recent = try? await recentMatches(count: 1), let match = recent.first,
              match.gameId > 0, match.championKey == championKey,
              abs(match.start.timeIntervalSince(record.date)) < 180,
              abs(Double(match.durationSec) - record.durationSec) < 120 else { return nil }
        return ClientResult(gameID: match.gameId, championKey: championKey, queue: match.queueId,
                            role: record.role, win: match.win, score: nil)
    }

    static func decodeEnd(_ data: Data, gameID: Int, championKey: Int, duration: Double, queue: Int?) -> ClientResult? {
        guard let block = object(data), block["gameId"] as? Int == gameID,
              let seconds = block["gameLength"] as? Double, abs(seconds - duration) < 120,
              let local = block["summonerId"] as? Int, local > 0,
              let teams = block["teams"] as? [Object],
              let team = teams.first(where: { $0["isPlayerTeam"] as? Bool == true }),
              let players = team["players"] as? [Object],
              let player = players.first(where: { $0["summonerId"] as? Int == local }),
              player["championId"] as? Int == championKey else { return nil }
        let stats = player["stats"] as? Object ?? [:]
        let role = [player["detectedTeamPosition"], player["selectedPosition"]]
            .compactMap { $0 as? String }.compactMap { Role(lcuPosition: $0) }.first
        return ClientResult(gameID: gameID, championKey: championKey, queue: block["queueId"] as? Int ?? queue,
                            role: role, win: team["isWinningTeam"] as? Bool, score: scoreline(stats))
    }

    static func scoreline(_ stats: Object) -> Scoreline? {
        guard let kills = (stats["CHAMPIONS_KILLED"] ?? stats["kills"]) as? Int,
              let deaths = (stats["NUM_DEATHS"] ?? stats["deaths"]) as? Int,
              let assists = (stats["ASSISTS"] ?? stats["assists"]) as? Int,
              let minions = (stats["MINIONS_KILLED"] ?? stats["totalMinionsKilled"]) as? Int else { return nil }
        let jungle = (stats["NEUTRAL_MINIONS_KILLED"] ?? stats["neutralMinionsKilled"]) as? Int ?? 0
        guard [kills, deaths, assists, minions, jungle].allSatisfy({ (0...10000).contains($0) }) else { return nil }
        return Scoreline(kills: kills, deaths: deaths, assists: assists, cs: minions + jungle)
    }

    public func rankedResult(for game: ClientResult) async -> RankedResult? {
        guard game.queue == 420 || game.queue == 440 else { return nil }
        let delta = await reviewData("/lol-ranked/v1/current-lp-change-notification")
        let current = await reviewData("/lol-ranked/v1/current-ranked-stats")
        return Self.decodeRank(delta: delta, current: current, game: game)
    }

    static func decodeRank(delta: Data?, current: Data?, game: ClientResult) -> RankedResult? {
        guard game.queue == 420 || game.queue == 440 else { return nil }
        let key = game.queue == 420 ? soloQueue : "RANKED_FLEX_SR"
        let stats = object(current)
        let entry = (stats?["queueMap"] as? [String: Object])?[key]
            ?? (stats?["queues"] as? [Object])?.first { $0["queueType"] as? String == key }
        let notification = object(delta)
        let queue = notification?["queueType"] as? String
        let matching = notification?["gameId"] as? Int == game.gameID && (queue == nil || queue == key)
            ? notification : nil
        let points = (matching?["leaguePoints"] ?? entry?["leaguePoints"]) as? Int
        let change = matching?["leaguePointsDelta"] as? Int
        guard points != nil || change != nil else { return nil }
        return RankedResult(tier: (matching?["tier"] ?? entry?["tier"]) as? String,
                            division: (matching?["division"] ?? entry?["division"]) as? String,
                            points: points, change: change)
    }

    public func timeline(for game: ClientResult) async -> TimelineResult? {
        guard let user = Self.object(await reviewData("/lol-summoner/v1/current-summoner")),
              let details = await reviewData("/lol-match-history/v1/games/\(game.gameID)"),
              let data = await reviewData("/lol-match-history/v1/game-timelines/\(game.gameID)") else { return nil }
        return Self.decodeTimeline(data, details: details, puuid: user["puuid"] as? String,
                                   summonerID: user["summonerId"] as? Int, game: game)
    }

    static func role(of player: Object) -> Role? {
        for key in ["teamPosition", "individualPosition", "detectedTeamPosition"] {
            if let position = player[key] as? String, let role = Role(lcuPosition: position) { return role }
        }
        guard let timeline = player["timeline"] as? Object, let lane = timeline["lane"] as? String else { return nil }
        if lane == "BOTTOM" {
            switch timeline["role"] as? String {
            case "DUO_SUPPORT": return .support
            case "DUO_CARRY": return .adc
            default: return nil
            }
        }
        return lane == "MID" ? .mid : Role(lcuPosition: lane)
    }

    static func ownParticipant(_ match: Object, puuid: String?, summonerID: Int?) -> Int? {
        guard let identities = match["participantIdentities"] as? [Object] else { return nil }
        let matches = identities.filter { identity in
            guard let player = identity["player"] as? Object else { return false }
            if let id = player["puuid"] as? String, !id.isEmpty { return id == puuid }
            guard let summonerID, summonerID > 0 else { return false }
            return player["summonerId"] as? Int == summonerID
        }
        guard matches.count == 1 else { return nil }
        return matches.first?["participantId"] as? Int
    }

    static func decodeTimeline(_ data: Data, details: Data, puuid: String?, summonerID: Int? = nil,
                               game: ClientResult) -> TimelineResult? {
        guard let match = object(details), match["gameId"] as? Int == game.gameID,
              let local = ownParticipant(match, puuid: puuid, summonerID: summonerID), local > 0,
              let players = match["participants"] as? [Object],
              let me = players.first(where: { $0["participantId"] as? Int == local }),
              me["championId"] as? Int == game.championKey, let team = me["teamId"] as? Int,
              let frames = object(data)?["frames"] as? [Object], !frames.isEmpty else { return nil }
        let position = role(of: me) ?? game.role
        let opponents = players.filter {
            guard let other = $0["teamId"] as? Int, let position else { return false }
            return other != team && role(of: $0) == position
        }
        let enemy = opponents.count == 1 ? opponents.first?["participantId"] as? Int : nil
        var result = TimelineResult()
        for frame in frames {
            for event in frame["events"] as? [Object] ?? [] {
                guard event["type"] as? String == "CHAMPION_KILL", event["victimId"] as? Int == local,
                      let position = event["position"] as? Object,
                      let x = position["x"] as? Int, let y = position["y"] as? Int,
                      (0...15000).contains(x), (0...15000).contains(y),
                      let time = event["timestamp"] as? Double, time > 0 else { continue }
                result.timeline.deaths.append(.init(seconds: time / 1000, x: x, y: y))
            }
            guard let milliseconds = frame["timestamp"] as? Double, milliseconds >= 0,
                  let players = frame["participantFrames"] as? [String: Object],
                  let mine = players[String(local)] else { continue }
            let seconds = milliseconds / 1000
            if let minute = FarmCheckpoint.minute(at: seconds),
               let cs = mine["minionsKilled"] as? Int, let jungle = mine["jungleMinionsKilled"] as? Int,
               (0...10000).contains(cs), (0...10000).contains(jungle) {
                result.cs[minute] = cs + jungle
            }
            guard let enemy, let other = players[String(enemy)],
                  let gold = mine["totalGold"] as? Int, let xp = mine["xp"] as? Int,
                  let otherGold = other["totalGold"] as? Int, let otherXP = other["xp"] as? Int,
                  [gold, xp, otherGold, otherXP].allSatisfy({ (0...1_000_000).contains($0) }) else { continue }
            result.timeline.lane.append(.init(seconds: seconds, gold: gold - otherGold, xp: xp - otherXP))
        }
        guard !result.timeline.lane.isEmpty || !result.timeline.deaths.isEmpty || !result.cs.isEmpty else { return nil }
        return result
    }
}
