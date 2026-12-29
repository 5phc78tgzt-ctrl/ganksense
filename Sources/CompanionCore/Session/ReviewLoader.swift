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
            for delay in [0, 2, 4, 8, 16, 30] {
                if delay > 0 {
                    do { try await sleep(.seconds(delay)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                if game == nil {
                    game = await client.result(for: record, championKey: championKey)
                    guard let game, !Task.isCancelled else { continue }
                    updated.queueID = game.queue
                    updated.score = game.score ?? record.score
                    updated.role = game.role ?? record.role
                    updated.win = game.win ?? record.win
                    updated.confirmedByClient = game.score != nil
                    publish(updated)
                }
                guard let game else { continue }
                let ranked = game.queue == 420 || game.queue == 440
                if ranked, updated.rank?.change == nil || updated.rank?.points == nil,
                   let rank = await client.rankedResult(for: game), !Task.isCancelled, updated.rank != rank {
                    updated.rank = rank
                    publish(updated)
                }
                if !hasTimeline, let details = await client.timeline(for: game), !Task.isCancelled {
                    hasTimeline = true
                    updated.timeline = details.timeline
                    var checkpoints = updated.checkpoints ?? [:]
                    for (minute, cs) in details.cs {
                        checkpoints[minute] = FarmCheckpoint(cs: cs, gold: checkpoints[minute]?.gold)
                    }
                    if !checkpoints.isEmpty { updated.checkpoints = checkpoints }
                    publish(updated)
                }
                if hasTimeline && (!ranked || (updated.rank?.change != nil && updated.rank?.points != nil)) { return }
            }
        }
    }
}
