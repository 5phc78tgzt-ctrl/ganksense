public enum Role: String, Codable, Sendable, CaseIterable {
    case top, jungle, mid, adc, support

    public init?(lcuPosition: String) {
        switch lcuPosition.lowercased() {
        case "top": self = .top
        case "jungle": self = .jungle
        case "middle", "mid": self = .mid
        case "bottom", "bot", "adc": self = .adc
        case "utility", "support": self = .support
        default: return nil
        }
    }

    public init?(livePosition: String) {
        self.init(lcuPosition: livePosition)
    }
}
