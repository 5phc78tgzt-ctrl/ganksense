import AppKit
import CryptoKit
import CompanionCore
import SwiftUI

/// Artwork is fetched in bounded batches by catalog revision. Neither planner selections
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
        var urls = catalog.itemArtwork.merging(catalog.otherArtwork,uniquingKeysWith:{ first,_ in first })
        for unit in catalog.units.prefix(250) { urls[unit.id] = unit.portrait }
        let entries = urls.filter { images[$0.key] == nil }.sorted { a,b in
            let last = { (key:String) in key.hasPrefix("augment:") }
            return last(a.key) == last(b.key) ? a.key < b.key : !last(a.key)
        }
        let cache = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?
            .appendingPathComponent(AppInfo.name).appendingPathComponent("tft-art")
        let generation = DownloadCache.shared.generation
        let revision = catalog.imageRevision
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
                            let digest = SHA256.hash(data:Data((revision + url.absoluteString).utf8))
                            let path = digest.map { String(format:"%02x",$0) }.joined() + ".png"
                            let file = cache?.appendingPathComponent(path)
                            if let file, let bytes = try? Data(contentsOf:file), bytes.count <= 512_000,
                               bytes.starts(with:[137,80,78,71,13,10,26,10]) { return (key,bytes) }
                            for attempt in 0..<2 {
                                guard !Task.isCancelled else { break }
                                if attempt > 0 { try? await Task.sleep(for:.seconds(1)) }
                                guard let (bytes,response) = try? await session.data(from:url),
                                      response.url?.host == url.host, response.url?.scheme == "https",
                                      let http = response as? HTTPURLResponse else { continue }
                                if http.statusCode == 404 { break }
                                guard http.statusCode == 200, bytes.count <= 512_000,
                                      bytes.starts(with:[137,80,78,71,13,10,26,10]) else { continue }
                                if let file { DownloadCache.shared.write(bytes,to:file,generation:generation) }
                                return (key,bytes)
                            }
                            return (key,nil)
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

struct TFTBadgeImage:View {
    let key:String
    @Environment(\.tftArtwork) private var artwork
    var body:some View {
        if let image = artwork?.images[key] {
            Image(nsImage:image).resizable().scaledToFit().frame(width:19,height:19).accessibilityHidden(true)
        }
    }
}

struct TFTStrip:View {
    let names:[String]
    var size:CGFloat = 18
    var body:some View {
        HStack(spacing:2) {
            ForEach(Array(names.enumerated()),id:\.offset) { _,name in TFTItemIcon(name:name,size:size).help(name) }
        }.fixedSize()
    }
}
