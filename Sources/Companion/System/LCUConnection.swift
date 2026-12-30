import Foundation
import CompanionCore

/// op.gg with the patch taken from the coordinator's current item catalog at call time (opggclient keys its
/// cache by patch, and the patch is only known after data dragon loads).
final class CurrentPatchOPGG: BaseBuildSource, ChampSelectAdviceSource, ChampionPoolSource {
    private let cacheDir: URL
    private let patch: @Sendable () async -> String?

    init(cacheDir: URL, patch: @escaping @Sendable () async -> String?) {
        self.cacheDir = cacheDir
        self.patch = patch
    }

    func baseBuild(championID: String, role: Role, aram: Bool) async -> BaseBuild? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).baseBuild(championID: championID, role: role, aram: aram)
    }

    func augments(championKey: Int) async -> [AramAugment] {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).augments(championKey: championKey)
    }

    func aramAdvice(championID: String) async -> ChampionAdvice? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).aramAdvice(championID: championID)
    }

    func popularRole(championID: String) async -> Role? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).popularRole(championID: championID)
    }

    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).advice(championID: championID, role: role)
    }

    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).matchupTip(
            championID: championID, championName: championName, opponentID: opponentID,
            opponentName: opponentName, role: role)
    }

    func championPool(gameName: String, tagLine: String, region: String) async -> [PoolChampion]? {
        let p = await patch() ?? "unknown"
        return await OPGGClient(cacheDir: cacheDir, patch: p).championPool(gameName: gameName, tagLine: tagLine,
                                                                           region: region)
    }
}
