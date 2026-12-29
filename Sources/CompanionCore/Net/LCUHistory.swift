import Foundation

extension LCUClient: HistorySource {
    public func historyPage(offset: Int, catalog: ChampionCatalog) async -> HistoryPage? {
        let path = "/lol-match-history/v1/products/lol/current-summoner/matches?begIndex=\(offset)&endIndex=\(offset + 19)"
        guard let user = Self.object(await reviewData("/lol-summoner/v1/current-summoner")),
              let data = await reviewData(path) else { return nil }
        return Self.decodeHistoryPage(data, catalog: catalog, puuid: user["puuid"] as? String,
                                      summonerID: user["summonerId"] as? Int)
    }

    static func decodeHistoryPage(_ data: Data, catalog: ChampionCatalog, puuid: String?,
                                  summonerID: Int?) -> HistoryPage? {
        guard let list = object(data)?["games"] as? Object, let games = list["games"] as? [Object] else { return nil }
        let records = games.compactMap { game -> GameRecord? in
            guard let queue = game["queueId"] as? Int, LeagueQueue.rift.contains(queue),
                  game["isCustomGame"] as? Bool != true, game["gameType"] as? String != "CUSTOM_GAME",
                  !(game["participants"] as? [Object] ?? []).contains(where: { $0["isBot"] as? Bool == true }),
                  let seconds = game["gameDuration"] as? Double, (300...86400).contains(seconds),
                  let creation = game["gameCreation"] as? Double, (1...4_102_444_800_000).contains(creation),
                  let me = currentPlayer(game, puuid: puuid, summonerID: summonerID),
                  let key = me["championId"] as? Int, let champion = catalog.champion(key: key),
                  let stats = me["stats"] as? Object, let win = stats["win"] as? Bool,
                  let score = scoreline(stats) else { return nil }
            let date = Date(timeIntervalSince1970: creation / 1000)
            var record = GameRecord(id: "\(Int(creation / 1000))-\(champion.id)", date: date, champion: champion.id,
                                    role: role(of: me), win: win, goalResult: nil, deaths: [],
                                    durationSec: seconds, isVoid: false)
            record.score = score
            record.clientGameID = (game["gameId"] as? Int64).flatMap { $0 > 0 ? $0 : nil }
            record.queueID = queue
            record.confirmedByClient = true
            record.imported = true
            return record
        }
        return HistoryPage(records: records, count: games.count)
    }
}
