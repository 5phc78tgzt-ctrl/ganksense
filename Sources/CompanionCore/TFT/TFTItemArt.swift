import Foundation

/// A fixed fallback for each Library entry. A refreshed name never inherits
/// the art for a different item just because its ingredients happen to match.
package enum TFTItemArt {
    package static func key(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    package static func url(for path: String) -> URL? {
        let path = path.lowercased()
        guard path.utf8.count <= 200, path.hasPrefix("assets/") || path.hasPrefix("tft/plugins/"),
              let ext = ["tex", "dds", "png"].first(where: { path.hasSuffix("." + $0) }) else { return nil }
        let stem = path.dropLast(ext.count + 1)
        guard stem.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_-".contains($0)) }
        }) else { return nil }
        return URL(string: "https://raw.communitydragon.org/latest/game/\(stem).png")
    }

    package static func item(in line: String, catalog: TFTCatalog?) -> String? {
        let text = line.replacingOccurrences(of: "’", with: "'").lowercased()
        let names = catalog?.items.map(\.name) ?? []
        let candidates = names + TFTRecipeBook.all.map(\.name)
        return candidates.filter {
            text.contains($0.replacingOccurrences(of: "’", with: "'").lowercased())
        }.max { $0.count < $1.count }
    }

    package static func symbol(_ name: String) -> String {
        switch key(name) {
        case "bfsword": "bolt.fill"
        case "recurvebow": "arrow.up.right"
        case "needlesslylargerod": "wand.and.stars"
        case "tearofthegoddess": "drop.fill"
        case "chainvest": "tshirt.fill"
        case "negatroncloak": "shield.lefthalf.filled"
        case "giantsbelt": "rectangle.inset.filled"
        case "sparringgloves": "hand.raised.fill"
        case "spatula": "fork.knife"
        case "fryingpan": "frying.pan.fill"
        case "deathblade": "bolt.horizontal.fill"
        case "giantslayer": "scope"
        case "hextechgunblade": "bolt.heart.fill"
        case "spearofshojin": "arrow.up.right.circle.fill"
        case "edgeofnight": "moon.stars.fill"
        case "bloodthirster": "drop.circle.fill"
        case "steraksgage": "hand.raised.circle.fill"
        case "infinityedge": "infinity"
        case "redbuff": "flame.fill"
        case "guinsoosrageblade": "bolt.badge.clock.fill"
        case "voidstaff": "wand.and.rays"
        case "titansresolve": "shield.fill"
        case "krakensfury": "water.waves"
        case "nashorstooth": "triangle.fill"
        case "lastwhisper": "arrow.right.to.line"
        case "rabadonsdeathcap": "graduationcap.fill"
        case "archangelsstaff": "sparkles"
        case "crownguard": "crown"
        case "ionicspark": "bolt.circle.fill"
        case "morellonomicon": "book.closed.fill"
        case "jeweledgauntlet": "diamond.fill"
        case "bluebuff": "drop.triangle.fill"
        case "protectorsvow": "shield.checkered"
        case "adaptivehelm": "shield.righthalf.filled"
        case "spiritvisage": "theatermasks.fill"
        case "handofjustice": "scalemass.fill"
        case "bramblevest": "leaf.fill"
        case "gargoylestoneplate": "mountain.2.fill"
        case "sunfirecape": "sun.max.fill"
        case "steadfastheart": "heart.fill"
        case "dragonsclaw": "flame.circle.fill"
        case "evenshroud": "moon.haze.fill"
        case "quicksilver": "hare.fill"
        case "warmogsarmor": "heart.circle.fill"
        case "strikersflail": "burst.fill"
        case "thiefsgloves": "hand.raised.fingers.spread.fill"
        case "tacticianscrown": "crown.fill"
        case "tacticianscape": "flag.fill"
        case "tacticiansshield": "checkmark.shield.fill"
        default: "square.dashed"
        }
    }
}
