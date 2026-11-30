import Foundation
import Combine
import SwiftUI

/// Single source of truth for the sandbox. Main-thread only.
/// Persists to <container>/Library/Application Support/DevPreview/ — outside the
/// app-group container where Postbox and account data live, excluded from backup.
public final class PreviewStore: ObservableObject {
    public static let shared = PreviewStore()

    @Published public private(set) var state: PreviewState {
        didSet { self.persist() }
    }
    @Published public private(set) var lastPersistError: String?

    let fileURL: URL
    private let maxLedgerEntries = 200

    init(fileURL: URL = PreviewStore.defaultURL()) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? PreviewStore.decoder.decode(PreviewState.self, from: data),
           decoded.schema == PreviewState.currentSchema {
            self.state = decoded
        } else {
            self.state = .seed()
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("DevPreview", isDirectory: true)
            .appendingPathComponent("stars-gift-preview.json")
    }

    // MARK: - Balance

    func setBalance(_ value: Int64, note: String = "manual set") {
        let clamped = max(0, value)
        self.mutate { s in
            let delta = clamped &- s.balance
            guard delta != 0 else { return }
            s.balance = clamped
            self.log(&s, delta: delta, note: note)
        }
    }

    func adjustBalance(by delta: Int64) {
        let (sum, overflow) = self.state.balance.addingReportingOverflow(delta)
        self.setBalance(overflow ? (delta > 0 ? .max : 0) : sum, note: delta >= 0 ? "manual credit" : "manual debit")
    }

    // MARK: - Purchase

    @discardableResult
    func purchase(templateId: UUID) -> Result<SyntheticGift, PreviewError> {
        guard let template = self.state.catalog.first(where: { $0.id == templateId }) else {
            return .failure(.notFound)
        }
        guard self.state.balance >= template.priceStars else {
            return .failure(.insufficientBalance(needed: template.priceStars, have: self.state.balance))
        }
        var item = template
        item.id = UUID()
        item.templateId = template.id
        item.acquiredAt = Date()
        item.isPinned = false
        self.mutate { s in
            s.balance -= template.priceStars
            s.inventory.insert(item, at: 0)
            self.log(&s, delta: -template.priceStars, note: "buy \(template.title)")
        }
        return .success(item)
    }

    // MARK: - Upgrade

    /// Rolls the outcome without touching state, so the animation can show the
    /// real result and the user can still discard it.
    func planUpgrade(giftId: UUID) -> Result<UpgradeRun, PreviewError> {
        guard let gift = self.state.inventory.first(where: { $0.id == giftId }) else {
            return .failure(.notFound)
        }
        if gift.isUpgraded { return .failure(.alreadyUpgraded) }
        guard self.state.balance >= gift.upgradeCostStars else {
            return .failure(.insufficientBalance(needed: gift.upgradeCostStars, have: self.state.balance))
        }
        let issued = self.state.serialCounters[gift.templateId.uuidString, default: 0]
        guard issued < gift.totalIssued else { return .failure(.issueExhausted(gift.totalIssued)) }

        var rolled: [GiftAttribute] = []
        for kind in GiftAttributeKind.allCases {
            let options = self.state.pools.filter { $0.kind == kind }
            guard let pick = AttributeRoller.roll(options) else { return .failure(.emptyPool(kind)) }
            rolled.append(pick)
        }
        var result = gift
        result.isUpgraded = true
        result.serialNumber = issued + 1
        result.attributes = rolled
        return .success(UpgradeRun(before: gift, result: result, pools: self.state.pools))
    }

    func commitUpgrade(_ run: UpgradeRun) -> Result<SyntheticGift, PreviewError> {
        guard let index = self.state.inventory.firstIndex(where: { $0.id == run.result.id }) else {
            return .failure(.notFound)
        }
        let current = self.state.inventory[index]
        if current.isUpgraded { return .failure(.alreadyUpgraded) }
        guard self.state.balance >= current.upgradeCostStars else {
            return .failure(.insufficientBalance(needed: current.upgradeCostStars, have: self.state.balance))
        }
        var result = run.result
        // Edits made to the gift while the animation ran still win, except the rolled fields.
        result.title = current.title
        result.symbol = current.symbol
        result.isPinned = current.isPinned
        let serial = result.serialNumber ?? 1
        self.mutate { s in
            s.balance -= current.upgradeCostStars
            s.inventory[index] = result
            let key = current.templateId.uuidString
            s.serialCounters[key] = max(s.serialCounters[key, default: 0], serial)
            self.log(&s, delta: -current.upgradeCostStars, note: "upgrade \(current.title) → #\(serial)")
        }
        return .success(result)
    }

    func revertUpgrade(giftId: UUID) {
        self.mutate { s in
            guard let i = s.inventory.firstIndex(where: { $0.id == giftId }) else { return }
            s.inventory[i].isUpgraded = false
            s.inventory[i].serialNumber = nil
            s.inventory[i].attributes = []
        }
    }

    // MARK: - Inventory

    func removeFromInventory(_ id: UUID) {
        self.mutate { s in s.inventory.removeAll { $0.id == id } }
    }

    func duplicate(_ id: UUID) {
        self.mutate { s in
            guard let i = s.inventory.firstIndex(where: { $0.id == id }) else { return }
            var copy = s.inventory[i]
            copy.id = UUID()
            copy.acquiredAt = Date()
            copy.isPinned = false
            s.inventory.insert(copy, at: i + 1)
        }
    }

    func togglePin(_ id: UUID) {
        self.mutate { s in
            guard let i = s.inventory.firstIndex(where: { $0.id == id }) else { return }
            s.inventory[i].isPinned.toggle()
        }
    }

    func clearInventory() {
        self.mutate { s in
            s.inventory.removeAll()
            s.serialCounters.removeAll()
        }
    }

    // MARK: - Catalog

    func addCatalogItem() {
        self.mutate { s in
            s.catalog.append(.template("New Gift", symbol: "gift.fill", price: 100, upgrade: 10, issued: 10_000, hue: Double.random(in: 0 ... 1)))
        }
    }

    func removeCatalogItem(_ id: UUID) {
        self.mutate { s in s.catalog.removeAll { $0.id == id } }
    }

    // MARK: - Pools

    func addPoolOption(kind: GiftAttributeKind) {
        self.mutate { s in
            s.pools.append(GiftAttribute(kind: kind, name: "New \(kind.title)", rarityPermille: 100, hue: Double.random(in: 0 ... 1)))
        }
    }

    func removePoolOptions(ids: [UUID]) {
        let set = Set(ids)
        self.mutate { s in s.pools.removeAll { set.contains($0.id) } }
    }

    // MARK: - Reset

    func resetAll() {
        self.state = .seed()
    }

    // MARK: - Bindings

    enum GiftList {
        case catalog
        case inventory

        var keyPath: WritableKeyPath<PreviewState, [SyntheticGift]> {
            switch self {
            case .catalog: return \.catalog
            case .inventory: return \.inventory
            }
        }
    }

    func giftBinding(_ id: UUID, in list: GiftList) -> Binding<SyntheticGift> {
        let kp = list.keyPath
        let fallback = self.state[keyPath: kp].first { $0.id == id } ?? .placeholder
        return Binding(
            get: { [weak self] in self?.state[keyPath: kp].first { $0.id == id } ?? fallback },
            set: { [weak self] value in
                self?.mutate { s in
                    guard let i = s[keyPath: kp].firstIndex(where: { $0.id == id }) else { return }
                    s[keyPath: kp][i] = value
                }
            }
        )
    }

    func poolBinding(_ id: UUID) -> Binding<GiftAttribute> {
        let fallback = self.state.pools.first { $0.id == id } ?? GiftAttribute(kind: .model, name: "Removed", rarityPermille: 0)
        return Binding(
            get: { [weak self] in self?.state.pools.first { $0.id == id } ?? fallback },
            set: { [weak self] value in
                self?.mutate { s in
                    guard let i = s.pools.firstIndex(where: { $0.id == id }) else { return }
                    s.pools[i] = value
                }
            }
        )
    }

    // MARK: - Internals

    private func mutate(_ body: (inout PreviewState) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        var s = self.state
        body(&s)
        self.state = s
    }

    private func log(_ s: inout PreviewState, delta: Int64, note: String) {
        s.ledger.insert(LedgerEntry(delta: delta, note: note), at: 0)
        if s.ledger.count > self.maxLedgerEntries {
            s.ledger.removeLast(s.ledger.count - self.maxLedgerEntries)
        }
    }

    private func persist() {
        do {
            let dir = self.fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try PreviewStore.encoder.encode(self.state)
            try data.write(to: self.fileURL, options: .atomic)
            var url = self.fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            if self.lastPersistError != nil { self.lastPersistError = nil }
        } catch {
            self.lastPersistError = error.localizedDescription
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

public struct UpgradeRun: Identifiable {
    public let id = UUID()
    let before: SyntheticGift
    let result: SyntheticGift
    let pools: [GiftAttribute]
}
