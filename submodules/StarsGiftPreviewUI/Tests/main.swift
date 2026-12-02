// Host tests for the Stars & Gifts sandbox engine (no UI). CI builds them with:
//   xcrun swiftc -o engine-tests Sources/PreviewModels.swift Sources/SandboxEngine.swift Tests/main.swift
import Foundation

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() {
        print("ok   \(message)")
    } else {
        failures += 1
        print("FAIL \(message) (line \(line))")
    }
}

func expectError(_ expected: PreviewError, _ message: String, line: Int = #line, _ body: () throws -> Void) {
    do {
        try body()
        failures += 1
        print("FAIL \(message): no error (line \(line))")
    } catch let error as PreviewError {
        check(error == expected, "\(message) → \(expected)", line: line)
    } catch {
        failures += 1
        print("FAIL \(message): \(error) (line \(line))")
    }
}

func fresh() -> PreviewState {
    var s = PreviewState.seed()
    s.setBalance(10_000)
    return s
}

let selfId = SandboxUser.selfId

// MARK: Balance

do {
    var s = fresh()
    check(s.balance == 10_000, "setBalance")
    s.setBalance(-5)
    check(s.balance == 0, "negative clamps to 0")
    s.setBalance(.max)
    check(s.balance == s.config.maxBalance, "clamps to maxBalance")
    s.setBalance(100)
    try! s.adjustBalance(by: 50)
    try! s.adjustBalance(by: -500)
    check(s.balance == 0, "add then subtract below zero clamps")
    expectError(.overflow, "adjust overflow") { var t = s; t.balance = .max; try t.adjustBalance(by: 1) }
    let other = s.users.first { !$0.isSelf }!.id
    try! s.receiveStars(250, from: other, note: "")
    check(s.balance == 250, "incoming Stars credited")
    check(s.ledger.first?.kind == .incoming && s.ledger.first?.counterpartyId == other, "incoming logged with counterparty")
    expectError(.invalidAmount, "incoming 0") { try s.receiveStars(0, from: other, note: "") }
    expectError(.unknownUser, "incoming from self") { try s.receiveStars(5, from: selfId, note: "") }
    s.resetBalance()
    check(s.balance == s.config.startingBalance, "reset to starting balance")
}

// MARK: Purchase, quantity, supply, refund

do {
    var s = fresh()
    let fox = s.catalog.first { $0.title == "Glass Fox" }!
    let bought = try! s.purchase(templateId: fox.id, quantity: 3)
    check(bought.count == 3 && s.ownGifts.count == 3, "bought 3 copies")
    check(s.balance == 10_000 - 3 * fox.priceStars, "charged price × quantity")
    check(s.catalog.first { $0.id == fox.id }!.soldCount == 3, "supply counted")
    expectError(.invalidQuantity, "quantity 0") { try s.purchase(templateId: fox.id, quantity: 0) }
    expectError(.insufficientBalance(needed: fox.priceStars * 100, have: s.balance), "too expensive") { try s.purchase(templateId: fox.id, quantity: 100) }

    var limited = fresh()
    let nebula = limited.catalog.first { $0.title == "Pocket Nebula" }!
    if let i = limited.catalog.firstIndex(where: { $0.id == nebula.id }) { limited.catalog[i].soldCount = nebula.totalIssued - 1 }
    limited.setBalance(1_000_000)
    expectError(.soldOut(remaining: 1), "supply limit") { try limited.purchase(templateId: nebula.id, quantity: 2) }
    _ = try! limited.purchase(templateId: nebula.id, quantity: 1)
    expectError(.soldOut(remaining: 0), "sold out") { try limited.purchase(templateId: nebula.id, quantity: 1) }

    let entry = s.ledger.first { $0.kind == .purchase }!
    let before = s.balance
    try! s.refund(entryId: entry.id)
    check(s.balance == before + 3 * fox.priceStars, "refund credits the full price")
    check(s.ownGifts.isEmpty, "refund removes the gifts")
    check(s.catalog.first { $0.id == fox.id }!.soldCount == 0, "refund returns supply")
    expectError(.notRefundable, "double refund") { try s.refund(entryId: entry.id) }

    var u = fresh()
    let g = try! u.purchase(templateId: u.catalog.first { $0.title == "Glass Fox" }!.id)
    let e = u.ledger.first { $0.kind == .purchase }!.id
    let run = try! u.planUpgrade(giftId: g[0].id)
    try! u.commitUpgrade(run)
    expectError(.notRefundable, "upgraded purchase not refundable") { try u.refund(entryId: e) }
}

// MARK: Sending and receiving

do {
    var s = fresh()
    let alpha = s.users.first { $0.name == "Sandbox Alpha" }!.id
    let crane = s.catalog.first { $0.title == "Paper Crane" }!
    let sent = try! s.sendGift(templateId: crane.id, to: alpha, message: "hi", anonymous: true, quantity: 2)
    check(sent.allSatisfy { $0.ownerId == alpha && $0.senderId == selfId && $0.isAnonymous && $0.message == "hi" }, "sent gifts owned by recipient, anonymous, with message")
    check(s.balance == 10_000 - 2 * crane.priceStars, "sending charges you")
    check(s.messages.filter { $0.involves(selfId, alpha) }.count == 2, "chat messages created")
    check(s.ledger.first?.kind == .sent, "sent logged")
    expectError(.recipientIsSelf, "send to self") { try s.sendGift(templateId: crane.id, to: selfId, message: nil, anonymous: false) }
    expectError(.unknownUser, "send to unknown") { try s.sendGift(templateId: crane.id, to: UUID(), message: nil, anonymous: false) }

    let balance = s.balance
    let got = try! s.receiveGift(templateId: crane.id, from: alpha, message: "  ", anonymous: false)
    check(got[0].ownerId == selfId && got[0].senderId == alpha && got[0].message == nil, "received gift is yours, blank message dropped")
    check(s.balance == balance, "receiving is free")
}

// MARK: Upgrade (random and manual)

do {
    var s = fresh()
    let comet = s.catalog.first { $0.title == "Copper Comet" }!
    let g = try! s.purchase(templateId: comet.id)[0]
    let picks = GiftAttributeKind.allCases.map { kind in s.pools.filter { $0.kind == kind }.min { $0.rarityPermille < $1.rarityPermille }! }
    let run = try! s.planUpgrade(giftId: g.id, attributes: picks)
    check(run.result.attributes.map(\.id) == picks.map(\.id), "manual picks kept in order")
    let before = s.balance
    let result = try! s.commitUpgrade(run)
    check(result.isUpgraded && result.serialNumber == 1, "serial #1")
    check(s.balance == before - comet.upgradeCostStars, "upgrade charged")
    check(result.rarityPermille == picks.map(\.rarityPermille).min(), "rarity = rarest trait")
    expectError(.alreadyUpgraded, "upgrade twice") { _ = try s.planUpgrade(giftId: g.id) }
    let g2 = try! s.purchase(templateId: comet.id)[0]
    let r2 = try! s.commitUpgrade(try! s.planUpgrade(giftId: g2.id))
    check(r2.serialNumber == 2, "serials increase per item")
    let g3 = try! s.purchase(templateId: comet.id)[0].id
    expectError(.emptyPool(.pattern), "manual needs every kind") { _ = try s.planUpgrade(giftId: g3, attributes: Array(picks.prefix(2))) }
}

// MARK: Transfer and conversion

do {
    var s = fresh()
    let beta = s.users.first { $0.name == "Sandbox Beta" }!.id
    let gamma = s.users.first { $0.name == "Sandbox Gamma" }!.id
    let owl = s.catalog.first { $0.title == "Clockwork Owl" }!
    let g = try! s.purchase(templateId: owl.id)[0]
    try! s.transfer(giftId: g.id, to: beta)
    check(s.gift(g.id)!.ownerId == beta, "transferred to Beta")
    try! s.transfer(giftId: g.id, to: gamma)
    check(s.gift(g.id)!.ownerId == gamma && s.gift(g.id)!.senderId == beta, "transfer between two sandbox users")
    expectError(.recipientIsSelf, "transfer to current owner") { try s.transfer(giftId: g.id, to: gamma) }
    expectError(.notOwnedBySelf, "convert someone else's") { try s.convertToStars(giftId: g.id) }

    let c = try! s.purchase(templateId: owl.id)[0]
    let before = s.balance
    let value = try! s.convertToStars(giftId: c.id)
    check(value == owl.priceStars * 85 / 100, "convert at 85%")
    check(s.balance == before + value && s.gift(c.id) == nil, "convert credits and removes")
    let u = try! s.purchase(templateId: owl.id)[0]
    try! s.commitUpgrade(try! s.planUpgrade(giftId: u.id))
    expectError(.upgradedCannotConvert, "collectibles can't convert") { try s.convertToStars(giftId: u.id) }
}

// MARK: Marketplace

do {
    var s = fresh()
    let delta = s.users.first { $0.name == "Sandbox Delta" }!.id
    let fox = s.catalog.first { $0.title == "Glass Fox" }!
    let regular = try! s.purchase(templateId: fox.id)[0]
    expectError(.onlyCollectiblesCanBeListed, "regular can't be listed") { try s.list(giftId: regular.id, price: 100) }
    try! s.commitUpgrade(try! s.planUpgrade(giftId: regular.id))
    expectError(.invalidAmount, "price 0") { try s.list(giftId: regular.id, price: 0) }
    let listing = try! s.list(giftId: regular.id, price: 2_000)
    expectError(.alreadyListed, "list twice") { try s.list(giftId: regular.id, price: 10) }
    expectError(.listedGiftLocked, "listed gift can't transfer") { try s.transfer(giftId: regular.id, to: delta) }
    expectError(.ownListing, "can't buy own") { try s.buy(listingId: listing.id) }
    try! s.updateListingPrice(listingId: listing.id, price: 3_000)
    let before = s.balance
    let proceeds = try! s.simulateSale(listingId: listing.id, buyerId: delta)
    check(proceeds == 3_000 - 3_000 * 5 / 100, "proceeds minus 5% fee")
    check(s.balance == before + proceeds, "sale credited")
    check(s.gift(regular.id)!.ownerId == delta && s.listings.isEmpty, "buyer owns it, listing gone")

    try! s.generateListings(count: 5)
    check(s.listings.count == 5 && s.listings.allSatisfy { $0.sellerId != selfId }, "generated 5 listings from others")
    let cheapest = s.listings.min { $0.price < $1.price }!
    s.setBalance(cheapest.price)
    try! s.buy(listingId: cheapest.id)
    check(s.balance == 0 && s.gift(cheapest.giftId)!.ownerId == selfId, "bought listing with exact balance")
    let next = s.listings.first!
    expectError(.insufficientBalance(needed: next.price, have: 0), "can't afford") { try s.buy(listingId: next.id) }

    let own = s.gift(cheapest.giftId)!
    let l2 = try! s.list(giftId: own.id, price: 10)
    try! s.delist(listingId: l2.id)
    check(s.listing(forGift: own.id) == nil, "delisted")
}

// MARK: Management and users

do {
    var s = fresh()
    let g = try! s.purchase(templateId: s.catalog[0].id)[0]
    s.setPinned(g.id, true)
    s.setHidden(g.id, true)
    check(s.gift(g.id)!.isHidden && !s.gift(g.id)!.isPinned, "hiding unpins")
    let copy = s.duplicate(g.id)!
    check(s.ownGifts.count == 2 && copy.id != g.id, "duplicate")
    s.remove(copy.id)
    check(s.ownGifts.count == 1, "remove")
    let user = s.addUser(name: "  Test  ")
    check(user.name == "Test", "add user trims")
    _ = try! s.sendGift(templateId: s.catalog[0].id, to: user.id, message: nil, anonymous: false)
    try! s.removeUser(user.id)
    check(!s.inventory.contains { $0.ownerId == user.id }, "removing a user removes their gifts")
    expectError(.cannotRemoveSelf, "can't remove self") { try s.removeUser(selfId) }
}

// MARK: Ledger consistency

do {
    var s = fresh()
    let start = s.balance
    let others = s.users.filter { !$0.isSelf }.map(\.id)
    for i in 0 ..< 40 {
        let t = s.catalog[i % s.catalog.count].id
        switch i % 5 {
        case 0: _ = try? s.purchase(templateId: t, quantity: 1 + i % 3)
        case 1: _ = try? s.sendGift(templateId: t, to: others[i % others.count], message: nil, anonymous: i % 2 == 0)
        case 2: if let g = s.ownGifts.first(where: { !$0.isUpgraded }) { _ = try? s.convertToStars(giftId: g.id) }
        case 3: try? s.receiveStars(Int64(100 + i), from: others[0], note: "")
        default: if let g = s.ownGifts.first(where: { !$0.isUpgraded }) { _ = try? s.commitUpgrade(try s.planUpgrade(giftId: g.id)) }
        }
    }
    let sum = s.ledger.filter { $0.note != "starting balance" && !($0.kind == .manual && $0.note == "manual set") }.reduce(Int64(0)) { $0 + $1.delta }
    check(start + sum == s.balance, "balance equals start + sum of ledger deltas")
}

// MARK: Persistence

do {
    var s = fresh()
    let alpha = s.users.first { !$0.isSelf }!.id
    _ = try! s.sendGift(templateId: s.catalog[0].id, to: alpha, message: "m", anonymous: false)
    try! s.generateListings(count: 2)
    let data = try! SandboxCodec.encode(s)
    let back = try! SandboxCodec.decode(data)
    check(back.balance == s.balance && back.inventory == s.inventory && back.listings == s.listings, "round trip keeps balance, gifts, listings")
    check(back.messages == s.messages && back.users == s.users && back.ledger == s.ledger, "round trip keeps chats, users, history")

    let v1 = """
    {"schema":1,"balance":4200,"ledger":[{"id":"\(UUID().uuidString)","date":"2026-12-01T10:00:00Z","delta":4200,"note":"seed"}],
     "catalog":[],"inventory":[{"id":"\(UUID().uuidString)","templateId":"\(UUID().uuidString)","title":"Old","symbol":"star","priceStars":10,
     "upgradeCostStars":1,"totalIssued":5,"isUpgraded":false,"attributes":[],"baseHue":0.5,"isPinned":true,"acquiredAt":"2026-12-01T10:00:00Z"}],
     "pools":[],"serialCounters":{}}
    """
    let migrated = try! SandboxCodec.decode(Data(v1.utf8))
    check(migrated.schema == PreviewState.currentSchema && migrated.balance == 4200, "schema 1 file migrates")
    check(migrated.ownGifts.count == 1 && migrated.ownGifts[0].isPinned, "schema 1 gifts become yours")
    check(migrated.users.contains { $0.isSelf } && !migrated.pools.isEmpty, "migration seeds users and pools")
    check(migrated.ledger.first?.kind == .manual, "old ledger entries default to manual")
    expectError(.importFailed("written by a newer sandbox (schema 99)"), "future schema refused") { _ = try SandboxCodec.decode(Data("{\"schema\":99}".utf8)) }
    do {
        _ = try SandboxCodec.decode(Data("not json".utf8))
        failures += 1
        print("FAIL garbage accepted")
    } catch {
        check(true, "garbage rejected")
    }
}

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
