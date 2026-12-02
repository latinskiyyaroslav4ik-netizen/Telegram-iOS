import UIKit
import SwiftUI

// MARK: - Gifts tab

enum GiftScope: String, CaseIterable, Identifiable {
    case catalog = "Catalog"
    case mine = "My Gifts"
    case hidden = "Hidden"

    var id: String { self.rawValue }
}

enum GiftSort: String, CaseIterable, Identifiable {
    case pinnedFirst = "Pinned first"
    case priceAscending = "Price ↑"
    case priceDescending = "Price ↓"
    case name = "Name"
    case rarity = "Rarest first"
    case newest = "Newest"

    var id: String { self.rawValue }
}

enum GiftFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case available = "Available"
    case limited = "Limited"
    case unlimited = "Unlimited"
    case collectible = "Collectibles"
    case regular = "Regular"

    var id: String { self.rawValue }
}

func sortedAndFiltered(_ gifts: [SyntheticGift], search: String, filter: GiftFilter, sort: GiftSort) -> [SyntheticGift] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let filtered = gifts.filter { gift in
        if !query.isEmpty {
            let haystack = ([gift.title] + gift.attributes.map(\.name) + [gift.serialNumber.map { "#\($0)" } ?? ""]).joined(separator: " ").lowercased()
            if !haystack.contains(query) { return false }
        }
        switch filter {
        case .all: return true
        case .available: return gift.remainingSupply > 0
        case .limited: return gift.isLimited
        case .unlimited: return !gift.isLimited
        case .collectible: return gift.isUpgraded
        case .regular: return !gift.isUpgraded
        }
    }
    return filtered.enumerated().sorted { lhs, rhs in
        let a = lhs.element, b = rhs.element
        switch sort {
        case .pinnedFirst:
            if a.isPinned != b.isPinned { return a.isPinned }
        case .priceAscending:
            if a.priceStars != b.priceStars { return a.priceStars < b.priceStars }
        case .priceDescending:
            if a.priceStars != b.priceStars { return a.priceStars > b.priceStars }
        case .name:
            let order = a.title.localizedCaseInsensitiveCompare(b.title)
            if order != .orderedSame { return order == .orderedAscending }
        case .rarity:
            let ra = a.rarityPermille ?? Int.max, rb = b.rarityPermille ?? Int.max
            if ra != rb { return ra < rb }
        case .newest:
            if a.acquiredAt != b.acquiredAt { return a.acquiredAt > b.acquiredAt }
        }
        return lhs.offset < rhs.offset
    }.map(\.element)
}

struct GiftsTab: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var scope: GiftScope = .catalog
    @State var search = ""
    @State var filter: GiftFilter = .all
    @State var sort: GiftSort = .pinnedFirst
    @State var showSend = false
    @State var showReceive = false

    private var items: [SyntheticGift] {
        let state = self.store.state
        let base: [SyntheticGift]
        switch self.scope {
        case .catalog: base = state.catalog
        case .mine: base = state.ownGifts.filter { !$0.isHidden }
        case .hidden: base = state.ownGifts.filter { $0.isHidden }
        }
        return sortedAndFiltered(base, search: self.search, filter: self.filter, sort: self.sort)
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Picker("Scope", selection: self.$scope) {
                        ForEach(GiftScope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    if self.items.isEmpty {
                        Text(self.scope == .catalog ? "No catalog items match" : "Nothing here yet")
                            .foregroundColor(.secondary)
                    }
                    ForEach(self.items) { gift in
                        NavigationLink {
                            if self.scope == .catalog {
                                CatalogItemView(store: self.store, templateId: gift.id)
                            } else {
                                OwnedGiftView(store: self.store, giftId: gift.id)
                            }
                        } label: {
                            GiftRow(gift: gift)
                        }
                        .swipeActions(edge: .trailing) {
                            if self.scope != .catalog {
                                Button(role: .destructive) {
                                    self.store.perform { $0.remove(gift.id) }
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                                Button {
                                    self.store.perform { $0.setHidden(gift.id, !gift.isHidden) }
                                } label: {
                                    Label(gift.isHidden ? "Unhide" : "Hide", systemImage: gift.isHidden ? "eye" : "eye.slash")
                                }
                                .tint(.gray)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            if self.scope == .mine {
                                Button {
                                    self.store.perform { $0.setPinned(gift.id, !gift.isPinned) }
                                } label: {
                                    Label(gift.isPinned ? "Unpin" : "Pin", systemImage: gift.isPinned ? "pin.slash" : "pin")
                                }
                                .tint(.orange)
                                Button {
                                    self.store.perform { $0.duplicate(gift.id) }
                                } label: {
                                    Label("Duplicate", systemImage: "plus.square.on.square")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                    if self.scope == .catalog {
                        Button {
                            self.store.perform { s in
                                s.catalog.append(.template("New Gift", symbol: "gift.fill", price: 100, upgrade: 10, issued: 10_000, hue: Double.random(in: 0 ... 1)))
                            }
                        } label: {
                            Label("Add catalog item", systemImage: "plus")
                        }
                    }
                } header: {
                    Text("\(self.items.count) shown · \(self.filter.rawValue) · \(self.sort.rawValue)")
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: self.$search, prompt: "Search gifts, attributes, #serial")
            .navigationTitle("Sandbox Gifts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                CloseToolbar(onClose: self.onClose)
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Section("Send / receive") {
                            Button { self.showSend = true } label: { Label("Send a gift…", systemImage: "paperplane") }
                            Button { self.showReceive = true } label: { Label("Receive a gift…", systemImage: "tray.and.arrow.down") }
                        }
                        Section("Filter") {
                            Picker("Filter", selection: self.$filter) {
                                ForEach(GiftFilter.allCases) { Text($0.rawValue).tag($0) }
                            }
                        }
                        Section("Sort") {
                            Picker("Sort", selection: self.$sort) {
                                ForEach(GiftSort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: self.$showSend) {
                SendGiftSheet(store: self.store, recipientId: nil, templateId: nil)
            }
            .sheet(isPresented: self.$showReceive) {
                ReceiveGiftSheet(store: self.store, senderId: nil, templateId: nil)
            }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Catalog item

struct CatalogItemView: View {
    @ObservedObject var store: PreviewStore
    let templateId: UUID

    @State var quantity = 1
    @State var showPurchase = false
    @State var showSend = false
    @State var showReceive = false
    @State var notice: String?

    var body: some View {
        let gift = self.store.giftBinding(self.templateId, in: .catalog)
        let item = gift.wrappedValue
        Form {
            Section {
                HStack {
                    Spacer()
                    GiftCardView(gift: item, size: 180)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section("Details") {
                LabeledRow(title: "Price", value: "★ \(item.priceStars.formatted())")
                LabeledRow(title: "Availability", value: item.isLimited ? (item.remainingSupply == 0 ? "Sold out" : "\(item.remainingSupply.formatted()) of \(item.totalIssued.formatted()) left") : "Unlimited")
                LabeledRow(title: "Acquired so far", value: item.soldCount.formatted())
                LabeledRow(title: "Upgrade cost", value: "★ \(item.upgradeCostStars.formatted())")
                LabeledRow(title: "Convert value", value: "★ \(self.store.state.conversionValue(of: item).formatted())")
            }

            Section("Acquire") {
                Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                Button {
                    self.showPurchase = true
                } label: {
                    Label("Buy for yourself…", systemImage: "cart")
                }
                Button {
                    self.showSend = true
                } label: {
                    Label("Send to a sandbox user…", systemImage: "paperplane")
                }
                Button {
                    self.showReceive = true
                } label: {
                    Label("Simulate receiving from a sandbox user…", systemImage: "tray.and.arrow.down")
                }
            }

            Section {
                TextField("Title", text: gift.title)
                TextField("SF Symbol", text: gift.symbol)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                StarsField(title: "Price", value: gift.priceStars)
                StarsField(title: "Upgrade cost", value: gift.upgradeCostStars)
                Toggle("Limited supply", isOn: gift.isLimited)
                if item.isLimited {
                    Stepper("Total supply: \(item.totalIssued.formatted())", value: gift.totalIssued, in: max(1, item.soldCount) ... 1_000_000, step: 100)
                }
                HStack {
                    Text("Base hue")
                    Slider(value: gift.baseHue, in: 0 ... 1)
                }
            } header: {
                Text("Edit catalog item")
            }

            Section {
                Button("Remove from catalog", role: .destructive) {
                    self.store.perform { s in s.catalog.removeAll { $0.id == self.templateId } }
                }
            } footer: {
                Text("Gifts already acquired from this item stay in their owners' collections.")
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: self.$showPurchase) {
            PurchasePreviewSheet(store: self.store, templateId: self.templateId, quantity: self.quantity)
        }
        .sheet(isPresented: self.$showSend) {
            SendGiftSheet(store: self.store, recipientId: nil, templateId: self.templateId)
        }
        .sheet(isPresented: self.$showReceive) {
            ReceiveGiftSheet(store: self.store, senderId: nil, templateId: self.templateId)
        }
        .sandboxNotice(self.$notice)
    }
}

// MARK: - Owned gift

struct OwnedGiftView: View {
    @ObservedObject var store: PreviewStore
    let giftId: UUID

    @State var upgradeRun: UpgradeRun?
    @State var showManualUpgrade = false
    @State var showTransfer = false
    @State var showList = false
    @State var confirmConvert = false
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        let gift = self.store.giftBinding(self.giftId, in: .inventory)
        let item = gift.wrappedValue
        let isMine = item.ownerId == SandboxUser.selfId
        let listing = state.listing(forGift: self.giftId)
        Form {
            Section {
                HStack {
                    Spacer()
                    GiftCardView(gift: item, size: 180)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                if item.isUpgraded {
                    FlowChips(attributes: item.attributes)
                        .listRowBackground(Color.clear)
                }
            }

            Section("Details") {
                LabeledRow(title: "Owner", value: state.user(item.ownerId)?.name ?? "—")
                if item.senderId != nil || item.isAnonymous {
                    LabeledRow(title: "From", value: item.isAnonymous ? "Anonymous" : (state.user(item.senderId)?.name ?? "—"))
                }
                if let message = item.message {
                    Text("“\(message)”").font(.callout).foregroundColor(.secondary)
                }
                LabeledRow(title: "Acquired", value: item.acquiredAt.formatted(date: .abbreviated, time: .shortened))
                LabeledRow(title: "Kind", value: item.isUpgraded ? "Collectible" : "Regular")
                if let rarity = item.rarityPermille {
                    LabeledRow(title: "Rarest trait", value: String(format: "%.1f%%", Double(rarity) / 10))
                }
                if let listing = listing {
                    LabeledRow(title: "Listed for", value: "★ \(listing.price.formatted())")
                }
            }

            if isMine {
                Section("Actions") {
                    Toggle("Pinned", isOn: Binding(get: { item.isPinned }, set: { v in self.store.perform { $0.setPinned(self.giftId, v) } }))
                    Toggle("Hidden", isOn: Binding(get: { item.isHidden }, set: { v in self.store.perform { $0.setHidden(self.giftId, v) } }))
                    if !item.isUpgraded {
                        Button {
                            switch self.store.perform({ try $0.planUpgrade(giftId: self.giftId) }) {
                            case let .success(run): self.upgradeRun = run
                            case let .failure(error): self.notice = error.localizedDescription
                            }
                        } label: {
                            HStack {
                                Label("Upgrade (random)", systemImage: "wand.and.stars")
                                Spacer()
                                StarsLabel(value: item.upgradeCostStars, font: .callout)
                            }
                        }
                        Button {
                            self.showManualUpgrade = true
                        } label: {
                            Label("Upgrade (choose attributes)…", systemImage: "slider.horizontal.3")
                        }
                        Button {
                            self.confirmConvert = true
                        } label: {
                            HStack {
                                Label("Convert to Stars", systemImage: "star.circle")
                                Spacer()
                                StarsLabel(value: state.conversionValue(of: item), font: .callout)
                            }
                        }
                    } else if let listing = listing {
                        Button("Delist from market", role: .destructive) {
                            self.notice = self.store.run { try $0.delist(listingId: listing.id) } ?? "Delisted"
                        }
                    } else {
                        Button {
                            self.showList = true
                        } label: {
                            Label("List on sandbox market…", systemImage: "tag")
                        }
                        Button("Revert upgrade", role: .destructive) {
                            self.notice = self.store.run { try $0.revertUpgrade(giftId: self.giftId) }
                        }
                    }
                    Button {
                        self.showTransfer = true
                    } label: {
                        Label("Transfer to a sandbox user…", systemImage: "arrow.right.circle")
                    }
                    .disabled(listing != nil)
                    Button {
                        self.store.perform { $0.duplicate(self.giftId) }
                        self.notice = "Duplicated"
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    Button("Remove", role: .destructive) {
                        self.store.perform { $0.remove(self.giftId) }
                    }
                }
            } else {
                Section {
                    Button {
                        self.showTransfer = true
                    } label: {
                        Label("Transfer to another sandbox user…", systemImage: "arrow.right.circle")
                    }
                    .disabled(listing != nil)
                } footer: {
                    Text("Held by another sandbox user. Buy it on the Market, or move it between sandbox users here.")
                }
            }

            Section {
                TextField("Title", text: gift.title)
                TextField("SF Symbol", text: gift.symbol)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                StarsField(title: "Price", value: gift.priceStars)
                StarsField(title: "Upgrade cost", value: gift.upgradeCostStars)
                if item.isUpgraded {
                    Stepper("Serial: #\(item.serialNumber ?? 0)", value: Binding(
                        get: { item.serialNumber ?? 1 },
                        set: { gift.wrappedValue.serialNumber = $0 }
                    ), in: 1 ... max(1, max(item.totalIssued, item.serialNumber ?? 1) * 2))
                    Stepper("Total supply: \(item.totalIssued.formatted())", value: gift.totalIssued, in: 0 ... 1_000_000, step: 100)
                }
                ForEach(gift.attributes) { $attribute in
                    AttributeEditorRow(attribute: $attribute)
                }
                .onDelete { offsets in
                    gift.wrappedValue.attributes.remove(atOffsets: offsets)
                }
                Menu {
                    ForEach(GiftAttributeKind.allCases) { kind in
                        Button(kind.title) {
                            gift.wrappedValue.attributes.append(GiftAttribute(kind: kind, name: "Custom \(kind.title)", rarityPermille: 100, hue: item.baseHue))
                        }
                    }
                } label: {
                    Label("Add attribute", systemImage: "plus")
                }
            } header: {
                Text("Edit")
            } footer: {
                Text("Attribute weights are rarity in ‰ (10‰ = 1%). Edits apply to this copy only.")
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: self.$upgradeRun) { run in
            UpgradeAnimationView(run: run) { apply in
                if apply {
                    switch self.store.perform({ try $0.commitUpgrade(run) }) {
                    case let .success(result): self.notice = "Upgraded → #\(result.serialNumber ?? 0)"
                    case let .failure(error): self.notice = error.localizedDescription
                    }
                } else {
                    self.notice = "Upgrade discarded, nothing charged"
                }
                self.upgradeRun = nil
            }
        }
        .sheet(isPresented: self.$showManualUpgrade) {
            ManualUpgradeSheet(store: self.store, giftId: self.giftId) { run in
                self.showManualUpgrade = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.upgradeRun = run }
            }
        }
        .sheet(isPresented: self.$showTransfer) {
            TransferSheet(store: self.store, giftId: self.giftId)
        }
        .sheet(isPresented: self.$showList) {
            ListForSaleSheet(store: self.store, giftId: self.giftId)
        }
        .confirmationDialog("Convert \(item.title) into ★ \(state.conversionValue(of: item).formatted()) synthetic Stars? The gift is removed.", isPresented: self.$confirmConvert, titleVisibility: .visible) {
            Button("Convert") {
                switch self.store.perform({ try $0.convertToStars(giftId: self.giftId) }) {
                case let .success(value): self.notice = "Converted for ★ \(value.formatted())"
                case let .failure(error): self.notice = error.localizedDescription
                }
            }
        }
        .sandboxNotice(self.$notice)
    }
}

struct FlowChips: View {
    let attributes: [GiftAttribute]

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            ForEach(self.attributes) { attribute in
                AttributeChip(attribute: attribute)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Sheets

struct SheetContainer<Content: View>: View {
    let title: String
    @Environment(\.dismiss) var dismiss
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationView {
            self.content()
                .navigationTitle(self.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { self.dismiss() }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    PreviewBanner().padding(.bottom, 6)
                }
        }
    }
}

struct PurchasePreviewSheet: View {
    @ObservedObject var store: PreviewStore
    let templateId: UUID
    @State var quantity: Int

    @State var outcome: String?

    var body: some View {
        let item = self.store.state.catalog.first { $0.id == self.templateId } ?? .placeholder
        let balance = self.store.state.balance
        let product = item.priceStars.multipliedReportingOverflow(by: Int64(self.quantity))
        let cost = product.partialValue
        let overflow = product.overflow
        let after = overflow ? Int64.min : balance - cost
        SheetContainer(title: "Purchase preview") {
            Form {
                Section {
                    HStack {
                        Spacer()
                        GiftCardView(gift: item, size: 160)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                    LabeledRow(title: "Balance", value: "★ \(balance.formatted())")
                    LabeledRow(title: "Total", value: overflow ? "—" : "★ \(cost.formatted())")
                    HStack {
                        Text("After purchase")
                        Spacer()
                        Text(overflow ? "—" : "★ \(after.formatted())").foregroundColor(after < 0 ? .red : .secondary).monospacedDigit()
                    }
                    if item.isLimited {
                        LabeledRow(title: "Available", value: item.remainingSupply.formatted())
                    }
                }
                Section {
                    Button {
                        let quantity = self.quantity
                        switch self.store.perform({ try $0.purchase(templateId: self.templateId, quantity: quantity) }) {
                        case let .success(items): self.outcome = "\(items.count)× \(item.title) added to My Gifts"
                        case let .failure(error): self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Confirm purchase (synthetic)").frame(maxWidth: .infinity)
                    }
                    .disabled(overflow || after < 0)
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}

struct SendGiftSheet: View {
    @ObservedObject var store: PreviewStore
    @State var recipientId: UUID?
    @State var templateId: UUID?

    @State var quantity = 1
    @State var message = ""
    @State var anonymous = false
    @State var outcome: String?

    var body: some View {
        let state = self.store.state
        let item = state.catalog.first { $0.id == self.templateId }
        let cost = (item?.priceStars ?? 0) * Int64(self.quantity)
        SheetContainer(title: "Send a gift") {
            Form {
                Section("Recipient") {
                    UserPicker(title: "To", users: state.users.filter { !$0.isSelf }, selection: self.$recipientId)
                }
                Section("Gift") {
                    Picker("Gift", selection: self.$templateId) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(state.catalog) { gift in
                            Text("\(gift.title) · ★ \(gift.priceStars.formatted())").tag(UUID?.some(gift.id))
                        }
                    }
                    Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                }
                Section("Message") {
                    TextField("Add a message (optional)", text: self.$message)
                    Toggle("Send anonymously", isOn: self.$anonymous)
                }
                if let item = item {
                    Section("Preview") {
                        HStack {
                            Spacer()
                            GiftCardView(gift: item, size: 120)
                            Spacer()
                        }
                        LabeledRow(title: "Total", value: "★ \(cost.formatted())")
                        LabeledRow(title: "Balance after", value: "★ \((state.balance - cost).formatted())")
                    }
                }
                Section {
                    Button {
                        guard let recipient = self.recipientId, let template = self.templateId else {
                            self.outcome = "Choose a recipient and a gift"
                            return
                        }
                        let quantity = self.quantity, text = self.message, anonymous = self.anonymous
                        switch self.store.perform({ try $0.sendGift(templateId: template, to: recipient, message: text, anonymous: anonymous, quantity: quantity) }) {
                        case let .success(items):
                            self.outcome = "Sent \(items.count)× to \(state.user(recipient)?.name ?? "?") — see their sandbox chat"
                            self.message = ""
                        case let .failure(error):
                            self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Confirm & send (synthetic)").frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}

struct ReceiveGiftSheet: View {
    @ObservedObject var store: PreviewStore
    @State var senderId: UUID?
    @State var templateId: UUID?

    @State var quantity = 1
    @State var message = ""
    @State var anonymous = false
    @State var outcome: String?

    var body: some View {
        let state = self.store.state
        SheetContainer(title: "Receive a gift") {
            Form {
                Section("From") {
                    UserPicker(title: "Sender", users: state.users.filter { !$0.isSelf }, selection: self.$senderId)
                    Toggle("Sender is anonymous", isOn: self.$anonymous)
                }
                Section("Gift") {
                    Picker("Gift", selection: self.$templateId) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(state.catalog) { gift in
                            Text(gift.title).tag(UUID?.some(gift.id))
                        }
                    }
                    Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                    TextField("Message from sender (optional)", text: self.$message)
                }
                Section {
                    Button {
                        guard let sender = self.senderId, let template = self.templateId else {
                            self.outcome = "Choose a sender and a gift"
                            return
                        }
                        let quantity = self.quantity, text = self.message, anonymous = self.anonymous
                        switch self.store.perform({ try $0.receiveGift(templateId: template, from: sender, message: text, anonymous: anonymous, quantity: quantity) }) {
                        case let .success(items): self.outcome = "\(items.count)× added to My Gifts"
                        case let .failure(error): self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Receive (synthetic)").frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.secondary)
                    }
                } footer: {
                    Text("Receiving is free for you and counts against the item's supply.")
                }
            }
        }
    }
}

struct TransferSheet: View {
    @ObservedObject var store: PreviewStore
    let giftId: UUID

    @State var recipientId: UUID?
    @State var message = ""
    @State var outcome: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let state = self.store.state
        let gift = state.gift(self.giftId) ?? .placeholder
        SheetContainer(title: "Transfer gift") {
            Form {
                Section {
                    HStack {
                        Spacer()
                        GiftCardView(gift: gift, size: 120)
                        Spacer()
                    }
                    LabeledRow(title: "From", value: state.user(gift.ownerId)?.name ?? "—")
                    UserPicker(title: "To", users: state.users.filter { $0.id != gift.ownerId }, selection: self.$recipientId)
                    TextField("Message (optional)", text: self.$message)
                }
                Section {
                    Button {
                        guard let recipient = self.recipientId else {
                            self.outcome = "Choose a recipient"
                            return
                        }
                        let text = self.message
                        if let error = self.store.run({ try $0.transfer(giftId: self.giftId, to: recipient, message: text) }) {
                            self.outcome = error
                        } else {
                            self.dismiss()
                        }
                    } label: {
                        Text("Confirm transfer (synthetic)").frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.red)
                    }
                }
            }
        }
    }
}

struct ListForSaleSheet: View {
    @ObservedObject var store: PreviewStore
    let giftId: UUID

    @State var price: Int64 = 0
    @State var outcome: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let state = self.store.state
        let gift = state.gift(self.giftId) ?? .placeholder
        SheetContainer(title: "List on market") {
            Form {
                Section {
                    HStack {
                        Spacer()
                        GiftCardView(gift: gift, size: 120)
                        Spacer()
                    }
                    StarsField(title: "Price", value: self.$price)
                    LabeledRow(title: "Fee", value: "\(state.config.marketFeePercent)%")
                    LabeledRow(title: "You receive", value: "★ \(state.saleProceeds(price: self.price).formatted())")
                }
                Section {
                    Button {
                        let price = self.price
                        if let error = self.store.run({ try $0.list(giftId: self.giftId, price: price) }) {
                            self.outcome = error
                        } else {
                            self.dismiss()
                        }
                    } label: {
                        Text("List (synthetic)").frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.red)
                    }
                }
            }
        }
        .onAppear {
            if self.price == 0 { self.price = max(1, gift.priceStars * 5) }
        }
    }
}

struct ManualUpgradeSheet: View {
    @ObservedObject var store: PreviewStore
    let giftId: UUID
    let onPlanned: (UpgradeRun) -> Void

    @State var selection: [GiftAttributeKind: UUID] = [:]
    @State var outcome: String?

    private func chosen(_ state: PreviewState) -> [GiftAttribute] {
        return GiftAttributeKind.allCases.compactMap { kind in
            guard let id = self.selection[kind] else { return nil }
            return state.pools.first { $0.id == id }
        }
    }

    var body: some View {
        let state = self.store.state
        var preview = state.gift(self.giftId) ?? .placeholder
        let picks = self.chosen(state)
        preview.isUpgraded = !picks.isEmpty
        preview.attributes = picks
        return SheetContainer(title: "Choose attributes") {
            Form {
                Section {
                    HStack {
                        Spacer()
                        GiftCardView(gift: preview, size: 160)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(GiftAttributeKind.allCases) { kind in
                        Picker(kind.title, selection: Binding(
                            get: { self.selection[kind] },
                            set: { self.selection[kind] = $0 }
                        )) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(state.pools.filter { $0.kind == kind }) { option in
                                Text("\(option.name) · \(option.rarityLabel)").tag(UUID?.some(option.id))
                            }
                        }
                    }
                } footer: {
                    Text("The preview updates as you pick. Nothing is charged until you apply the upgrade after the animation.")
                }
                Section {
                    Button {
                        switch self.store.perform({ try $0.planUpgrade(giftId: self.giftId, attributes: picks) }) {
                        case let .success(run): self.onPlanned(run)
                        case let .failure(error): self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Preview upgrade").frame(maxWidth: .infinity)
                    }
                    .disabled(picks.count != GiftAttributeKind.allCases.count)
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.red)
                    }
                }
            }
        }
    }
}
