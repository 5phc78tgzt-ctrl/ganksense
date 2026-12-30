import SwiftUI
import AppKit
import CompanionCore

/// data dragon item pngs: on-disk cache under `caches/<app>/icons/<version>/<id>.png`, one download per icon
/// (in-flight requests are shared). returns bytes; images are decoded on the main actor by `itemiconstore`.
actor ItemIconCache {
    static let shared = ItemIconCache()

    private let root: URL
    private let session: URLSession
    private var inFlight: [URL: Task<Data?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        root = caches.appendingPathComponent(AppInfo.name, isDirectory: true).appendingPathComponent("icons", isDirectory: true)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
        let root = self.root
        Task.detached(priority: .background) { PatchCache.prune(root) }
    }

    func data(for url: URL) async -> Data? {
        let file = diskURL(for: url)
        if let data = try? Data(contentsOf: file) { return data }
        if let task = inFlight[url] { return await task.value }
        let session = self.session
        let generation = DownloadCache.shared.generation
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
            DownloadCache.shared.write(data, to: file, generation: generation)
            return data
        }
        inFlight[url] = task
        let data = await task.value
        inFlight[url] = nil
        return data
    }

    /// `…/cdn/<version>/img/item/<id>.png` → `icons/<version>/<id>.png`.
    private func diskURL(for url: URL) -> URL {
        let parts = url.pathComponents
        let version = parts.count >= 4 ? parts[parts.count - 4] : "unknown"
        return root.appendingPathComponent(version, isDirectory: true).appendingPathComponent(url.lastPathComponent)
    }
}

/// decoded icons kept in memory for the life of the process (a game uses a few dozen).
@MainActor
enum ItemIconStore {
    private static var images: [URL: NSImage] = [:]

    static func cached(_ url: URL) -> NSImage? { images[url] }

    static func loadWithRetry(_ url: URL) async -> NSImage? {
        for delay in [0, 2, 8, 30] {
            if delay > 0 { do { try await Task.sleep(for: .seconds(delay)) } catch { return nil } }
            guard !Task.isCancelled else { return nil }
            if let image = await load(url), !Task.isCancelled { return image }
        }
        return nil
    }

    static func load(_ url: URL) async -> NSImage? {
        if let image = images[url] { return image }
        guard let data = await ItemIconCache.shared.data(for: url), let image = NSImage(data: data) else { return nil }
        images[url] = image
        return image
    }
}

/// square item icon in a gold league frame; use the item name while loading or offline.
struct ItemIcon: View {
    let url: URL?
    var size: CGFloat = 36
    var frameColor: Color = LeagueTheme.gold

    var itemName: String? = nil

    @State private var loaded: (url: URL, image: NSImage)?

    static func shortName(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        guard let first = words.first else { return "?" }
        if first.allSatisfy(\.isNumber) { return String(first.prefix(5)) }
        if words.count == 1 { return first.prefix(3).uppercased() }
        return String(words.prefix(3).compactMap(\.first)).uppercased()
    }

    private var currentImage: NSImage? {
        guard let url else { return nil }
        if let loaded, loaded.url == url { return loaded.image }
        return ItemIconStore.cached(url)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 2, style: .circular)
        ZStack {
            shape.fill(LinearGradient(colors: [LeagueTheme.navy, LeagueTheme.navyDeep], startPoint: .top, endPoint: .bottom))
            if let image = currentImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else if let itemName {
                Text(Self.shortName(itemName))
                    .font(LeagueTheme.body(size * 0.39, .semibold))
                    .foregroundStyle(LeagueTheme.gold)
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .frame(width: size * 0.86)
            } else {
                Rectangle()
                    .strokeBorder(LeagueTheme.bronze.opacity(0.6), lineWidth: 1)
                    .frame(width: size * 0.32, height: size * 0.32)
                    .rotationEffect(.degrees(45))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.inset(by: 1).strokeBorder(.black.opacity(0.6), lineWidth: 1))
        .overlay(shape.strokeBorder(frameColor, lineWidth: 1))
        .task(id: url) {
            guard let url else { loaded = nil; return }
            if let image = await ItemIconStore.loadWithRetry(url), !Task.isCancelled { loaded = (url, image) }
        }
        .accessibilityHidden(true)
    }
}
