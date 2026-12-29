import Foundation

/// Reports real network attempts only. Cache hits, URLs, IDs and error payloads never enter diagnostics.
public actor ProviderActivity {
    public static let shared = ProviderActivity()
    public private(set) var lastAnswer: Date?
    public private(set) var failed = false

    func record(success: Bool) {
        failed = !success
        if success { lastAnswer = Date() }
    }
}

public enum ConnectionState: String, Sendable {
    case absent = "Not running"
    case waiting = "Waiting for a response"
    case connected = "Connected"
    case unavailable = "No response"
}

public enum SetupStatus {
    public static func displayMode(_ mode: String?) -> String {
        guard let mode, !mode.isEmpty, mode.count <= 30, mode.utf8.allSatisfy({
            (65...90).contains($0) || (48...57).contains($0) || $0 == 95
        }) else { return "Unknown" }
        return mode
    }

    /// Use a fixed set of fields and a known mode list for clipboard output.
    public static func diagnostics(version: String, os: String, client: ConnectionState, live: ConnectionState,
                                   mode: String?, online: Bool, failed: Bool, windowFound: Bool) -> String {
        let known = ["CLASSIC", "PRACTICETOOL", "SWIFTPLAY", "ARAM", "ARAM_MAYHEM", "CHERRY", "URF", "TFT"]
        let value = mode.flatMap { known.contains($0) ? $0 : nil } ?? (mode == nil ? "None" : "Other")
        let provider = online ? (failed ? "Last request failed" : "Enabled") : "Off"
        return ["ganksense " + version, "macOS " + os, "Client " + client.rawValue, "Live " + live.rawValue,
                "Mode " + value, "OP.GG " + provider, windowFound ? "Game window found" : "Game window absent"]
            .joined(separator: "\n")
    }
}
