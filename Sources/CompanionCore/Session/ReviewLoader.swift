import Foundation

/// Publish the score, rank and timeline as they become available. One bounded retry loop per game:
/// the client's post-game services may still be catching up when the live API shuts down.
@MainActor
final class ReviewLoader {
    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
        task = nil
    }

    func load(_ record: GameRecord, championKey: Int, client: PostGameSource,
              sleep: @escaping @Sendable (Duration) async throws -> Void,
              publish: @escaping @MainActor (GameRecord) -> Void) {
        cancel()
        task = Task {
            var game: ClientResult?
            var updated = record
            var hasTimeline = false
            var requestedPace = false
            for delay in [0, 2, 4, 8, 16, 30] {
                if delay > 0 {
                    do { try await sleep(.seconds(delay)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                if game == nil {
                    game = await client.result(for: record, championKey: championKey)
                    guard let game, !Task.isCancelled else { continue }
                    if let id = record.clientGameID, id != Int64(game.gameID) { return }
                    updated.clientGameID = Int64(game.gameID)
                    updated.queueID = game.queue ?? record.queueID
                    updated.score = game.score ?? record.score
                    updated.role = game.role ?? record.role
                    if updated.tierPace?.role != updated.role || updated.tierPace?.queue != updated.queueID {
                        updated.tierPace = nil
                    }
                    updated.win = game.win ?? record.win
                    updated.confirmedByClient = game.score != nil
                    publish(updated)
                }
                guard let game else { continue }
                let ranked = game.queue.map(LeagueQueue.ranked.contains) == true
                if ranked, updated.rank?.change == nil || updated.rank?.points == nil,
                   let rank = await client.rankedResult(for: game), !Task.isCancelled, updated.rank != rank {
                    updated.rank = rank
                    publish(updated)
                }
                if !hasTimeline, let details = await client.timeline(for: game), !Task.isCancelled {
                    hasTimeline = true
                    updated.timeline = details.timeline
                    if let score = details.score {
                        if updated.confirmedByClient != true {
                            updated.score = score
                            updated.confirmedByClient = true
                        }
                        if updated.score?.goldEarned == nil { updated.score?.goldEarned = score.goldEarned }
                        if updated.score?.ccSeconds == nil { updated.score?.ccSeconds = score.ccSeconds }
                        if updated.score?.vision == nil { updated.score?.vision = score.vision }
                    }
                    var checkpoints = updated.checkpoints ?? [:]
                    for (minute, cs) in details.cs {
                        checkpoints[minute] = FarmCheckpoint(cs: cs, gold: checkpoints[minute]?.gold)
                    }
                    if !checkpoints.isEmpty { updated.checkpoints = checkpoints }
                    publish(updated)
                }
                if ranked, let queue = game.queue, let tier = updated.rank?.tier,
                   let role = updated.role, let source = client as? PaceSource, !requestedPace,
                   updated.tierPace?.tier != TierPace.above(tier) {
                    requestedPace = true
                    updated.tierPace = await source.nextTierPace(role: role, queue: queue, tier: tier)
                    guard !Task.isCancelled else { return }
                    publish(updated)
                }
                if hasTimeline && (!ranked || (updated.rank?.change != nil && updated.rank?.points != nil)) { return }
            }
        }
    }
}
