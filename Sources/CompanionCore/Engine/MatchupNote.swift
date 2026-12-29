import Foundation

extension GameRecord {
    public static let noteLimit = 200

    public mutating func setNote(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        note = clean.isEmpty ? nil : String(clean.prefix(Self.noteLimit))
    }

    /// Only confirmed positions can identify an opposing champion. Never key by a player account.
    public var noteOpponent: String? {
        guard let role, let participants = context?.participants else { return nil }
        let opponents = participants.filter {
            !$0.isMe && !$0.isAlly && $0.position.flatMap(Role.init(livePosition:)) == role
        }
        return opponents.count == 1 ? opponents[0].champion : nil
    }

    public static func reminder(in records: [GameRecord], champion: String, role: Role, opponent: String?) -> String? {
        var general: String?
        for record in records.reversed() where !record.isVoid && record.role == role {
            guard record.champion.caseInsensitiveCompare(champion) == .orderedSame,
                  let text = record.note, !text.isEmpty else { continue }
            if let lane = record.noteOpponent {
                if let opponent, lane.caseInsensitiveCompare(opponent) == .orderedSame { return text }
            } else if general == nil { general = text }
        }
        return general
    }
}
