import Foundation

// Synthetic model layer. Shapes mirror what the real Stars / gift UI needs to render,
// but nothing here is convertible to or from TelegramCore types.

public enum GiftAttributeKind: String, Codable, CaseIterable, Identifiable {
    case model
    case backdrop
    case pattern

    public var id: String { self.rawValue }

    var title: String {
        switch self {
        case .model: return "Model"
        case .backdrop: return "Backdrop"
        case .pattern: return "Pattern"
        }
    }
}

public struct GiftAttribute: Codable, Hashable, Identifiable {
    public var id: UUID
    public var kind: GiftAttributeKind
    public var name: String
    /// Relative weight inside its kind pool, shown as chance out of 1000.
    public var rarityPermille: Int
    /// 0...1. Backdrops drive the card tint; other kinds keep it for previews.
    public var hue: Double

    public init(id: UUID = UUID(), kind: GiftAttributeKind, name: String, rarityPermille: Int, hue: Double = 0.6) {
        self.id = id
        self.kind = kind
        self.name = name
        self.rarityPermille = rarityPermille
        self.hue = hue
    }

    var rarityLabel: String {
        String(format: "%.1f%%", Double(self.rarityPermille) / 10.0)
    }
}

public struct SyntheticGift: Codable, Hashable, Identifiable {
    public var id: UUID
    /// Catalog item this instance was bought from. Catalog items point at themselves.
    public var templateId: UUID
    public var title: String
    public var symbol: String
    public var priceStars: Int64
    public var upgradeCostStars: Int64
    public var totalIssued: Int
    public var isUpgraded: Bool
    public var serialNumber: Int?
    public var attributes: [GiftAttribute]
    public var baseHue: Double
    public var isPinned: Bool
    public var acquiredAt: Date

    func attribute(_ kind: GiftAttributeKind) -> GiftAttribute? {
        self.attributes.first { $0.kind == kind }
    }

    var displayHue: Double {
        self.attribute(.backdrop)?.hue ?? self.baseHue
    }

    static func template(_ title: String, symbol: String, price: Int64, upgrade: Int64, issued: Int, hue: Double) -> SyntheticGift {
        let id = UUID()
        return SyntheticGift(
            id: id, templateId: id, title: title, symbol: symbol,
            priceStars: price, upgradeCostStars: upgrade, totalIssued: issued,
            isUpgraded: false, serialNumber: nil, attributes: [],
            baseHue: hue, isPinned: false, acquiredAt: Date()
        )
    }

    static let placeholder = SyntheticGift.template("Removed", symbol: "questionmark", price: 0, upgrade: 0, issued: 1, hue: 0)
}

public struct LedgerEntry: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var date: Date = Date()
    public var delta: Int64
    public var note: String
}

public struct PreviewState: Codable {
    static let currentSchema = 1

    var schema: Int
    var balance: Int64
    var ledger: [LedgerEntry]
    var catalog: [SyntheticGift]
    var inventory: [SyntheticGift]
    var pools: [GiftAttribute]
    /// templateId.uuidString -> last serial handed out
    var serialCounters: [String: Int]

    static func seed() -> PreviewState {
        let catalog: [SyntheticGift] = [
            .template("Lunar Lantern", symbol: "moon.stars.fill", price: 250, upgrade: 25, issued: 15_000, hue: 0.62),
            .template("Glass Fox", symbol: "hare.fill", price: 500, upgrade: 50, issued: 8_000, hue: 0.08),
            .template("Copper Comet", symbol: "sparkles", price: 1_000, upgrade: 100, issued: 3_500, hue: 0.05),
            .template("Velvet Moth", symbol: "leaf.fill", price: 2_500, upgrade: 250, issued: 1_200, hue: 0.80),
            .template("Pocket Nebula", symbol: "circle.hexagongrid.fill", price: 10_000, upgrade: 1_000, issued: 300, hue: 0.72),
        ]
        let pools: [GiftAttribute] = [
            GiftAttribute(kind: .model, name: "Original", rarityPermille: 400),
            GiftAttribute(kind: .model, name: "Midnight", rarityPermille: 250),
            GiftAttribute(kind: .model, name: "Frosted", rarityPermille: 150),
            GiftAttribute(kind: .model, name: "Gilded", rarityPermille: 120),
            GiftAttribute(kind: .model, name: "Ember", rarityPermille: 60),
            GiftAttribute(kind: .model, name: "Prism", rarityPermille: 20),
            GiftAttribute(kind: .backdrop, name: "Ocean", rarityPermille: 300, hue: 0.58),
            GiftAttribute(kind: .backdrop, name: "Moss", rarityPermille: 250, hue: 0.33),
            GiftAttribute(kind: .backdrop, name: "Coral", rarityPermille: 200, hue: 0.02),
            GiftAttribute(kind: .backdrop, name: "Amethyst", rarityPermille: 150, hue: 0.78),
            GiftAttribute(kind: .backdrop, name: "Solar", rarityPermille: 80, hue: 0.12),
            GiftAttribute(kind: .backdrop, name: "Onyx", rarityPermille: 20, hue: 0.0),
            GiftAttribute(kind: .pattern, name: "Dots", rarityPermille: 350),
            GiftAttribute(kind: .pattern, name: "Orbit", rarityPermille: 300),
            GiftAttribute(kind: .pattern, name: "Halo", rarityPermille: 200),
            GiftAttribute(kind: .pattern, name: "Crown", rarityPermille: 120),
            GiftAttribute(kind: .pattern, name: "Void", rarityPermille: 30),
        ]
        return PreviewState(
            schema: currentSchema,
            balance: 5_000,
            ledger: [LedgerEntry(delta: 5_000, note: "seed")],
            catalog: catalog,
            inventory: [],
            pools: pools,
            serialCounters: [:]
        )
    }
}

public enum PreviewError: LocalizedError, Equatable {
    case insufficientBalance(needed: Int64, have: Int64)
    case alreadyUpgraded
    case notFound
    case emptyPool(GiftAttributeKind)
    case issueExhausted(Int)

    public var errorDescription: String? {
        switch self {
        case let .insufficientBalance(needed, have):
            return "Insufficient synthetic balance: need \(needed.formatted()), have \(have.formatted())"
        case .alreadyUpgraded:
            return "Already upgraded — revert it first"
        case .notFound:
            return "Item no longer exists"
        case let .emptyPool(kind):
            return "\(kind.title) pool is empty or all weights are 0"
        case let .issueExhausted(total):
            return "All \(total.formatted()) serials issued"
        }
    }
}

enum AttributeRoller {
    static func roll(_ options: [GiftAttribute]) -> GiftAttribute? {
        let total = options.reduce(0) { $0 + max(0, $1.rarityPermille) }
        guard total > 0 else { return nil }
        var pick = Int.random(in: 0 ..< total)
        for option in options {
            let weight = max(0, option.rarityPermille)
            if pick < weight { return option }
            pick -= weight
        }
        return options.last
    }
}

/// djb2 — String.hashValue is reseeded per launch, patterns must stay stable.
func stableHash(_ s: String) -> UInt64 {
    s.unicodeScalars.reduce(UInt64(5381)) { ($0 &<< 5) &+ $0 &+ UInt64($1.value) }
}
