import AppKit
import CompanionCore
import SwiftUI

/// Artwork is an explicit, whole-catalog request. Neither planner selections
/// nor the contents of a pin determine which files are fetched.
@MainActor @Observable
final class TFTArtwork {
    private(set) var images = [String: NSImage]()
    private(set) var loading = false
    private(set) var attempted = false
    @ObservationIgnored private var request: Task<Void, Never>?

    func clear() {
        request?.cancel()
        request = nil
        loading = false
        attempted = false
        images = [:]
    }

    func load(_ catalog: TFTCatalog) {
        var urls = catalog.itemArtwork
        for unit in catalog.units.prefix(250) { urls[unit.id] = unit.portrait }
        let entries = Array(urls)
        guard !loading, !entries.isEmpty else { return }
        loading = true
        request = Task { [weak self] in
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 15
            config.httpShouldSetCookies = false
            config.urlCache = nil
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            for start in stride(from: 0, to: entries.count, by: 4) {
                guard !Task.isCancelled else { return }
                await withTaskGroup(of: (String, Data?).self) { group in
                    for (key, url) in entries[start..<min(start + 4, entries.count)] {
                        group.addTask {
                            guard let (bytes, response) = try? await session.data(from: url),
                                  (response as? HTTPURLResponse)?.statusCode == 200,
                                  response.url?.host == url.host, bytes.count <= 512_000,
                                  bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { return (key, nil) }
                            return (key, bytes)
                        }
                    }
                    for await (key, bytes) in group {
                        guard !Task.isCancelled, let bytes, let image = NSImage(data: bytes),
                              (1...1024).contains(image.size.width), (1...1024).contains(image.size.height) else { continue }
                        self?.images[key] = image
                    }
                }
            }
            guard !Task.isCancelled else { return }
            self?.loading = false
            self?.attempted = true
            self?.request = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var tftArtwork: TFTArtwork? = nil
}

struct TFTItemIcon: View {
    let name: String
    var size: CGFloat = 24
    @Environment(\.tftArtwork) private var artwork

    private var tint: Color {
        switch TFTItemArt.key(name) {
        case "bfsword", "redbuff", "deathblade", "bloodthirster", "steraksgage", "sunfirecape": .orange
        case "tearofthegoddess", "bluebuff", "spearofshojin", "archangelsstaff", "protectorsvow": .cyan
        case "needlesslylargerod", "rabadonsdeathcap", "jeweledgauntlet", "voidstaff", "edgeofnight": .purple
        case "giantsbelt", "warmogsarmor", "spiritvisage", "morellonomicon", "hextechgunblade": .mint
        case "chainvest", "negatroncloak", "gargoylestoneplate", "bramblevest", "adaptivehelm": .teal
        case "sparringgloves", "thiefsgloves", "strikersflail", "handofjustice": .pink
        default: .yellow
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.18)
        ZStack {
            if let image = artwork?.images[TFTItemArt.key(name)] {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [tint.opacity(0.52), Color.black.opacity(0.8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .background(Color(red: 0.06, green: 0.09, blue: 0.15))
                let symbol = TFTItemArt.symbol(name)
                if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                    Image(nsImage: icon).renderingMode(.template).resizable().scaledToFit()
                        .padding(size * 0.19).foregroundStyle(.white)
                } else {
                    Text(String(name.prefix(2)).uppercased()).font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(tint.opacity(0.8), lineWidth: 0.9))
        .help(name)
        .accessibilityHidden(true)
    }
}
