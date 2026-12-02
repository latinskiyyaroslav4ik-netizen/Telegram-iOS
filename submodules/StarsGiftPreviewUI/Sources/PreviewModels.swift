import Foundation

// Synthetic model layer. Foundation only: no TelegramCore / Postbox types, nothing here can be
// converted to or from real account data. Every type decodes older sandbox files (schema 1)
// by defaulting fields that did not exist then.

public enum GiftAttributeKind: String, Codable, CaseIterable, Identifiable {
    case model
    case backdrop
    case pattern

    public var id: String { self.rawValue }

    var title: String {
        switch self {
        case .model: return "Model"
        case .backdrop: return "Backdrop"
        case .pattern: return "Symbol"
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
    /// Symbol kind: SF Symbol repeated in the card's pattern layer.
    public var symbolName: String?
    /// Model kind: user-supplied image (file in the sandbox image folder) drawn as the model layer.
    public var imageFile: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, name, rarityPermille, hue, symbolName, imageFile
    }

    public init(id: UUID = UUID(), kind: GiftAttributeKind, name: String, rarityPermille: Int, hue: Double = 0.6, symbolName: String? = nil, imageFile: String? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.rarityPermille = rarityPermille
        self.hue = hue
        self.symbolName = symbolName
        self.imageFile = imageFile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.kind = try c.decode(GiftAttributeKind.self, forKey: .kind)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Unnamed"
        self.rarityPermille = try c.decodeIfPresent(Int.self, forKey: .rarityPermille) ?? 100
        self.hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 0.6
        self.symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName)
        self.imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
    }

    var rarityLabel: String {
        String(format: "%.1f%%", Double(self.rarityPermille) / 10.0)
    }
}

// MARK: - Users

public struct SandboxUser: Codable, Hashable, Identifiable {
    public static let selfId = UUID(uuidString: "5A0D0000-0000-4000-8000-00000000005E")!

    public var id: UUID
    public var name: String
    public var hue: Double
    public var username: String?
    public var bio: String?
    /// File in the sandbox image folder.
    public var avatarFile: String?

    enum CodingKeys: String, CodingKey {
        case id, name, hue, username, bio, avatarFile
    }

    public init(id: UUID = UUID(), name: String, hue: Double, username: String? = nil, bio: String? = nil, avatarFile: String? = nil) {
        self.id = id
        self.name = name
        self.hue = hue
        self.username = username
        self.bio = bio
        self.avatarFile = avatarFile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Sandbox User"
        self.hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 0.5
        self.username = try c.decodeIfPresent(String.self, forKey: .username)
        self.bio = try c.decodeIfPresent(String.self, forKey: .bio)
        self.avatarFile = try c.decodeIfPresent(String.self, forKey: .avatarFile)
    }

    public var isSelf: Bool { self.id == SandboxUser.selfId }

    var initials: String {
        let parts = self.name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    static func seedUsers() -> [SandboxUser] {
        return [
            SandboxUser(id: SandboxUser.selfId, name: "You", hue: 0.58, username: "you_sandbox", bio: "Your sandbox profile"),
            SandboxUser(name: "Sandbox Alpha", hue: 0.02, username: "alpha_sandbox", bio: "Fictional test user"),
            SandboxUser(name: "Sandbox Beta", hue: 0.33, username: "beta_sandbox", bio: "Fictional test user"),
            SandboxUser(name: "Sandbox Gamma", hue: 0.78, username: "gamma_sandbox", bio: "Fictional test user"),
            SandboxUser(name: "Sandbox Delta", hue: 0.12, username: "delta_sandbox", bio: "Fictional test user"),
        ]
    }
}

// MARK: - Gifts

public struct SyntheticGift: Codable, Hashable, Identifiable {
    public var id: UUID
    /// Catalog item this instance came from. Catalog items point at themselves.
    public var templateId: UUID
    public var title: String
    public var symbol: String
    public var priceStars: Int64
    public var upgradeCostStars: Int64
    /// Supply. For catalog items: total that can ever be acquired.
    public var totalIssued: Int
    public var isUpgraded: Bool
    public var serialNumber: Int?
    public var attributes: [GiftAttribute]
    public var baseHue: Double
    public var isPinned: Bool
    public var acquiredAt: Date
    /// nil on catalog templates; the sandbox user holding this instance otherwise.
    public var ownerId: UUID?
    public var isHidden: Bool
    public var senderId: UUID?
    public var message: String?
    public var isAnonymous: Bool
    /// Catalog templates only: instances acquired so far (counts against `totalIssued`).
    public var soldCount: Int
    /// Catalog templates only: whether the item can still be acquired at all.
    public var isLimited: Bool
    /// Custom image (file in the sandbox image folder) used instead of the SF Symbol.
    public var imageFile: String?

    func attribute(_ kind: GiftAttributeKind) -> GiftAttribute? {
        self.attributes.first { $0.kind == kind }
    }

    var displayHue: Double {
        self.attribute(.backdrop)?.hue ?? self.baseHue
    }

    var remainingSupply: Int {
        return self.isLimited ? max(0, self.totalIssued - self.soldCount) : Int.max
    }

    /// Lowest attribute weight: the rarest trait decides how rare the collectible is.
    var rarityPermille: Int? {
        guard self.isUpgraded, !self.attributes.isEmpty else { return nil }
        return self.attributes.map(\.rarityPermille).min()
    }

    static func template(_ title: String, symbol: String, price: Int64, upgrade: Int64, issued: Int, hue: Double, limited: Bool = true) -> SyntheticGift {
        let id = UUID()
        return SyntheticGift(
            id: id, templateId: id, title: title, symbol: symbol,
            priceStars: price, upgradeCostStars: upgrade, totalIssued: issued,
            isUpgraded: false, serialNumber: nil, attributes: [],
            baseHue: hue, isPinned: false, acquiredAt: Date(),
            ownerId: nil, isHidden: false, senderId: nil, message: nil, isAnonymous: false,
            soldCount: 0, isLimited: limited, imageFile: nil
        )
    }

    /// A fresh owned instance of a catalog template.
    func instance(owner: UUID, sender: UUID?, message: String?, anonymous: Bool) -> SyntheticGift {
        var item = self
        item.id = UUID()
        item.templateId = self.id
        item.acquiredAt = Date()
        item.isPinned = false
        item.isHidden = false
        item.ownerId = owner
        item.senderId = sender
        item.message = message
        item.isAnonymous = anonymous
        item.soldCount = 0
        return item
    }

    static let placeholder = SyntheticGift.template("Removed", symbol: "questionmark", price: 0, upgrade: 0, issued: 1, hue: 0)
}

extension SyntheticGift {
    private enum Keys: String, CodingKey {
        case id, templateId, title, symbol, priceStars, upgradeCostStars, totalIssued, isUpgraded, serialNumber
        case attributes, baseHue, isPinned, acquiredAt, ownerId, isHidden, senderId, message, isAnonymous, soldCount, isLimited, imageFile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.templateId = try c.decodeIfPresent(UUID.self, forKey: .templateId) ?? self.id
        self.title = try c.decode(String.self, forKey: .title)
        self.symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "gift.fill"
        self.priceStars = try c.decodeIfPresent(Int64.self, forKey: .priceStars) ?? 0
        self.upgradeCostStars = try c.decodeIfPresent(Int64.self, forKey: .upgradeCostStars) ?? 0
        self.totalIssued = try c.decodeIfPresent(Int.self, forKey: .totalIssued) ?? 1
        self.isUpgraded = try c.decodeIfPresent(Bool.self, forKey: .isUpgraded) ?? false
        self.serialNumber = try c.decodeIfPresent(Int.self, forKey: .serialNumber)
        self.attributes = try c.decodeIfPresent([GiftAttribute].self, forKey: .attributes) ?? []
        self.baseHue = try c.decodeIfPresent(Double.self, forKey: .baseHue) ?? 0.6
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.acquiredAt = try c.decodeIfPresent(Date.self, forKey: .acquiredAt) ?? Date()
        self.ownerId = try c.decodeIfPresent(UUID.self, forKey: .ownerId)
        self.isHidden = try c.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        self.senderId = try c.decodeIfPresent(UUID.self, forKey: .senderId)
        self.message = try c.decodeIfPresent(String.self, forKey: .message)
        self.isAnonymous = try c.decodeIfPresent(Bool.self, forKey: .isAnonymous) ?? false
        self.soldCount = try c.decodeIfPresent(Int.self, forKey: .soldCount) ?? 0
        self.isLimited = try c.decodeIfPresent(Bool.self, forKey: .isLimited) ?? true
        self.imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(self.id, forKey: .id)
        try c.encode(self.templateId, forKey: .templateId)
        try c.encode(self.title, forKey: .title)
        try c.encode(self.symbol, forKey: .symbol)
        try c.encode(self.priceStars, forKey: .priceStars)
        try c.encode(self.upgradeCostStars, forKey: .upgradeCostStars)
        try c.encode(self.totalIssued, forKey: .totalIssued)
        try c.encode(self.isUpgraded, forKey: .isUpgraded)
        try c.encodeIfPresent(self.serialNumber, forKey: .serialNumber)
        try c.encode(self.attributes, forKey: .attributes)
        try c.encode(self.baseHue, forKey: .baseHue)
        try c.encode(self.isPinned, forKey: .isPinned)
        try c.encode(self.acquiredAt, forKey: .acquiredAt)
        try c.encodeIfPresent(self.ownerId, forKey: .ownerId)
        try c.encode(self.isHidden, forKey: .isHidden)
        try c.encodeIfPresent(self.senderId, forKey: .senderId)
        try c.encodeIfPresent(self.message, forKey: .message)
        try c.encode(self.isAnonymous, forKey: .isAnonymous)
        try c.encode(self.soldCount, forKey: .soldCount)
        try c.encode(self.isLimited, forKey: .isLimited)
        try c.encodeIfPresent(self.imageFile, forKey: .imageFile)
    }
}

// MARK: - Ledger, messages, market, config

public enum LedgerKind: String, Codable, CaseIterable, Identifiable {
    case manual, incoming, purchase, refund, upgrade, sent, received, transfer, convert, marketBuy, marketSale, other

    public var id: String { self.rawValue }

    var title: String {
        switch self {
        case .manual: return "Manual"
        case .incoming: return "Incoming Stars"
        case .purchase: return "Purchase"
        case .refund: return "Refund"
        case .upgrade: return "Upgrade"
        case .sent: return "Gift sent"
        case .received: return "Gift received"
        case .transfer: return "Transfer"
        case .convert: return "Converted to Stars"
        case .marketBuy: return "Market purchase"
        case .marketSale: return "Market sale"
        case .other: return "Other"
        }
    }
}

public struct LedgerEntry: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var date: Date = Date()
    public var delta: Int64
    public var note: String
    public var kind: LedgerKind = .other
    public var giftIds: [UUID] = []
    public var counterpartyId: UUID?
    /// Purchases only: can be undone with a refund while the bought gifts are untouched.
    public var isRefundable: Bool = false
    public var isRefunded: Bool = false
    /// Whose wallet this entry belongs to (the acting sandbox user). nil in older files = you.
    public var userId: UUID?

    public init(delta: Int64, note: String, kind: LedgerKind = .other, giftIds: [UUID] = [], counterpartyId: UUID? = nil, isRefundable: Bool = false) {
        self.delta = delta
        self.note = note
        self.kind = kind
        self.giftIds = giftIds
        self.counterpartyId = counterpartyId
        self.isRefundable = isRefundable
    }

    private enum Keys: String, CodingKey {
        case id, date, delta, note, kind, giftIds, counterpartyId, isRefundable, isRefunded, userId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        self.delta = try c.decode(Int64.self, forKey: .delta)
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.kind = try c.decodeIfPresent(LedgerKind.self, forKey: .kind) ?? .manual
        self.giftIds = try c.decodeIfPresent([UUID].self, forKey: .giftIds) ?? []
        self.counterpartyId = try c.decodeIfPresent(UUID.self, forKey: .counterpartyId)
        self.isRefundable = try c.decodeIfPresent(Bool.self, forKey: .isRefundable) ?? false
        self.isRefunded = try c.decodeIfPresent(Bool.self, forKey: .isRefunded) ?? false
        self.userId = try c.decodeIfPresent(UUID.self, forKey: .userId)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(self.id, forKey: .id)
        try c.encode(self.date, forKey: .date)
        try c.encode(self.delta, forKey: .delta)
        try c.encode(self.note, forKey: .note)
        try c.encode(self.kind, forKey: .kind)
        try c.encode(self.giftIds, forKey: .giftIds)
        try c.encodeIfPresent(self.counterpartyId, forKey: .counterpartyId)
        try c.encode(self.isRefundable, forKey: .isRefundable)
        try c.encode(self.isRefunded, forKey: .isRefunded)
        try c.encodeIfPresent(self.userId, forKey: .userId)
    }
}

public enum SandboxMessageKind: String, Codable {
    case gift, transfer, marketSale, upgrade
}

/// A local chat event between two sandbox users. Never leaves the sandbox file.
public struct SandboxMessage: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var date: Date = Date()
    public var kind: SandboxMessageKind
    public var fromId: UUID
    public var toId: UUID
    public var gift: SyntheticGift
    public var text: String?
    public var isAnonymous: Bool
    public var stars: Int64?

    func involves(_ a: UUID, _ b: UUID) -> Bool {
        return (self.fromId == a && self.toId == b) || (self.fromId == b && self.toId == a)
    }
}

public struct MarketListing: Codable, Hashable, Identifiable {
    public var id: UUID = UUID()
    public var giftId: UUID
    public var sellerId: UUID
    public var price: Int64
    public var listedAt: Date = Date()
}

public struct SandboxConfig: Codable, Hashable {
    /// Share of the purchase price returned when a regular gift is converted.
    public var conversionPercent: Int = 85
    /// Commission withheld from the seller on a market sale.
    public var marketFeePercent: Int = 5
    /// Balance a reset starts from.
    public var startingBalance: Int64 = 5_000
    /// Upper bound for any synthetic balance.
    public var maxBalance: Int64 = 1_000_000_000_000

    public init() {}

    private enum Keys: String, CodingKey {
        case conversionPercent, marketFeePercent, startingBalance, maxBalance
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.conversionPercent = try c.decodeIfPresent(Int.self, forKey: .conversionPercent) ?? 85
        self.marketFeePercent = try c.decodeIfPresent(Int.self, forKey: .marketFeePercent) ?? 5
        self.startingBalance = try c.decodeIfPresent(Int64.self, forKey: .startingBalance) ?? 5_000
        self.maxBalance = try c.decodeIfPresent(Int64.self, forKey: .maxBalance) ?? 1_000_000_000_000
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(self.conversionPercent, forKey: .conversionPercent)
        try c.encode(self.marketFeePercent, forKey: .marketFeePercent)
        try c.encode(self.startingBalance, forKey: .startingBalance)
        try c.encode(self.maxBalance, forKey: .maxBalance)
    }
}

// MARK: - State

public struct PreviewState: Codable {
    static let currentSchema = 3

    var schema: Int
    var balance: Int64
    var ledger: [LedgerEntry]
    var catalog: [SyntheticGift]
    /// Every owned gift instance, whoever holds it (see `ownerId`).
    var inventory: [SyntheticGift]
    var pools: [GiftAttribute]
    /// templateId.uuidString -> last serial handed out
    var serialCounters: [String: Int]
    var users: [SandboxUser]
    var messages: [SandboxMessage]
    var listings: [MarketListing]
    var config: SandboxConfig
    /// The sandbox user you are currently acting as. `balance` is that user's wallet.
    var actorId: UUID = SandboxUser.selfId
    /// Wallets of every user other than the acting one (uuidString -> Stars).
    var balances: [String: Int64] = [:]

    private enum Keys: String, CodingKey {
        case schema, balance, ledger, catalog, inventory, pools, serialCounters, users, messages, listings, config, actorId, balances
    }

    init(schema: Int, balance: Int64, ledger: [LedgerEntry], catalog: [SyntheticGift], inventory: [SyntheticGift], pools: [GiftAttribute], serialCounters: [String: Int], users: [SandboxUser], messages: [SandboxMessage], listings: [MarketListing], config: SandboxConfig) {
        self.schema = schema
        self.balance = balance
        self.ledger = ledger
        self.catalog = catalog
        self.inventory = inventory
        self.pools = pools
        self.serialCounters = serialCounters
        self.users = users
        self.messages = messages
        self.listings = listings
        self.config = config
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        self.balance = try c.decodeIfPresent(Int64.self, forKey: .balance) ?? 0
        self.ledger = try c.decodeIfPresent([LedgerEntry].self, forKey: .ledger) ?? []
        self.catalog = try c.decodeIfPresent([SyntheticGift].self, forKey: .catalog) ?? []
        self.inventory = try c.decodeIfPresent([SyntheticGift].self, forKey: .inventory) ?? []
        self.pools = try c.decodeIfPresent([GiftAttribute].self, forKey: .pools) ?? []
        self.serialCounters = try c.decodeIfPresent([String: Int].self, forKey: .serialCounters) ?? [:]
        self.users = try c.decodeIfPresent([SandboxUser].self, forKey: .users) ?? []
        self.messages = try c.decodeIfPresent([SandboxMessage].self, forKey: .messages) ?? []
        self.listings = try c.decodeIfPresent([MarketListing].self, forKey: .listings) ?? []
        self.config = try c.decodeIfPresent(SandboxConfig.self, forKey: .config) ?? SandboxConfig()
        self.actorId = try c.decodeIfPresent(UUID.self, forKey: .actorId) ?? SandboxUser.selfId
        self.balances = try c.decodeIfPresent([String: Int64].self, forKey: .balances) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(self.schema, forKey: .schema)
        try c.encode(self.balance, forKey: .balance)
        try c.encode(self.ledger, forKey: .ledger)
        try c.encode(self.catalog, forKey: .catalog)
        try c.encode(self.inventory, forKey: .inventory)
        try c.encode(self.pools, forKey: .pools)
        try c.encode(self.serialCounters, forKey: .serialCounters)
        try c.encode(self.users, forKey: .users)
        try c.encode(self.messages, forKey: .messages)
        try c.encode(self.listings, forKey: .listings)
        try c.encode(self.config, forKey: .config)
        try c.encode(self.actorId, forKey: .actorId)
        try c.encode(self.balances, forKey: .balances)
    }

    /// Brings a decoded file of any known schema up to the current one.
    mutating func normalize() {
        if !self.users.contains(where: { $0.isSelf }) {
            let seeded = SandboxUser.seedUsers()
            self.users = seeded + self.users.filter { user in !seeded.contains { $0.id == user.id } }
        }
        let userIds = Set(self.users.map(\.id))
        for i in self.inventory.indices {
            if self.inventory[i].ownerId == nil || !userIds.contains(self.inventory[i].ownerId!) {
                self.inventory[i].ownerId = SandboxUser.selfId
            }
        }
        let giftIds = Set(self.inventory.map(\.id))
        self.listings.removeAll { !giftIds.contains($0.giftId) || !userIds.contains($0.sellerId) }
        if self.pools.isEmpty {
            self.pools = PreviewState.seedPools()
        }
        self.balance = min(max(0, self.balance), self.config.maxBalance)
        if !userIds.contains(self.actorId) {
            self.actorId = SandboxUser.selfId
        }
        self.balances = self.balances.filter { key, _ in UUID(uuidString: key).map { userIds.contains($0) } ?? false }
        self.balances.removeValue(forKey: self.actorId.uuidString)
        for i in self.ledger.indices where self.ledger[i].userId == nil {
            self.ledger[i].userId = SandboxUser.selfId
        }
        self.schema = PreviewState.currentSchema
    }

    static func seedCatalog() -> [SyntheticGift] {
        return [
            .template("Lunar Lantern", symbol: "moon.stars.fill", price: 250, upgrade: 25, issued: 15_000, hue: 0.62),
            .template("Glass Fox", symbol: "hare.fill", price: 500, upgrade: 50, issued: 8_000, hue: 0.08),
            .template("Copper Comet", symbol: "sparkles", price: 1_000, upgrade: 100, issued: 3_500, hue: 0.05),
            .template("Velvet Moth", symbol: "leaf.fill", price: 2_500, upgrade: 250, issued: 1_200, hue: 0.80),
            .template("Pocket Nebula", symbol: "circle.hexagongrid.fill", price: 10_000, upgrade: 1_000, issued: 300, hue: 0.72),
            .template("Paper Crane", symbol: "paperplane.fill", price: 50, upgrade: 10, issued: 0, hue: 0.55, limited: false),
            .template("Tiny Teacup", symbol: "cup.and.saucer.fill", price: 100, upgrade: 15, issued: 0, hue: 0.10, limited: false),
            .template("Pixel Heart", symbol: "heart.fill", price: 150, upgrade: 20, issued: 0, hue: 0.98, limited: false),
            .template("Clockwork Owl", symbol: "bird.fill", price: 750, upgrade: 75, issued: 5_000, hue: 0.15),
            .template("Frost Crystal", symbol: "snowflake", price: 1_500, upgrade: 150, issued: 2_000, hue: 0.52),
            .template("Ember Crown", symbol: "crown.fill", price: 5_000, upgrade: 500, issued: 600, hue: 0.06),
            .template("Quiet Lighthouse", symbol: "light.beacon.max.fill", price: 25_000, upgrade: 2_500, issued: 100, hue: 0.60),
        ]
    }

    static func seedPools() -> [GiftAttribute] {
        return [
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
    }

    static func seed(config: SandboxConfig = SandboxConfig()) -> PreviewState {
        var first = LedgerEntry(delta: config.startingBalance, note: "starting balance", kind: .manual)
        first.userId = SandboxUser.selfId
        return PreviewState(
            schema: currentSchema,
            balance: config.startingBalance,
            ledger: [first],
            catalog: seedCatalog(),
            inventory: [],
            pools: seedPools(),
            serialCounters: [:],
            users: SandboxUser.seedUsers(),
            messages: [],
            listings: [],
            config: config
        )
    }
}

/// A shareable set of catalog gifts (+ optional attribute options and embedded images).
/// Contains only catalog definitions: no balances, owners or transactions.
public struct GiftCollection: Codable {
    public static let formatId = "sandbox-gift-collection"

    public var format: String = GiftCollection.formatId
    public var version: Int = 1
    public var name: String
    public var gifts: [SyntheticGift]
    public var attributes: [GiftAttribute]?
    /// file name -> base64 image data, referenced by `imageFile` fields.
    public var images: [String: String]?
}

/// Market search criteria. nil / empty fields match everything.
public struct MarketFilter: Equatable {
    public var giftTitle: String?
    public var model: String?
    public var backdrop: String?
    public var symbol: String?
    /// Rarest trait at most this many ‰ (e.g. 20 = 2%).
    public var maxRarityPermille: Int?
    public var serialMin: Int?
    public var serialMax: Int?
    public var priceMin: Int64?
    public var priceMax: Int64?

    public init() {}

    var isActive: Bool { self != MarketFilter() }

    func matches(gift: SyntheticGift, price: Int64) -> Bool {
        if let title = self.giftTitle, gift.title != title { return false }
        if let model = self.model, gift.attribute(.model)?.name != model { return false }
        if let backdrop = self.backdrop, gift.attribute(.backdrop)?.name != backdrop { return false }
        if let symbol = self.symbol, gift.attribute(.pattern)?.name != symbol { return false }
        if let maxRarity = self.maxRarityPermille {
            guard let rarity = gift.rarityPermille, rarity <= maxRarity else { return false }
        }
        if let lo = self.serialMin, (gift.serialNumber ?? 0) < lo { return false }
        if let hi = self.serialMax, (gift.serialNumber ?? Int.max) > hi { return false }
        if let lo = self.priceMin, price < lo { return false }
        if let hi = self.priceMax, price > hi { return false }
        return true
    }
}

public enum PreviewError: LocalizedError, Equatable {
    case insufficientBalance(needed: Int64, have: Int64)
    case alreadyUpgraded
    case notFound
    case emptyPool(GiftAttributeKind)
    case issueExhausted(Int)
    case invalidAmount
    case invalidQuantity
    case soldOut(remaining: Int)
    case unknownUser
    case recipientIsSelf
    case notOwnedBySelf
    case upgradedCannotConvert
    case onlyCollectiblesCanBeListed
    case alreadyListed
    case listedGiftLocked
    case ownListing
    case notOwnListing
    case notRefundable
    case cannotRemoveSelf
    case overflow
    case importFailed(String)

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
        case .invalidAmount:
            return "Amount must be greater than zero"
        case .invalidQuantity:
            return "Quantity must be between 1 and 100"
        case let .soldOut(remaining):
            return remaining == 0 ? "Sold out" : "Only \(remaining.formatted()) left"
        case .unknownUser:
            return "Sandbox user not found"
        case .recipientIsSelf:
            return "Pick another sandbox user as recipient"
        case .notOwnedBySelf:
            return "You don't hold this gift in the sandbox"
        case .upgradedCannotConvert:
            return "Collectibles can't be converted to Stars — sell them on the market instead"
        case .onlyCollectiblesCanBeListed:
            return "Only upgraded collectibles can be listed"
        case .alreadyListed:
            return "Already listed on the market"
        case .listedGiftLocked:
            return "Delist it from the market first"
        case .ownListing:
            return "That's your own listing"
        case .notOwnListing:
            return "Only your own listings can be changed"
        case .notRefundable:
            return "Not refundable: already refunded, or the gifts were sent, upgraded, converted or listed"
        case .cannotRemoveSelf:
            return "You can't remove yourself or the sandbox user you're acting as"
        case .overflow:
            return "Amount too large"
        case let .importFailed(reason):
            return "Import failed: \(reason)"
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
