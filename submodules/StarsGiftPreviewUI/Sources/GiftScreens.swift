import UIKit
import SwiftUI

// MARK: - Sorting and filtering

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

struct PillButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Label(self.title, systemImage: self.systemImage)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.accentColor.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
    }
}

/// Which send flow to open, and with what preselected.
struct SendRequest: Identifiable {
    let id = UUID()
    var recipientId: UUID?
    var templateId: UUID?
    var ownedGiftId: UUID?
}

// MARK: - Gifts tab

struct GiftsTab: View {
    @ObservedObject var store: PreviewStore

    @State var scope: GiftScope = .catalog
    @State var search = ""
    @State var filter: GiftFilter = .all
    @State var sort: GiftSort = .pinnedFirst
    @State var sendRequest: SendRequest?
    @State var receiveTemplate: UUID??
    @State var showCreate = false
    @State var purchaseTemplate: UUID?
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        let base: [SyntheticGift]
        switch self.scope {
        case .catalog: base = state.catalog
        case .mine: base = state.ownGifts.filter { !$0.isHidden }
        case .hidden: base = state.ownGifts.filter { $0.isHidden }
        }
        let items = sortedAndFiltered(base, search: self.search, filter: self.filter, sort: self.sort)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Scope", selection: self.$scope) {
                    ForEach(GiftScope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PillButton(title: "Send", systemImage: "paperplane.fill") { self.sendRequest = SendRequest() }
                        PillButton(title: "Receive", systemImage: "tray.and.arrow.down.fill") { self.receiveTemplate = .some(nil) }
                        PillButton(title: "Create gift", systemImage: "plus.square.fill") { self.showCreate = true }
                        Menu {
                            Picker("Filter", selection: self.$filter) {
                                ForEach(GiftFilter.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label(self.filter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        }
                        Menu {
                            Picker("Sort", selection: self.$sort) {
                                ForEach(GiftSort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label(self.sort.rawValue, systemImage: "arrow.up.arrow.down")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        }
                    }
                }

                if items.isEmpty {
                    Text(self.scope == .catalog ? "No catalog items match" : "Nothing here yet — buy, receive or create a gift")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 14) {
                    ForEach(items) { gift in
                        NavigationLink {
                            if self.scope == .catalog {
                                CatalogItemView(store: self.store, templateId: gift.id)
                            } else {
                                OwnedGiftView(store: self.store, giftId: gift.id)
                            }
                        } label: {
                            GiftTile(gift: gift, caption: self.scope == .catalog && gift.isLimited && gift.remainingSupply == 0 ? "sold out" : nil)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if self.scope == .catalog {
                                Button { self.purchaseTemplate = gift.id } label: { Label("Buy…", systemImage: "cart") }
                                Button { self.sendRequest = SendRequest(templateId: gift.id) } label: { Label("Send to…", systemImage: "paperplane") }
                                Button { self.receiveTemplate = .some(gift.id) } label: { Label("Receive from…", systemImage: "tray.and.arrow.down") }
                            } else {
                                Button { self.sendRequest = SendRequest(ownedGiftId: gift.id) } label: { Label("Send to…", systemImage: "paperplane") }
                                Button {
                                    self.store.perform { $0.setPinned(gift.id, !gift.isPinned) }
                                } label: { Label(gift.isPinned ? "Unpin" : "Pin", systemImage: gift.isPinned ? "pin.slash" : "pin") }
                                Button {
                                    self.store.perform { $0.setHidden(gift.id, !gift.isHidden) }
                                } label: { Label(gift.isHidden ? "Unhide" : "Hide", systemImage: gift.isHidden ? "eye" : "eye.slash") }
                                Button {
                                    self.store.perform { $0.duplicate(gift.id) }
                                } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                if !gift.isUpgraded {
                                    Button {
                                        switch self.store.perform({ try $0.convertToStars(giftId: gift.id) }) {
                                        case let .success(value): self.notice = "Converted for ★ \(value.formatted())"
                                        case let .failure(error): self.notice = error.localizedDescription
                                        }
                                    } label: { Label("Convert to Stars", systemImage: "star.circle") }
                                }
                                Button(role: .destructive) {
                                    self.store.perform { $0.remove(gift.id) }
                                } label: { Label("Remove", systemImage: "trash") }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 90)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .searchable(text: self.$search, prompt: "Search gifts, attributes, #serial")
        .sheet(item: self.$sendRequest) { request in
            SendGiftSheet(store: self.store, request: request)
        }
        .sheet(isPresented: Binding(get: { self.receiveTemplate != nil }, set: { if !$0 { self.receiveTemplate = nil } })) {
            ReceiveGiftSheet(store: self.store, senderId: nil, templateId: self.receiveTemplate ?? nil)
        }
        .sheet(isPresented: self.$showCreate) {
            CreateGiftSheet(store: self.store)
        }
        .sheet(isPresented: Binding(get: { self.purchaseTemplate != nil }, set: { if !$0 { self.purchaseTemplate = nil } })) {
            if let id = self.purchaseTemplate {
                PurchasePreviewSheet(store: self.store, templateId: id, quantity: 1)
            }
        }
        .sandboxNotice(self.$notice)
    }
}

// MARK: - Catalog item

struct CatalogItemView: View {
    @ObservedObject var store: PreviewStore
    let templateId: UUID

    @State var quantity = 1
    @State var showPurchase = false
    @State var sendRequest: SendRequest?
    @State var showReceive = false
    @State var notice: String?

    var body: some View {
        let gift = self.store.giftBinding(self.templateId, in: .catalog)
        let item = gift.wrappedValue
        return Form {
            Section {
                VStack(spacing: 12) {
                    GiftCardView(gift: item, size: 200, interactive: true)
                    Text("Drag the card to tilt it").font(.caption2).foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        WalletAction(title: "Buy", systemImage: "cart.fill") { self.showPurchase = true }
                        WalletAction(title: "Send", systemImage: "paperplane.fill") { self.sendRequest = SendRequest(templateId: self.templateId) }
                        WalletAction(title: "Receive", systemImage: "tray.and.arrow.down.fill") { self.showReceive = true }
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section("Details") {
                LabeledRow(title: "Price", value: "★ \(item.priceStars.formatted())")
                LabeledRow(title: "Availability", value: item.isLimited ? (item.remainingSupply == 0 ? "Sold out" : "\(item.remainingSupply.formatted()) of \(item.totalIssued.formatted()) left") : "Unlimited")
                LabeledRow(title: "Acquired so far", value: item.soldCount.formatted())
                LabeledRow(title: "Upgrade cost", value: "★ \(item.upgradeCostStars.formatted())")
                LabeledRow(title: "Convert value", value: "★ \(self.store.state.conversionValue(of: item).formatted())")
                Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
            }

            Section {
                TextField("Title", text: gift.title)
                TextField("SF Symbol", text: gift.symbol)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                ImagePickerButton(title: "Custom image…", fileName: gift.imageFile)
                StarsField(title: "Price", value: gift.priceStars)
                StarsField(title: "Upgrade cost", value: gift.upgradeCostStars)
                Toggle("Limited supply", isOn: gift.isLimited)
                if item.isLimited {
                    Stepper("Total supply: \(item.totalIssued.formatted())", value: gift.totalIssued, in: max(1, item.soldCount) ... 1_000_000, step: 100)
                }
                HStack {
                    Text("Color")
                    Slider(value: gift.baseHue, in: 0 ... 1)
                    Circle().fill(Color(hue: item.baseHue, saturation: 0.7, brightness: 0.85)).frame(width: 20, height: 20)
                }
            } header: {
                Text("Edit catalog item")
            }

            Section {
                Button("Remove from catalog", role: .destructive) {
                    let id = self.templateId
                    self.store.perform { s in s.catalog.removeAll { $0.id == id } }
                }
            } footer: {
                Text("Gifts already acquired from this item stay with their owners.")
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: self.$showPurchase) {
            PurchasePreviewSheet(store: self.store, templateId: self.templateId, quantity: self.quantity)
        }
        .sheet(item: self.$sendRequest) { request in
            SendGiftSheet(store: self.store, request: request)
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
    @State var sendRequest: SendRequest?
    @State var confirmConvert = false
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        let gift = self.store.giftBinding(self.giftId, in: .inventory)
        let item = gift.wrappedValue
        let isMine = item.ownerId == state.actorId
        let listing = state.listing(forGift: self.giftId)
        let owner = state.user(item.ownerId)
        let history = state.history(ofGift: self.giftId)
        return Form {
            Section {
                VStack(spacing: 10) {
                    GiftCardView(gift: item, size: 210, interactive: true)
                    if item.isUpgraded {
                        FlowChips(attributes: item.attributes)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section("Details") {
                if let owner = owner {
                    NavigationLink {
                        SandboxProfileView(store: self.store, userId: owner.id)
                    } label: {
                        HStack {
                            Text("Owner")
                            Spacer()
                            SandboxAvatar(user: owner, size: 24)
                            Text(owner.name).foregroundColor(.secondary)
                        }
                    }
                }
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
                if let owner = owner, owner.id != state.actorId {
                    NavigationLink {
                        SandboxChatView(store: self.store, userId: owner.id)
                    } label: {
                        Label("Open chat with \(owner.name)", systemImage: "bubble.left")
                    }
                }
            }

            if isMine {
                Section("Actions") {
                    Button {
                        self.sendRequest = SendRequest(ownedGiftId: self.giftId)
                    } label: {
                        Label("Send to a sandbox user…", systemImage: "paperplane.fill")
                    }
                    .disabled(listing != nil)
                    Toggle("Pinned on profile", isOn: Binding(get: { item.isPinned }, set: { v in self.store.perform { $0.setPinned(self.giftId, v) } }))
                    Toggle("Hidden from profile", isOn: Binding(get: { item.isHidden }, set: { v in self.store.perform { $0.setHidden(self.giftId, v) } }))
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
                        Label("Transfer (no message)…", systemImage: "arrow.right.circle")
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
                        Label("Move to another sandbox user…", systemImage: "arrow.right.circle")
                    }
                    .disabled(listing != nil)
                } footer: {
                    Text("Held by another sandbox user. Buy it on the Market, switch to acting as them, or move it here.")
                }
            }

            Section {
                if history.isEmpty {
                    Text("No recorded events").foregroundColor(.secondary)
                }
                ForEach(history.prefix(30)) { entry in
                    LedgerRow(entry: entry, counterparty: state.user(entry.counterpartyId))
                }
            } header: {
                Text("Gift history")
            }

            Section {
                TextField("Title", text: gift.title)
                TextField("SF Symbol", text: gift.symbol)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                ImagePickerButton(title: "Custom image…", fileName: gift.imageFile)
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
                Text("Rarity is in ‰ (10‰ = 1%). Edits apply to this copy only.")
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
                    self.notice = "Upgrade cancelled, nothing charged"
                }
                self.upgradeRun = nil
            }
        }
        .sheet(isPresented: self.$showManualUpgrade) {
            ManualUpgradeSheet(store: self.store, giftId: self.giftId) { run in
                self.showManualUpgrade = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.upgradeRun = run }
            }
        }
        .sheet(isPresented: self.$showTransfer) {
            TransferSheet(store: self.store, giftId: self.giftId)
        }
        .sheet(isPresented: self.$showList) {
            ListForSaleSheet(store: self.store, giftId: self.giftId)
        }
        .sheet(item: self.$sendRequest) { request in
            SendGiftSheet(store: self.store, request: request)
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

// MARK: - Sheet container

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
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 6) {
                            Text(self.title).font(.headline)
                            SandboxBadge()
                        }
                    }
                }
        }
    }
}

// MARK: - Purchase

struct PurchasePreviewSheet: View {
    @ObservedObject var store: PreviewStore
    let templateId: UUID
    @State var quantity: Int

    @State var outcome: String?
    @State var celebrate = false

    var body: some View {
        let state = self.store.state
        let item = state.catalog.first { $0.id == self.templateId } ?? .placeholder
        let product = item.priceStars.multipliedReportingOverflow(by: Int64(self.quantity))
        let after = product.overflow ? Int64.min : state.balance - product.partialValue
        return SheetContainer(title: "Buy gift") {
            Form {
                Section {
                    ZStack {
                        GiftCardView(gift: item, size: 170, interactive: true)
                        if self.celebrate {
                            SendCelebration()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                    LabeledRow(title: "\(state.actor.name)'s balance", value: "★ \(state.balance.formatted())")
                    LabeledRow(title: "Total", value: product.overflow ? "—" : "★ \(product.partialValue.formatted())")
                    HStack {
                        Text("After purchase")
                        Spacer()
                        Text(product.overflow ? "—" : "★ \(after.formatted())").foregroundColor(after < 0 ? .red : .secondary).monospacedDigit()
                    }
                    if item.isLimited {
                        LabeledRow(title: "Available", value: item.remainingSupply.formatted())
                    }
                }
                Section {
                    Button {
                        let quantity = self.quantity, id = self.templateId
                        switch self.store.perform({ try $0.purchase(templateId: id, quantity: quantity) }) {
                        case let .success(items):
                            self.outcome = "\(items.count)× \(item.title) added to My Gifts"
                            self.celebrate = false
                            DispatchQueue.main.async { self.celebrate = true }
                        case let .failure(error):
                            self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text(product.overflow ? "Too many" : "Buy for ★ \(product.partialValue.formatted())").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .disabled(product.overflow || after < 0)
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}

/// Burst of particles + rising star used after purchases and sends.
struct SendCelebration: View {
    @State var start = Date()

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(self.start)
            ZStack {
                ParticleBurst(t: t, lifetime: 1.3, hue: 0.12)
                Image(systemName: "star.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.yellow)
                    .offset(y: -CGFloat(min(t, 1.2)) * 90)
                    .opacity(max(0, 1 - t / 1.2))
            }
        }
        .allowsHitTesting(false)
        .onAppear { self.start = Date() }
    }
}

// MARK: - Send (catalog or owned, regular or collectible)

struct SendGiftSheet: View {
    @ObservedObject var store: PreviewStore
    let request: SendRequest

    @State var source: Source = .catalog
    @State var recipientId: UUID?
    @State var templateId: UUID?
    @State var ownedGiftId: UUID?
    @State var quantity = 1
    @State var message = ""
    @State var anonymous = false
    @State var outcome: String?
    @State var sentTo: SandboxUser?
    @State var celebrate = false
    @State var didLoad = false

    enum Source: String, CaseIterable, Identifiable {
        case catalog = "Buy & send"
        case owned = "From my gifts"
        var id: String { self.rawValue }
    }

    var body: some View {
        let state = self.store.state
        let template = state.catalog.first { $0.id == self.templateId }
        let owned = self.ownedGiftId.flatMap { state.gift($0) }.flatMap { $0.ownerId == state.actorId ? $0 : nil }
        let previewGift: SyntheticGift? = self.source == .catalog ? template : owned
        let cost = self.source == .catalog ? (template?.priceStars ?? 0) * Int64(self.quantity) : 0
        let recipients = state.otherUsers
        return SheetContainer(title: "Send gift") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("TO").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    ContactStrip(users: recipients, selection: self.$recipientId)

                    Picker("Source", selection: self.$source) {
                        ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text(self.source == .catalog ? "CHOOSE A GIFT" : "YOUR GIFTS (\(state.ownGifts.count))")
                        .font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            if self.source == .catalog {
                                ForEach(state.catalog) { gift in
                                    Button { self.templateId = gift.id } label: {
                                        GiftTile(gift: gift, size: 84)
                                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(self.templateId == gift.id ? Color.accentColor : .clear, lineWidth: 3).frame(width: 88, height: 88), alignment: .top)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                if state.ownGifts.isEmpty {
                                    Text("You have no gifts yet").foregroundColor(.secondary)
                                }
                                ForEach(state.ownGifts.filter { state.listing(forGift: $0.id) == nil }) { gift in
                                    Button { self.ownedGiftId = gift.id } label: {
                                        GiftTile(gift: gift, size: 84)
                                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(self.ownedGiftId == gift.id ? Color.accentColor : .clear, lineWidth: 3).frame(width: 88, height: 88), alignment: .top)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if self.source == .catalog {
                        Stepper("Quantity: \(self.quantity)", value: self.$quantity, in: 1 ... PreviewState.maxQuantity)
                    }
                    TextField("Add a message (optional)", text: self.$message)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Send anonymously", isOn: self.$anonymous)

                    if let gift = previewGift {
                        VStack(spacing: 8) {
                            ZStack {
                                GiftCardView(gift: gift, size: 150, interactive: true)
                                if self.celebrate {
                                    SendCelebration()
                                }
                            }
                            if self.source == .catalog {
                                Text("Total ★ \(cost.formatted()) · \(state.actor.name)'s balance after ★ \((state.balance - cost).formatted())")
                                    .font(.footnote).foregroundColor(.secondary)
                            } else {
                                Text(gift.isUpgraded ? "Collectible #\(gift.serialNumber ?? 0) · free to send" : "Regular gift · free to send")
                                    .font(.footnote).foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Button {
                        self.send(state: state)
                    } label: {
                        Text(self.source == .catalog ? "Send for ★ \(cost.formatted())" : "Send gift")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(self.recipientId == nil || previewGift == nil)

                    if let user = self.sentTo {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                            Text("Sent to \(user.name). It's already in their sandbox profile and chat.").font(.footnote)
                        }
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.red)
                    }
                }
                .padding()
            }
        }
        .onAppear {
            guard !self.didLoad else { return }
            self.didLoad = true
            self.recipientId = self.request.recipientId ?? state.otherUsers.first?.id
            self.templateId = self.request.templateId ?? state.catalog.first?.id
            if let owned = self.request.ownedGiftId {
                self.ownedGiftId = owned
                self.source = .owned
            }
        }
    }

    func send(state: PreviewState) {
        guard let recipient = self.recipientId else { return }
        let text = self.message, anonymous = self.anonymous, quantity = self.quantity
        let result: String?
        switch self.source {
        case .catalog:
            guard let template = self.templateId else { return }
            result = self.store.run { try $0.sendGift(templateId: template, to: recipient, message: text, anonymous: anonymous, quantity: quantity) }
        case .owned:
            guard let gift = self.ownedGiftId else { return }
            result = self.store.run { try $0.sendOwnedGift(giftId: gift, to: recipient, message: text, anonymous: anonymous) }
        }
        if let error = result {
            self.outcome = error
            self.sentTo = nil
        } else {
            self.outcome = nil
            self.sentTo = state.user(recipient)
            self.message = ""
            if self.source == .owned { self.ownedGiftId = nil }
            self.celebrate = false
            DispatchQueue.main.async { self.celebrate = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

// MARK: - Receive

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
        return SheetContainer(title: "Receive gift") {
            Form {
                Section("From") {
                    ContactStrip(users: state.otherUsers, selection: self.$senderId)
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
                        case let .success(items): self.outcome = "\(items.count)× added to \(state.actor.name)'s gifts"
                        case let .failure(error): self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Receive (synthetic)").frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.secondary)
                    }
                } footer: {
                    Text("Free for the receiver; counts against the item's supply.")
                }
            }
        }
    }
}

// MARK: - Transfer, listing, manual upgrade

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
        return SheetContainer(title: "Transfer gift") {
            Form {
                Section {
                    HStack {
                        Spacer()
                        GiftCardView(gift: gift, size: 120)
                        Spacer()
                    }
                    LabeledRow(title: "From", value: state.user(gift.ownerId)?.name ?? "—")
                    ContactStrip(users: state.users.filter { $0.id != gift.ownerId }, selection: self.$recipientId)
                    TextField("Message (optional)", text: self.$message)
                }
                Section {
                    Button {
                        guard let recipient = self.recipientId else {
                            self.outcome = "Choose a recipient"
                            return
                        }
                        let text = self.message, id = self.giftId
                        if let error = self.store.run({ try $0.transfer(giftId: id, to: recipient, message: text) }) {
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
        return SheetContainer(title: "List on market") {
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
                        let price = self.price, id = self.giftId
                        if let error = self.store.run({ try $0.list(giftId: id, price: price) }) {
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

    func chosen(_ state: PreviewState) -> [GiftAttribute] {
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
                    GiftCardView(gift: preview, size: 180, interactive: true)
                        .frame(maxWidth: .infinity)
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
                    Button("Randomize") {
                        for kind in GiftAttributeKind.allCases {
                            self.selection[kind] = AttributeRoller.roll(state.pools.filter { $0.kind == kind })?.id
                        }
                    }
                } footer: {
                    Text("The card updates as you pick. Nothing is charged until you apply after the animation.")
                }
                Section {
                    Button {
                        let id = self.giftId
                        switch self.store.perform({ try $0.planUpgrade(giftId: id, attributes: picks) }) {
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

// MARK: - Create gift

struct CreateGiftSheet: View {
    @ObservedObject var store: PreviewStore
    @Environment(\.dismiss) var dismiss

    @State var title = "My Gift"
    @State var symbol = "gift.fill"
    @State var imageFile: String?
    @State var hue = 0.6
    @State var price: Int64 = 500
    @State var upgradeCost: Int64 = 50
    @State var limited = true
    @State var supply = 1_000
    @State var collectible = false
    @State var selection: [GiftAttributeKind: UUID] = [:]
    @State var addToMyGifts = true
    @State var outcome: String?

    var draft: SyntheticGift {
        var gift = SyntheticGift.template(self.title, symbol: self.symbol, price: self.price, upgrade: self.upgradeCost, issued: self.limited ? self.supply : 0, hue: self.hue, limited: self.limited)
        gift.imageFile = self.imageFile
        return gift
    }

    func attributes(_ state: PreviewState) -> [GiftAttribute] {
        return GiftAttributeKind.allCases.compactMap { kind in
            self.selection[kind].flatMap { id in state.pools.first { $0.id == id } }
        }
    }

    var body: some View {
        let state = self.store.state
        var preview = self.draft
        let picks = self.attributes(state)
        if self.collectible && !picks.isEmpty {
            preview.isUpgraded = true
            preview.serialNumber = 1
            preview.attributes = picks
        }
        return SheetContainer(title: "Create gift") {
            Form {
                Section {
                    GiftCardView(gift: preview, size: 180, interactive: true)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section("Look") {
                    TextField("Name", text: self.$title)
                    TextField("SF Symbol (used without an image)", text: self.$symbol)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    ImagePickerButton(title: "Choose image…", fileName: self.$imageFile)
                    HStack {
                        Text("Color")
                        Slider(value: self.$hue, in: 0 ... 1)
                        Circle().fill(Color(hue: self.hue, saturation: 0.7, brightness: 0.85)).frame(width: 22, height: 22)
                    }
                }
                Section("Price and supply") {
                    StarsField(title: "Price", value: self.$price)
                    StarsField(title: "Upgrade cost", value: self.$upgradeCost)
                    Toggle("Limited supply", isOn: self.$limited)
                    if self.limited {
                        Stepper("Supply: \(self.supply.formatted())", value: self.$supply, in: 1 ... 1_000_000, step: 100)
                    }
                }
                Section {
                    Toggle("Collectible preview", isOn: self.$collectible)
                    if self.collectible {
                        ForEach(GiftAttributeKind.allCases) { kind in
                            Picker(kind.title, selection: Binding(get: { self.selection[kind] }, set: { self.selection[kind] = $0 })) {
                                Text("Choose…").tag(UUID?.none)
                                ForEach(state.pools.filter { $0.kind == kind }) { option in
                                    Text("\(option.name) · \(option.rarityLabel)").tag(UUID?.some(option.id))
                                }
                            }
                        }
                        Text("Add your own models (with images), backdrops and symbols in Settings → Collectible attributes.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                } header: {
                    Text("Collectible")
                } footer: {
                    Text("Catalog items are always created as regular gifts. With \"Add a copy to my gifts\", the copy gets the chosen attributes and serial #1.")
                }
                Section {
                    Toggle("Add a copy to \(state.actor.name)'s gifts", isOn: self.$addToMyGifts)
                    Button {
                        self.create(picks: picks)
                    } label: {
                        Text("Create").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    if let outcome = self.outcome {
                        Text(outcome).font(.footnote).foregroundColor(.red)
                    }
                }
            }
        }
    }

    func create(picks: [GiftAttribute]) {
        let draft = self.draft, add = self.addToMyGifts
        let attributes: [GiftAttribute]? = self.collectible && picks.count == GiftAttributeKind.allCases.count ? picks : nil
        if self.collectible && attributes == nil && add {
            self.outcome = "Pick a model, backdrop and symbol for the collectible copy"
            return
        }
        let result = self.store.perform { s -> Void in
            let item = s.createCatalogItem(draft)
            if add {
                try s.mintCopy(templateId: item.id, attributes: attributes)
            }
        }
        switch result {
        case .success:
            self.dismiss()
        case let .failure(error):
            self.outcome = error.localizedDescription
        }
    }
}
