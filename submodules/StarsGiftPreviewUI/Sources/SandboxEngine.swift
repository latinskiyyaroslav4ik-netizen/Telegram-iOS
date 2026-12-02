import Foundation

/// The rolled outcome of an upgrade, computed before anything is charged so the animation can
/// show the real result and the user can still discard it.
public struct UpgradeRun: Identifiable {
    public let id = UUID()
    let before: SyntheticGift
    let result: SyntheticGift
    let pools: [GiftAttribute]
}

/// Every sandbox operation, as a mutation of the value-type state. Foundation only, so the
/// host test target can drive it directly. Each operation either applies completely or throws
/// and leaves the state untouched.
extension PreviewState {
    static let maxQuantity = 100
    static let maxLedgerEntries = 500
    static let maxMessages = 2_000

    var selfUser: SandboxUser {
        return self.users.first { $0.isSelf } ?? SandboxUser(id: SandboxUser.selfId, name: "You", hue: 0.58)
    }

    var actor: SandboxUser {
        return self.user(self.actorId) ?? self.selfUser
    }

    /// Everyone except the acting user.
    var otherUsers: [SandboxUser] {
        return self.users.filter { $0.id != self.actorId }
    }

    func gifts(of userId: UUID) -> [SyntheticGift] {
        return self.inventory.filter { $0.ownerId == userId }
    }

    func balance(of userId: UUID) -> Int64 {
        if userId == self.actorId { return self.balance }
        return self.balances[userId.uuidString] ?? self.config.startingBalance
    }

    /// Wallet entries of a user plus entries where they were the counterparty.
    func history(of userId: UUID) -> [LedgerEntry] {
        return self.ledger.filter { ($0.userId ?? SandboxUser.selfId) == userId || $0.counterpartyId == userId }
    }

    func history(ofGift giftId: UUID) -> [LedgerEntry] {
        return self.ledger.filter { $0.giftIds.contains(giftId) }
    }

    var ownGifts: [SyntheticGift] {
        return self.inventory.filter { $0.ownerId == self.actorId }
    }

    func user(_ id: UUID?) -> SandboxUser? {
        guard let id = id else { return nil }
        return self.users.first { $0.id == id }
    }

    func listing(forGift giftId: UUID) -> MarketListing? {
        return self.listings.first { $0.giftId == giftId }
    }

    func gift(_ id: UUID) -> SyntheticGift? {
        return self.inventory.first { $0.id == id }
    }

    func conversionValue(of gift: SyntheticGift) -> Int64 {
        return gift.priceStars * Int64(max(0, min(100, self.config.conversionPercent))) / 100
    }

    func saleProceeds(price: Int64) -> Int64 {
        return price - price * Int64(max(0, min(100, self.config.marketFeePercent))) / 100
    }

    // MARK: Balance

    mutating func setBalance(_ value: Int64, note: String = "manual set") {
        let clamped = min(max(0, value), self.config.maxBalance)
        let delta = clamped - self.balance
        guard delta != 0 else { return }
        self.balance = clamped
        self.log(LedgerEntry(delta: delta, note: note, kind: .manual))
    }

    mutating func adjustBalance(by delta: Int64) throws {
        let (sum, overflow) = self.balance.addingReportingOverflow(delta)
        if overflow { throw PreviewError.overflow }
        self.setBalance(sum, note: delta >= 0 ? "manual credit" : "manual debit")
    }

    mutating func receiveStars(_ amount: Int64, from userId: UUID, note: String) throws {
        guard amount > 0 else { throw PreviewError.invalidAmount }
        guard let user = self.user(userId), user.id != self.actorId else { throw PreviewError.unknownUser }
        try self.credit(amount)
        self.log(LedgerEntry(delta: amount, note: note.isEmpty ? "from \(user.name)" : note, kind: .incoming, counterpartyId: userId))
    }

    mutating func resetBalance() {
        self.setBalance(self.config.startingBalance, note: "reset")
    }

    // MARK: Acquisition

    /// Buys `quantity` copies into your own collection.
    @discardableResult
    mutating func purchase(templateId: UUID, quantity: Int = 1) throws -> [SyntheticGift] {
        let (template, cost) = try self.prepareAcquisition(templateId: templateId, quantity: quantity, paid: true)
        let items = (0 ..< quantity).map { _ in template.instance(owner: self.actorId, sender: nil, message: nil, anonymous: false) }
        self.balance -= cost
        self.commitAcquisition(templateId: templateId, items: items)
        self.log(LedgerEntry(delta: -cost, note: "buy \(quantity)× \(template.title)", kind: .purchase, giftIds: items.map(\.id), isRefundable: true))
        return items
    }

    /// Undoes a purchase while every gift it bought is still yours, untouched and unlisted.
    mutating func refund(entryId: UUID) throws {
        guard let index = self.ledger.firstIndex(where: { $0.id == entryId }) else { throw PreviewError.notFound }
        let entry = self.ledger[index]
        guard entry.kind == .purchase, entry.isRefundable, !entry.isRefunded, !entry.giftIds.isEmpty,
              (entry.userId ?? SandboxUser.selfId) == self.actorId else {
            throw PreviewError.notRefundable
        }
        let ids = Set(entry.giftIds)
        let gifts = self.inventory.filter { ids.contains($0.id) }
        guard gifts.count == ids.count,
              gifts.allSatisfy({ $0.ownerId == self.actorId && !$0.isUpgraded }),
              !self.listings.contains(where: { ids.contains($0.giftId) }) else {
            throw PreviewError.notRefundable
        }
        let amount = -entry.delta
        try self.credit(amount)
        self.inventory.removeAll { ids.contains($0.id) }
        for gift in gifts {
            if let t = self.catalog.firstIndex(where: { $0.id == gift.templateId }) {
                self.catalog[t].soldCount = max(0, self.catalog[t].soldCount - 1)
            }
        }
        self.ledger[index].isRefunded = true
        self.log(LedgerEntry(delta: amount, note: "refund: \(entry.note)", kind: .refund, giftIds: entry.giftIds))
    }

    /// Sends `quantity` copies from the catalog to another sandbox user, paid from your balance.
    @discardableResult
    mutating func sendGift(templateId: UUID, to recipientId: UUID, message: String?, anonymous: Bool, quantity: Int = 1) throws -> [SyntheticGift] {
        guard let recipient = self.user(recipientId) else { throw PreviewError.unknownUser }
        guard recipient.id != self.actorId else { throw PreviewError.recipientIsSelf }
        let (template, cost) = try self.prepareAcquisition(templateId: templateId, quantity: quantity, paid: true)
        let text = message.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let items = (0 ..< quantity).map { _ in template.instance(owner: recipientId, sender: self.actorId, message: text, anonymous: anonymous) }
        self.balance -= cost
        self.commitAcquisition(templateId: templateId, items: items)
        for item in items {
            self.post(SandboxMessage(kind: .gift, fromId: self.actorId, toId: recipientId, gift: item, text: text, isAnonymous: anonymous, stars: template.priceStars))
        }
        self.log(LedgerEntry(delta: -cost, note: "sent \(quantity)× \(template.title) to \(recipient.name)\(anonymous ? " (anonymous)" : "")", kind: .sent, giftIds: items.map(\.id), counterpartyId: recipientId))
        return items
    }

    /// A sandbox user gives you `quantity` copies. Costs you nothing; counts against supply.
    @discardableResult
    mutating func receiveGift(templateId: UUID, from senderId: UUID, message: String?, anonymous: Bool, quantity: Int = 1) throws -> [SyntheticGift] {
        guard let sender = self.user(senderId) else { throw PreviewError.unknownUser }
        guard sender.id != self.actorId else { throw PreviewError.recipientIsSelf }
        let (template, _) = try self.prepareAcquisition(templateId: templateId, quantity: quantity, paid: false)
        let text = message.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let items = (0 ..< quantity).map { _ in template.instance(owner: self.actorId, sender: senderId, message: text, anonymous: anonymous) }
        self.commitAcquisition(templateId: templateId, items: items)
        for item in items {
            self.post(SandboxMessage(kind: .gift, fromId: senderId, toId: self.actorId, gift: item, text: text, isAnonymous: anonymous, stars: template.priceStars))
        }
        self.log(LedgerEntry(delta: 0, note: "received \(quantity)× \(template.title) from \(anonymous ? "anonymous" : sender.name)", kind: .received, giftIds: items.map(\.id), counterpartyId: senderId))
        return items
    }

    private func prepareAcquisition(templateId: UUID, quantity: Int, paid: Bool) throws -> (SyntheticGift, Int64) {
        guard (1 ... PreviewState.maxQuantity).contains(quantity) else { throw PreviewError.invalidQuantity }
        guard let template = self.catalog.first(where: { $0.id == templateId }) else { throw PreviewError.notFound }
        if template.isLimited && template.remainingSupply < quantity {
            throw PreviewError.soldOut(remaining: template.remainingSupply)
        }
        guard paid else { return (template, 0) }
        let (cost, overflow) = template.priceStars.multipliedReportingOverflow(by: Int64(quantity))
        if overflow { throw PreviewError.overflow }
        guard self.balance >= cost else { throw PreviewError.insufficientBalance(needed: cost, have: self.balance) }
        return (template, cost)
    }

    private mutating func commitAcquisition(templateId: UUID, items: [SyntheticGift]) {
        self.inventory.insert(contentsOf: items, at: 0)
        if let t = self.catalog.firstIndex(where: { $0.id == templateId }) {
            self.catalog[t].soldCount += items.count
        }
    }

    // MARK: Upgrade

    func planUpgrade(giftId: UUID) throws -> UpgradeRun {
        var picks: [GiftAttribute] = []
        for kind in GiftAttributeKind.allCases {
            guard let pick = AttributeRoller.roll(self.pools.filter { $0.kind == kind }) else { throw PreviewError.emptyPool(kind) }
            picks.append(pick)
        }
        return try self.planUpgrade(giftId: giftId, attributes: picks)
    }

    /// Manual upgrade: the caller picks one attribute per kind.
    func planUpgrade(giftId: UUID, attributes: [GiftAttribute]) throws -> UpgradeRun {
        guard let gift = self.gift(giftId) else { throw PreviewError.notFound }
        guard gift.ownerId == self.actorId else { throw PreviewError.notOwnedBySelf }
        if gift.isUpgraded { throw PreviewError.alreadyUpgraded }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.listedGiftLocked }
        guard self.balance >= gift.upgradeCostStars else {
            throw PreviewError.insufficientBalance(needed: gift.upgradeCostStars, have: self.balance)
        }
        for kind in GiftAttributeKind.allCases where !attributes.contains(where: { $0.kind == kind }) {
            throw PreviewError.emptyPool(kind)
        }
        let issued = self.serialCounters[gift.templateId.uuidString, default: 0]
        let template = self.catalog.first { $0.id == gift.templateId }
        if let template = template, template.isLimited, template.totalIssued > 0, issued >= template.totalIssued {
            throw PreviewError.issueExhausted(template.totalIssued)
        }
        var result = gift
        result.isUpgraded = true
        result.serialNumber = issued + 1
        result.attributes = GiftAttributeKind.allCases.compactMap { kind in attributes.first { $0.kind == kind } }
        return UpgradeRun(before: gift, result: result, pools: self.pools)
    }

    @discardableResult
    mutating func commitUpgrade(_ run: UpgradeRun) throws -> SyntheticGift {
        guard let index = self.inventory.firstIndex(where: { $0.id == run.result.id }) else { throw PreviewError.notFound }
        let current = self.inventory[index]
        guard current.ownerId == self.actorId else { throw PreviewError.notOwnedBySelf }
        if current.isUpgraded { throw PreviewError.alreadyUpgraded }
        guard self.balance >= current.upgradeCostStars else {
            throw PreviewError.insufficientBalance(needed: current.upgradeCostStars, have: self.balance)
        }
        var result = run.result
        result.title = current.title
        result.symbol = current.symbol
        result.isPinned = current.isPinned
        result.isHidden = current.isHidden
        let serial = result.serialNumber ?? 1
        self.balance -= current.upgradeCostStars
        self.inventory[index] = result
        let key = current.templateId.uuidString
        self.serialCounters[key] = max(self.serialCounters[key, default: 0], serial)
        self.log(LedgerEntry(delta: -current.upgradeCostStars, note: "upgrade \(current.title) → #\(serial)", kind: .upgrade, giftIds: [current.id]))
        return result
    }

    mutating func revertUpgrade(giftId: UUID) throws {
        guard let i = self.inventory.firstIndex(where: { $0.id == giftId }) else { throw PreviewError.notFound }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.listedGiftLocked }
        self.inventory[i].isUpgraded = false
        self.inventory[i].serialNumber = nil
        self.inventory[i].attributes = []
    }

    // MARK: Management

    /// Moves a gift between any two sandbox users.
    mutating func transfer(giftId: UUID, to recipientId: UUID, message: String? = nil) throws {
        guard let index = self.inventory.firstIndex(where: { $0.id == giftId }) else { throw PreviewError.notFound }
        guard let recipient = self.user(recipientId) else { throw PreviewError.unknownUser }
        let fromId = self.inventory[index].ownerId ?? self.actorId
        guard fromId != recipientId else { throw PreviewError.recipientIsSelf }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.listedGiftLocked }
        let text = message.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        self.inventory[index].ownerId = recipientId
        self.inventory[index].senderId = fromId
        self.inventory[index].isPinned = false
        self.inventory[index].isHidden = false
        self.post(SandboxMessage(kind: .transfer, fromId: fromId, toId: recipientId, gift: self.inventory[index], text: text, isAnonymous: false, stars: nil))
        let fromName = self.user(fromId)?.name ?? "?"
        self.log(LedgerEntry(delta: 0, note: "transfer \(self.inventory[index].title) \(fromName) → \(recipient.name)", kind: .transfer, giftIds: [giftId], counterpartyId: recipientId))
    }

    /// Regular (not upgraded) gifts you hold become Stars at `conversionPercent` of their price.
    @discardableResult
    mutating func convertToStars(giftId: UUID) throws -> Int64 {
        guard let gift = self.gift(giftId) else { throw PreviewError.notFound }
        guard gift.ownerId == self.actorId else { throw PreviewError.notOwnedBySelf }
        guard !gift.isUpgraded else { throw PreviewError.upgradedCannotConvert }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.listedGiftLocked }
        let value = self.conversionValue(of: gift)
        try self.credit(value)
        self.inventory.removeAll { $0.id == giftId }
        self.log(LedgerEntry(delta: value, note: "converted \(gift.title)", kind: .convert, giftIds: [giftId]))
        return value
    }

    mutating func setPinned(_ giftId: UUID, _ pinned: Bool) {
        guard let i = self.inventory.firstIndex(where: { $0.id == giftId }) else { return }
        self.inventory[i].isPinned = pinned
    }

    mutating func setHidden(_ giftId: UUID, _ hidden: Bool) {
        guard let i = self.inventory.firstIndex(where: { $0.id == giftId }) else { return }
        self.inventory[i].isHidden = hidden
        if hidden { self.inventory[i].isPinned = false }
    }

    @discardableResult
    mutating func duplicate(_ giftId: UUID) -> SyntheticGift? {
        guard let i = self.inventory.firstIndex(where: { $0.id == giftId }) else { return nil }
        var copy = self.inventory[i]
        copy.id = UUID()
        copy.acquiredAt = Date()
        copy.isPinned = false
        self.inventory.insert(copy, at: i + 1)
        return copy
    }

    mutating func remove(_ giftId: UUID) {
        self.inventory.removeAll { $0.id == giftId }
        self.listings.removeAll { $0.giftId == giftId }
    }

    // MARK: Market

    @discardableResult
    mutating func list(giftId: UUID, price: Int64) throws -> MarketListing {
        guard price > 0 else { throw PreviewError.invalidAmount }
        guard let gift = self.gift(giftId) else { throw PreviewError.notFound }
        guard gift.ownerId == self.actorId else { throw PreviewError.notOwnedBySelf }
        guard gift.isUpgraded else { throw PreviewError.onlyCollectiblesCanBeListed }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.alreadyListed }
        let listing = MarketListing(giftId: giftId, sellerId: self.actorId, price: price)
        self.listings.insert(listing, at: 0)
        return listing
    }

    mutating func delist(listingId: UUID) throws {
        guard let listing = self.listings.first(where: { $0.id == listingId }) else { throw PreviewError.notFound }
        guard listing.sellerId == self.actorId else { throw PreviewError.notOwnListing }
        self.listings.removeAll { $0.id == listingId }
    }

    mutating func updateListingPrice(listingId: UUID, price: Int64) throws {
        guard price > 0 else { throw PreviewError.invalidAmount }
        guard let i = self.listings.firstIndex(where: { $0.id == listingId }) else { throw PreviewError.notFound }
        guard self.listings[i].sellerId == self.actorId else { throw PreviewError.notOwnListing }
        self.listings[i].price = price
    }

    /// You buy another sandbox user's listing.
    mutating func buy(listingId: UUID) throws {
        guard let listing = self.listings.first(where: { $0.id == listingId }) else { throw PreviewError.notFound }
        guard listing.sellerId != self.actorId else { throw PreviewError.ownListing }
        guard let index = self.inventory.firstIndex(where: { $0.id == listing.giftId }) else { throw PreviewError.notFound }
        guard self.balance >= listing.price else { throw PreviewError.insufficientBalance(needed: listing.price, have: self.balance) }
        self.balance -= listing.price
        self.inventory[index].ownerId = self.actorId
        self.inventory[index].senderId = listing.sellerId
        self.inventory[index].isPinned = false
        self.inventory[index].isHidden = false
        self.listings.removeAll { $0.id == listingId }
        self.post(SandboxMessage(kind: .marketSale, fromId: listing.sellerId, toId: self.actorId, gift: self.inventory[index], text: nil, isAnonymous: false, stars: listing.price))
        let seller = self.user(listing.sellerId)?.name ?? "?"
        self.log(LedgerEntry(delta: -listing.price, note: "bought \(self.inventory[index].title) #\(self.inventory[index].serialNumber ?? 0) from \(seller)", kind: .marketBuy, giftIds: [listing.giftId], counterpartyId: listing.sellerId))
    }

    /// A sandbox user buys your listing; you receive the price minus the market fee.
    @discardableResult
    mutating func simulateSale(listingId: UUID, buyerId: UUID) throws -> Int64 {
        guard let listing = self.listings.first(where: { $0.id == listingId }) else { throw PreviewError.notFound }
        guard listing.sellerId == self.actorId else { throw PreviewError.notOwnListing }
        guard let buyer = self.user(buyerId), buyer.id != self.actorId else { throw PreviewError.unknownUser }
        guard let index = self.inventory.firstIndex(where: { $0.id == listing.giftId }) else { throw PreviewError.notFound }
        let proceeds = self.saleProceeds(price: listing.price)
        try self.credit(proceeds)
        self.inventory[index].ownerId = buyerId
        self.inventory[index].senderId = self.actorId
        self.inventory[index].isPinned = false
        self.listings.removeAll { $0.id == listingId }
        self.post(SandboxMessage(kind: .marketSale, fromId: self.actorId, toId: buyerId, gift: self.inventory[index], text: nil, isAnonymous: false, stars: listing.price))
        self.log(LedgerEntry(delta: proceeds, note: "sold \(self.inventory[index].title) #\(self.inventory[index].serialNumber ?? 0) to \(buyer.name) (\(listing.price.formatted()) − \(self.config.marketFeePercent)% fee)", kind: .marketSale, giftIds: [listing.giftId], counterpartyId: buyerId))
        return proceeds
    }

    /// Populates the market with collectibles held by other sandbox users.
    mutating func generateListings(count: Int) throws {
        let sellers = self.otherUsers
        guard !sellers.isEmpty else { throw PreviewError.unknownUser }
        guard !self.catalog.isEmpty else { throw PreviewError.notFound }
        for _ in 0 ..< max(0, min(count, 50)) {
            let template = self.catalog.randomElement()!
            if template.isLimited && template.remainingSupply < 1 { continue }
            var picks: [GiftAttribute] = []
            for kind in GiftAttributeKind.allCases {
                guard let pick = AttributeRoller.roll(self.pools.filter { $0.kind == kind }) else { throw PreviewError.emptyPool(kind) }
                picks.append(pick)
            }
            let seller = sellers.randomElement()!
            var item = template.instance(owner: seller.id, sender: nil, message: nil, anonymous: false)
            let key = template.id.uuidString
            let serial = self.serialCounters[key, default: 0] + 1
            item.isUpgraded = true
            item.serialNumber = serial
            item.attributes = picks
            self.serialCounters[key] = serial
            self.commitAcquisition(templateId: template.id, items: [item])
            let multiplier = Int64.random(in: 2 ... 20)
            let (price, overflow) = template.priceStars.multipliedReportingOverflow(by: multiplier)
            self.listings.append(MarketListing(giftId: item.id, sellerId: seller.id, price: overflow ? template.priceStars : max(1, price)))
        }
    }

    // MARK: Sending owned gifts, buying for others

    /// Gives a gift you hold (regular or collectible) to another sandbox user.
    mutating func sendOwnedGift(giftId: UUID, to recipientId: UUID, message: String?, anonymous: Bool) throws {
        guard let index = self.inventory.firstIndex(where: { $0.id == giftId }) else { throw PreviewError.notFound }
        guard self.inventory[index].ownerId == self.actorId else { throw PreviewError.notOwnedBySelf }
        guard let recipient = self.user(recipientId) else { throw PreviewError.unknownUser }
        guard recipient.id != self.actorId else { throw PreviewError.recipientIsSelf }
        guard self.listing(forGift: giftId) == nil else { throw PreviewError.listedGiftLocked }
        let text = message.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        self.inventory[index].ownerId = recipientId
        self.inventory[index].senderId = self.actorId
        self.inventory[index].message = text
        self.inventory[index].isAnonymous = anonymous
        self.inventory[index].isPinned = false
        self.inventory[index].isHidden = false
        let gift = self.inventory[index]
        self.post(SandboxMessage(kind: .gift, fromId: self.actorId, toId: recipientId, gift: gift, text: text, isAnonymous: anonymous, stars: nil))
        self.log(LedgerEntry(delta: 0, note: "gave \(gift.title)\(gift.serialNumber.map { " #\($0)" } ?? "") to \(recipient.name)\(anonymous ? " (anonymous)" : "")", kind: .sent, giftIds: [giftId], counterpartyId: recipientId))
    }

    /// Buys another user's listing and delivers it to `recipientId` (nil = yourself).
    mutating func buy(listingId: UUID, for recipientId: UUID?, message: String? = nil, anonymous: Bool = false) throws {
        guard let recipientId = recipientId, recipientId != self.actorId else {
            try self.buy(listingId: listingId)
            return
        }
        guard let recipient = self.user(recipientId) else { throw PreviewError.unknownUser }
        guard let listing = self.listings.first(where: { $0.id == listingId }) else { throw PreviewError.notFound }
        guard listing.sellerId != recipientId else { throw PreviewError.recipientIsSelf }
        try self.buy(listingId: listingId)
        try self.sendOwnedGift(giftId: listing.giftId, to: recipient.id, message: message, anonymous: anonymous)
    }

    // MARK: Acting user

    /// Act as another sandbox user: their wallet, gifts and history become "yours".
    mutating func switchActor(to userId: UUID) throws {
        guard self.user(userId) != nil else { throw PreviewError.unknownUser }
        guard userId != self.actorId else { return }
        self.balances[self.actorId.uuidString] = self.balance
        self.balance = self.balances.removeValue(forKey: userId.uuidString) ?? self.config.startingBalance
        self.actorId = userId
    }

    // MARK: Catalog

    @discardableResult
    mutating func createCatalogItem(_ draft: SyntheticGift) -> SyntheticGift {
        var item = draft
        item.id = UUID()
        item.templateId = item.id
        item.ownerId = nil
        item.soldCount = 0
        item.acquiredAt = Date()
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Custom Gift" : item.title
        self.catalog.append(item)
        return item
    }

    /// Puts a copy of a catalog item straight into the acting user's collection, free (a gift
    /// you created yourself). With a full attribute set the copy is a collectible with the next serial.
    @discardableResult
    mutating func mintCopy(templateId: UUID, attributes: [GiftAttribute]? = nil) throws -> SyntheticGift {
        let (template, _) = try self.prepareAcquisition(templateId: templateId, quantity: 1, paid: false)
        var item = template.instance(owner: self.actorId, sender: nil, message: nil, anonymous: false)
        if let attributes = attributes {
            for kind in GiftAttributeKind.allCases where !attributes.contains(where: { $0.kind == kind }) {
                throw PreviewError.emptyPool(kind)
            }
            let key = template.id.uuidString
            let serial = self.serialCounters[key, default: 0] + 1
            self.serialCounters[key] = serial
            item.isUpgraded = true
            item.serialNumber = serial
            item.attributes = GiftAttributeKind.allCases.compactMap { kind in attributes.first { $0.kind == kind } }
        }
        self.commitAcquisition(templateId: templateId, items: [item])
        self.log(LedgerEntry(delta: 0, note: "created \(item.title)\(item.serialNumber.map { " #\($0)" } ?? "")", kind: .received, giftIds: [item.id]))
        return item
    }

    /// Adds a collection's gifts (fresh ids) and any attribute options not already present.
    /// Returns (gifts added, attribute options added).
    @discardableResult
    mutating func importCollection(_ collection: GiftCollection) -> (Int, Int) {
        var gifts = 0
        for gift in collection.gifts {
            var item = gift
            item.isUpgraded = false
            item.serialNumber = nil
            item.attributes = []
            self.createCatalogItem(item)
            gifts += 1
        }
        var attributes = 0
        for attribute in collection.attributes ?? [] {
            let exists = self.pools.contains { $0.kind == attribute.kind && $0.name.caseInsensitiveCompare(attribute.name) == .orderedSame }
            if !exists {
                var copy = attribute
                copy.id = UUID()
                self.pools.append(copy)
                attributes += 1
            }
        }
        return (gifts, attributes)
    }

    // MARK: Users

    @discardableResult
    mutating func addUser(name: String, username: String? = nil, bio: String? = nil) -> SandboxUser {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = SandboxUser(name: trimmed.isEmpty ? "Sandbox User \(self.users.count)" : trimmed, hue: Double.random(in: 0 ... 1), username: username, bio: bio)
        self.users.append(user)
        return user
    }

    mutating func updateProfile(_ id: UUID, name: String, username: String?, bio: String?, avatarFile: String?, hue: Double) {
        guard let i = self.users.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { self.users[i].name = trimmed }
        let handle = username?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        self.users[i].username = (handle?.isEmpty ?? true) ? nil : handle
        let about = bio?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.users[i].bio = (about?.isEmpty ?? true) ? nil : about
        self.users[i].avatarFile = avatarFile
        self.users[i].hue = min(max(0, hue), 1)
    }

    mutating func renameUser(_ id: UUID, to name: String) {
        guard let i = self.users.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { self.users[i].name = trimmed }
    }

    /// Removes a user with their gifts and listings; chat history stays.
    mutating func removeUser(_ id: UUID) throws {
        guard self.user(id) != nil else { throw PreviewError.unknownUser }
        guard id != SandboxUser.selfId, id != self.actorId else { throw PreviewError.cannotRemoveSelf }
        let giftIds = Set(self.inventory.filter { $0.ownerId == id }.map(\.id))
        self.inventory.removeAll { giftIds.contains($0.id) }
        self.listings.removeAll { $0.sellerId == id || giftIds.contains($0.giftId) }
        self.users.removeAll { $0.id == id }
        self.balances.removeValue(forKey: id.uuidString)
    }

    // MARK: Internals

    private mutating func credit(_ amount: Int64) throws {
        let (sum, overflow) = self.balance.addingReportingOverflow(amount)
        guard !overflow, sum <= self.config.maxBalance else { throw PreviewError.overflow }
        self.balance = sum
    }

    mutating func log(_ entry: LedgerEntry) {
        var entry = entry
        if entry.userId == nil {
            entry.userId = self.actorId
        }
        self.ledger.insert(entry, at: 0)
        if self.ledger.count > PreviewState.maxLedgerEntries {
            self.ledger.removeLast(self.ledger.count - PreviewState.maxLedgerEntries)
        }
    }

    private mutating func post(_ message: SandboxMessage) {
        self.messages.append(message)
        if self.messages.count > PreviewState.maxMessages {
            self.messages.removeFirst(self.messages.count - PreviewState.maxMessages)
        }
    }
}

// MARK: - Export wrapper and collections

/// Full export: the state plus every image it references, base64-encoded.
struct SandboxExport: Codable {
    var format = "sandbox-export"
    var state: PreviewState
    var images: [String: String]
}

extension PreviewState {
    /// Every image file referenced anywhere in the sandbox.
    var referencedImageFiles: Set<String> {
        var names = Set<String>()
        for gift in self.catalog + self.inventory + self.messages.map(\.gift) {
            if let name = gift.imageFile { names.insert(name) }
            for attribute in gift.attributes {
                if let name = attribute.imageFile { names.insert(name) }
            }
        }
        for attribute in self.pools {
            if let name = attribute.imageFile { names.insert(name) }
        }
        for user in self.users {
            if let name = user.avatarFile { names.insert(name) }
        }
        return names
    }

    /// The catalog (and attribute options) as a shareable collection, without images.
    func collection(named name: String) -> GiftCollection {
        let gifts = self.catalog.map { gift -> SyntheticGift in
            var item = gift
            item.soldCount = 0
            return item
        }
        return GiftCollection(name: name, gifts: gifts, attributes: self.pools, images: nil)
    }
}

// MARK: - Persistence codec

enum SandboxCodec {
    /// Dates are written as reference-date seconds (exact round trip). Schema 1 files used
    /// ISO 8601 strings; both are read.
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .deferredToDate
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let seconds = try? c.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
            let text = try c.decode(String.self)
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: text) {
                return date
            }
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "unreadable date \(text)")
        }
        return d
    }()

    static func encode(_ state: PreviewState) throws -> Data {
        return try self.encoder.encode(state)
    }

    /// Sandbox file, full export (state + images) or gift collection.
    enum Imported {
        case sandbox(PreviewState, images: [String: String])
        case collection(GiftCollection)
    }

    static func decodeAny(_ data: Data) throws -> Imported {
        if let collection = try? self.decoder.decode(GiftCollection.self, from: data), collection.format == GiftCollection.formatId {
            return .collection(collection)
        }
        if let export = try? self.decoder.decode(SandboxExport.self, from: data), export.format == "sandbox-export" {
            var state = export.state
            guard state.schema <= PreviewState.currentSchema else {
                throw PreviewError.importFailed("written by a newer sandbox (schema \(state.schema))")
            }
            state.normalize()
            return .sandbox(state, images: export.images)
        }
        return .sandbox(try self.decode(data), images: [:])
    }

    /// Accepts schema 1–3 files, and normalizes them to the current schema.
    static func decode(_ data: Data) throws -> PreviewState {
        var state: PreviewState
        do {
            state = try self.decoder.decode(PreviewState.self, from: data)
        } catch {
            throw PreviewError.importFailed("not a sandbox file (\(error.localizedDescription))")
        }
        guard state.schema <= PreviewState.currentSchema else {
            throw PreviewError.importFailed("written by a newer sandbox (schema \(state.schema))")
        }
        state.normalize()
        return state
    }
}
