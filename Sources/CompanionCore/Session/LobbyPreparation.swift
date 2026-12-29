import Observation

@MainActor @Observable
public final class LobbyPreparation {
    public private(set) var picks: [LobbyPick] = []
    public private(set) var message: String?
    public private(set) var busy = false
    @ObservationIgnored private var request: Task<Void, Never>?

    func update(_ next: [LobbyPick]) {
        guard next != picks else { return }
        request?.cancel()
        request = nil
        picks = next
        message = nil
        busy = false
    }

    func prepare(_ pick: LobbyPick, championID: String, source: ChampSelectAdviceSource, client: LobbySource) {
        guard !busy, picks.contains(pick) else { return }
        busy = true
        message = "Preparing runes…"
        request = Task { [weak self] in
            let advice = await source.advice(championID: championID, role: pick.role)
            guard !Task.isCancelled, let self else { return }
            guard let page = advice?.runes else {
                busy = false
                message = "No rune page available"
                return
            }
            let result = await client.prepareLobbyRunes(page, for: pick)
            guard !Task.isCancelled else { return }
            busy = false
            message = switch result {
            case .applied: "Choose ganksense Swiftplay \(pick.id + 1) in this slot."
            case .noFreeSlot: "No free rune page"
            case .invalidPage: "Invalid rune page"
            case .selectionChanged: "Your lobby picks changed"
            case .failed: "Check your picks and the League client"
            case .unverified: "Couldn’t verify the active rune page"
            }
        }
    }
}
