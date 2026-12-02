import UIKit
import SwiftUI

// MARK: - Market

enum MarketScope: String, CaseIterable, Identifiable {
    case forSale = "For sale"
    case mine = "My listings"

    var id: String { self.rawValue }
}

enum MarketSort: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case priceAscending = "Price ↑"
    case priceDescending = "Price ↓"
    case rarity = "Rarest first"
    case serial = "Lowest #"

    var id: String { self.rawValue }
}

struct MarketRow: Identifiable {
    let listing: MarketListing
    let gift: SyntheticGift

    var id: UUID { self.listing.id }
}

func marketRows(_ state: PreviewState, scope: MarketScope, filter: MarketFilter, sort: MarketSort, search: String) -> [MarketRow] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var rows: [MarketRow] = state.listings.compactMap { listing -> MarketRow? in
        guard let gift = state.gift(listing.giftId) else { return nil }
        let mine = listing.sellerId == state.actorId
        if (scope == .mine) != mine { return nil }
        if !filter.matches(gift: gift, price: listing.price) { return nil }
        if !query.isEmpty {
            let haystack = ([gift.title, "#\(gift.serialNumber ?? 0)"] + gift.attributes.map(\.name)).joined(separator: " ").lowercased()
            if !haystack.contains(query) { return nil }
        }
        return MarketRow(listing: listing, gift: gift)
    }
    switch sort {
    case .newest: rows.sort { $0.listing.listedAt > $1.listing.listedAt }
    case .priceAscending: rows.sort { $0.listing.price < $1.listing.price }
    case .priceDescending: rows.sort { $0.listing.price > $1.listing.price }
    case .rarity: rows.sort { ($0.gift.rarityPermille ?? Int.max) < ($1.gift.rarityPermille ?? Int.max) }
    case .serial: rows.sort { ($0.gift.serialNumber ?? Int.max) < ($1.gift.serialNumber ?? Int.max) }
    }
    return rows
}

struct MarketTab: View {
    @ObservedObject var store: PreviewStore

    @State var scope: MarketScope = .forSale
    @State var sort: MarketSort = .newest
    @State var filter = MarketFilter()
    @State var search = ""
    @State var buying: MarketRow?
    @State var repricing: MarketListing?
    @State var showFilters = false
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        let rows = marketRows(state, scope: self.scope, filter: self.filter, sort: self.sort, search: self.search)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Scope", selection: self.$scope) {
                    ForEach(MarketScope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PillButton(title: self.filter.isActive ? "Filters •" : "Filters", systemImage: "slider.horizontal.3") { self.showFilters = true }
                        Menu {
                            Picker("Sort", selection: self.$sort) {
                                ForEach(MarketSort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label(self.sort.rawValue, systemImage: "arrow.up.arrow.down")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        }
                        PillButton(title: "Generate listings", systemImage: "sparkles") {
                            self.notice = self.store.run { try $0.generateListings(count: 6) } ?? "Added listings from sandbox users"
                        }
                        if self.filter.isActive {
                            PillButton(title: "Clear filters", systemImage: "xmark.circle") { self.filter = MarketFilter() }
                        }
                    }
                }

                Text("\(rows.count) listing(s) · fee \(state.config.marketFeePercent)% · sellers and buyers are sandbox users")
                    .font(.caption).foregroundColor(.secondary)

                if rows.isEmpty {
                    Text(self.scope == .forSale
                         ? "No listings match — tap Generate listings, or clear filters"
                         : "List an upgraded collectible from a gift's page → List on sandbox market")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(rows) { row in
                        MarketCard(store: self.store, row: row) {
                            if row.listing.sellerId == state.actorId {
                                self.repricing = row.listing
                            } else {
                                self.buying = row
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
        .searchable(text: self.$search, prompt: "Search listings")
        .sheet(item: self.$buying) { row in
            BuyListingSheet(store: self.store, listingId: row.listing.id)
        }
        .sheet(item: self.$repricing) { listing in
            ManageListingSheet(store: self.store, listing: listing)
        }
        .sheet(isPresented: self.$showFilters) {
            MarketFilterSheet(store: self.store, filter: self.$filter)
        }
        .sandboxNotice(self.$notice)
    }
}

struct MarketCard: View {
    @ObservedObject var store: PreviewStore
    let row: MarketRow
    let action: () -> Void

    var body: some View {
        let state = self.store.state
        let seller = state.user(self.row.listing.sellerId)
        let isMine = self.row.listing.sellerId == state.actorId
        VStack(spacing: 8) {
            NavigationLink {
                OwnedGiftView(store: self.store, giftId: self.row.gift.id)
            } label: {
                GiftCardView(gift: self.row.gift, size: 140)
            }
            .buttonStyle(.plain)
            Text("\(self.row.gift.title) #\(self.row.gift.serialNumber ?? 0)")
                .font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(self.row.gift.attributes.map(\.name).joined(separator: " · "))
                .font(.caption2).foregroundColor(.secondary).lineLimit(1)
            if let seller = seller {
                NavigationLink {
                    SandboxProfileView(store: self.store, userId: seller.id)
                } label: {
                    HStack(spacing: 4) {
                        SandboxAvatar(user: seller, size: 16)
                        Text(isMine ? "Your listing" : seller.name).font(.caption2).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
            Button(action: self.action) {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill").foregroundColor(.yellow)
                    Text(self.row.listing.price.formatted()).monospacedDigit()
                    if isMine {
                        Image(systemName: "ellipsis")
                    }
                }
                .font(.footnote.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Capsule().fill(isMine ? Color.secondary.opacity(0.18) : Color.accentColor))
                .foregroundColor(isMine ? .primary : .white)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

struct MarketFilterSheet: View {
    @ObservedObject var store: PreviewStore
    @Binding var filter: MarketFilter
    @Environment(\.dismiss) var dismiss

    func names(_ kind: GiftAttributeKind) -> [String] {
        return Array(Set(self.store.state.pools.filter { $0.kind == kind }.map(\.name))).sorted()
    }

    func optionalText(_ value: Binding<Int?>) -> Binding<String> {
        return Binding(get: { value.wrappedValue.map(String.init) ?? "" }, set: { value.wrappedValue = Int($0) })
    }

    func optionalStars(_ value: Binding<Int64?>) -> Binding<String> {
        return Binding(get: { value.wrappedValue.map { String($0) } ?? "" }, set: { value.wrappedValue = Int64($0) })
    }

    var body: some View {
        let titles = Array(Set(self.store.state.catalog.map(\.title))).sorted()
        return NavigationView {
            Form {
                Section("Gift") {
                    Picker("Gift type", selection: self.$filter.giftTitle) {
                        Text("Any").tag(String?.none)
                        ForEach(titles, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                }
                Section("Attributes") {
                    Picker("Model", selection: self.$filter.model) {
                        Text("Any").tag(String?.none)
                        ForEach(self.names(.model), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Backdrop", selection: self.$filter.backdrop) {
                        Text("Any").tag(String?.none)
                        ForEach(self.names(.backdrop), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Symbol", selection: self.$filter.symbol) {
                        Text("Any").tag(String?.none)
                        ForEach(self.names(.pattern), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Rarity", selection: self.$filter.maxRarityPermille) {
                        Text("Any").tag(Int?.none)
                        Text("≤ 0.5%").tag(Int?.some(5))
                        Text("≤ 2%").tag(Int?.some(20))
                        Text("≤ 5%").tag(Int?.some(50))
                        Text("≤ 10%").tag(Int?.some(100))
                        Text("≤ 20%").tag(Int?.some(200))
                    }
                }
                Section("Serial number") {
                    TextField("From #", text: self.optionalText(self.$filter.serialMin)).keyboardType(.numberPad)
                    TextField("To #", text: self.optionalText(self.$filter.serialMax)).keyboardType(.numberPad)
                }
                Section("Price (★)") {
                    TextField("Min", text: self.optionalStars(self.$filter.priceMin)).keyboardType(.numberPad)
                    TextField("Max", text: self.optionalStars(self.$filter.priceMax)).keyboardType(.numberPad)
                }
                Section {
                    Button("Clear all filters", role: .destructive) { self.filter = MarketFilter() }
                }
            }
            .navigationTitle("Market filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { self.dismiss() }
                }
            }
        }
    }
}

struct BuyListingSheet: View {
    @ObservedObject var store: PreviewStore
    let listingId: UUID

    @State var recipientId: UUID?
    @State var message = ""
    @State var anonymous = false
    @State var outcome: String?
    @State var done = false
    @State var celebrate = false
    @State var didLoad = false

    var body: some View {
        let state = self.store.state
        let listing = state.listings.first { $0.id == self.listingId }
        let gift = listing.flatMap { state.gift($0.giftId) }
        let candidates = state.users.filter { $0.id != listing?.sellerId }
        let forSelf = self.recipientId == nil || self.recipientId == state.actorId
        return SheetContainer(title: "Buy collectible") {
            Form {
                if let gift = gift, let listing = listing {
                    Section {
                        ZStack {
                            GiftCardView(gift: gift, size: 180, interactive: true)
                            if self.celebrate {
                                SendCelebration()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        FlowChips(attributes: gift.attributes)
                            .listRowBackground(Color.clear)
                    }
                    Section("Deliver to") {
                        ContactStrip(users: candidates, selection: self.$recipientId)
                        if !forSelf {
                            TextField("Message (optional)", text: self.$message)
                            Toggle("Send anonymously", isOn: self.$anonymous)
                        }
                    }
                    Section {
                        LabeledRow(title: "Seller", value: state.user(listing.sellerId)?.name ?? "—")
                        LabeledRow(title: "Price", value: "★ \(listing.price.formatted())")
                        LabeledRow(title: "\(state.actor.name)'s balance after", value: "★ \((state.balance - listing.price).formatted())")
                        Button {
                            let recipient = forSelf ? nil : self.recipientId, text = self.message, anonymous = self.anonymous, id = self.listingId
                            if let error = self.store.run({ try $0.buy(listingId: id, for: recipient, message: text, anonymous: anonymous) }) {
                                self.outcome = error
                            } else {
                                self.outcome = nil
                                self.done = true
                                self.celebrate = true
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                            }
                        } label: {
                            Text(forSelf ? "Buy for ★ \(listing.price.formatted())" : "Buy & send for ★ \(listing.price.formatted())")
                                .fontWeight(.semibold).frame(maxWidth: .infinity)
                        }
                        .disabled(state.balance < listing.price)
                    }
                } else if self.done {
                    Section {
                        Label("Bought — delivered to \(state.user(self.recipientId)?.name ?? state.actor.name)", systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                } else {
                    Text("This listing is no longer available").foregroundColor(.secondary)
                }
                if let outcome = self.outcome {
                    Text(outcome).font(.footnote).foregroundColor(.red)
                }
            }
        }
        .onAppear {
            guard !self.didLoad else { return }
            self.didLoad = true
            self.recipientId = state.actorId
        }
    }
}

struct ManageListingSheet: View {
    @ObservedObject var store: PreviewStore
    let listing: MarketListing

    @State var price: Int64 = 0
    @State var buyerId: UUID?
    @State var outcome: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let state = self.store.state
        let gift = state.gift(self.listing.giftId) ?? .placeholder
        return SheetContainer(title: "Your listing") {
            Form {
                Section {
                    GiftCardView(gift: gift, size: 140)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section("Price") {
                    StarsField(title: "New price", value: self.$price)
                    LabeledRow(title: "You receive", value: "★ \(state.saleProceeds(price: self.price).formatted())")
                    Button("Save price") {
                        let price = self.price, id = self.listing.id
                        self.outcome = self.store.run { try $0.updateListingPrice(listingId: id, price: price) } ?? "Price updated"
                    }
                }
                Section {
                    ContactStrip(users: state.otherUsers, selection: self.$buyerId)
                    Button("Simulate sale to this buyer") {
                        guard let buyer = self.buyerId else {
                            self.outcome = "Choose a buyer"
                            return
                        }
                        let id = self.listing.id
                        switch self.store.perform({ try $0.simulateSale(listingId: id, buyerId: buyer) }) {
                        case let .success(proceeds):
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            self.outcome = "Sold — received ★ \(proceeds.formatted())"
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.dismiss() }
                        case let .failure(error):
                            self.outcome = error.localizedDescription
                        }
                    }
                } header: {
                    Text("Sell")
                }
                Section {
                    Button("Delist", role: .destructive) {
                        let id = self.listing.id
                        if let error = self.store.run({ try $0.delist(listingId: id) }) {
                            self.outcome = error
                        } else {
                            self.dismiss()
                        }
                    }
                }
                if let outcome = self.outcome {
                    Text(outcome).font(.footnote).foregroundColor(.secondary)
                }
            }
        }
        .onAppear {
            self.price = self.listing.price
            if self.buyerId == nil { self.buyerId = state.otherUsers.first?.id }
        }
    }
}

// MARK: - Profiles

struct ProfilesTab: View {
    @ObservedObject var store: PreviewStore

    @State var newName = ""
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        return List {
            Section {
                ForEach(state.users) { user in
                    NavigationLink {
                        SandboxProfileView(store: self.store, userId: user.id)
                    } label: {
                        HStack(spacing: 12) {
                            SandboxAvatar(user: user, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(user.name).font(.body.weight(.semibold))
                                    if user.id == state.actorId {
                                        Text("acting").font(.caption2.weight(.bold)).foregroundColor(.orange)
                                    }
                                }
                                Text("\(user.username.map { "@\($0) · " } ?? "")\(state.gifts(of: user.id).count) gift(s) · ★ \(compactStars(state.balance(of: user.id)))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            self.notice = self.store.run { try $0.switchActor(to: user.id) }
                        } label: {
                            Label("Act as", systemImage: "person.crop.circle.badge.checkmark")
                        }
                        .tint(.orange)
                    }
                    .deleteDisabled(user.isSelf || user.id == state.actorId)
                }
                .onDelete { offsets in
                    let ids = offsets.map { state.users[$0].id }
                    for id in ids {
                        if let error = self.store.run({ try $0.removeUser(id) }) { self.notice = error }
                    }
                }
            } footer: {
                Text("Fictional local users. Swipe right to act as one; swipe left to delete.")
            }
            Section("Add sandbox user") {
                HStack {
                    TextField("Name", text: self.$newName)
                    Button("Add") {
                        let name = self.newName
                        self.store.perform { $0.addUser(name: name) }
                        self.newName = ""
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .listStyle(.insetGrouped)
        .sandboxNotice(self.$notice)
    }
}

struct SandboxProfileView: View {
    @ObservedObject var store: PreviewStore
    let userId: UUID

    @State var section: ProfileSection = .gifts
    @State var sendRequest: SendRequest?
    @State var showReceive = false
    @State var showHidden = false
    @State var showEditor = false
    @State var notice: String?

    enum ProfileSection: String, CaseIterable, Identifiable {
        case gifts = "Gifts"
        case collectibles = "Collectibles"
        case history = "History"
        var id: String { self.rawValue }
    }

    var body: some View {
        let state = self.store.state
        let user = state.user(self.userId) ?? SandboxUser(id: self.userId, name: "Removed", hue: 0)
        let isActor = user.id == state.actorId
        let all = state.gifts(of: self.userId)
            .filter { self.showHidden || !$0.isHidden }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.acquiredAt > rhs.acquiredAt
            }
        let shown = self.section == .collectibles ? all.filter { $0.isUpgraded } : all
        let pinned = all.filter { $0.isPinned }
        let history = state.history(of: self.userId)
        return ScrollView {
            VStack(spacing: 16) {
                ZStack(alignment: .bottom) {
                    LinearGradient(
                        colors: [Color(hue: user.hue, saturation: 0.45, brightness: 0.9), Color(hue: user.hue, saturation: 0.6, brightness: 0.55)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    .frame(height: 150)
                    .overlay(alignment: .topTrailing) {
                        SandboxBadge(text: "SANDBOX PROFILE").padding(10)
                    }
                    SandboxAvatar(user: user, size: 100)
                        .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 4))
                        .offset(y: 50)
                }
                .padding(.bottom, 50)

                VStack(spacing: 4) {
                    Text(user.name).font(.title2.weight(.bold))
                    if let username = user.username {
                        Text("@\(username)").font(.subheadline).foregroundColor(.accentColor)
                    }
                    if let bio = user.bio {
                        Text(bio).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    }
                    Text("\(all.count) gift(s) · \(all.filter { $0.isUpgraded }.count) collectible(s) · ★ \(state.balance(of: user.id).formatted())")
                        .font(.caption).foregroundColor(.secondary).padding(.top, 2)
                }

                HStack(spacing: 10) {
                    if !isActor {
                        NavigationLink {
                            SandboxChatView(store: self.store, userId: self.userId)
                        } label: {
                            ProfileActionLabel(title: "Chat", systemImage: "bubble.left.fill")
                        }
                        .buttonStyle(.plain)
                        Button { self.sendRequest = SendRequest(recipientId: self.userId) } label: { ProfileActionLabel(title: "Send gift", systemImage: "gift.fill") }
                            .buttonStyle(.plain)
                        Button {
                            self.notice = self.store.run { try $0.switchActor(to: self.userId) } ?? "Now acting as \(user.name)"
                        } label: { ProfileActionLabel(title: "Act as", systemImage: "person.crop.circle.badge.checkmark") }
                            .buttonStyle(.plain)
                    } else {
                        Button { self.showReceive = true } label: { ProfileActionLabel(title: "Receive", systemImage: "tray.and.arrow.down.fill") }
                            .buttonStyle(.plain)
                        Button { self.sendRequest = SendRequest() } label: { ProfileActionLabel(title: "Send", systemImage: "paperplane.fill") }
                            .buttonStyle(.plain)
                    }
                    Button { self.showEditor = true } label: { ProfileActionLabel(title: "Edit", systemImage: "pencil") }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal)

                if !pinned.isEmpty && self.section != .history {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PINNED").font(.caption.weight(.semibold)).foregroundColor(.secondary).padding(.horizontal)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(pinned) { gift in
                                    NavigationLink {
                                        OwnedGiftView(store: self.store, giftId: gift.id)
                                    } label: {
                                        GiftCardView(gift: gift, size: 120)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }

                Picker("Section", selection: self.$section) {
                    ForEach(ProfileSection.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if self.section == .history {
                    LazyVStack(spacing: 10) {
                        if history.isEmpty {
                            Text("No history yet").foregroundColor(.secondary).padding()
                        }
                        ForEach(history.prefix(100)) { entry in
                            LedgerRow(entry: entry, counterparty: state.user(entry.counterpartyId))
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
                        }
                    }
                    .padding(.horizontal)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        if isActor {
                            Toggle("Show hidden gifts", isOn: self.$showHidden).font(.footnote)
                        }
                        if shown.isEmpty {
                            Text("No gifts yet").foregroundColor(.secondary).frame(maxWidth: .infinity).padding()
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 12) {
                            ForEach(shown) { gift in
                                NavigationLink {
                                    OwnedGiftView(store: self.store, giftId: gift.id)
                                } label: {
                                    GiftTile(
                                        gift: gift,
                                        size: 100,
                                        caption: gift.isAnonymous ? "anonymous" : state.user(gift.senderId).map { "from \($0.name)" }
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal)
                }

                PreviewBanner().padding(.vertical, 24)
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(user.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: self.$sendRequest) { request in
            SendGiftSheet(store: self.store, request: request)
        }
        .sheet(isPresented: self.$showReceive) {
            ReceiveGiftSheet(store: self.store, senderId: nil, templateId: nil)
        }
        .sheet(isPresented: self.$showEditor) {
            ProfileEditorSheet(store: self.store, user: user)
        }
        .sandboxNotice(self.$notice)
    }
}

struct ProfileActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: self.systemImage).font(.system(size: 18, weight: .semibold)).foregroundColor(.accentColor)
            Text(self.title).font(.caption.weight(.medium)).foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

struct ProfileEditorSheet: View {
    @ObservedObject var store: PreviewStore
    let user: SandboxUser

    @State var name = ""
    @State var username = ""
    @State var bio = ""
    @State var avatarFile: String?
    @State var hue = 0.5
    @State var didLoad = false
    @Environment(\.dismiss) var dismiss

    var body: some View {
        var preview = self.user
        preview.name = self.name.isEmpty ? self.user.name : self.name
        preview.avatarFile = self.avatarFile
        preview.hue = self.hue
        return SheetContainer(title: "Edit sandbox profile") {
            Form {
                Section {
                    SandboxAvatar(user: preview, size: 96)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section("Profile") {
                    TextField("Name", text: self.$name)
                    HStack {
                        Text("@").foregroundColor(.secondary)
                        TextField("username", text: self.$username)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                    TextField("Description", text: self.$bio)
                }
                Section("Avatar") {
                    ImagePickerButton(title: "Choose photo…", fileName: self.$avatarFile)
                    HStack {
                        Text("Color")
                        Slider(value: self.$hue, in: 0 ... 1)
                    }
                }
                Section {
                    Button {
                        let id = self.user.id, name = self.name, username = self.username, bio = self.bio, avatar = self.avatarFile, hue = self.hue
                        self.store.perform { $0.updateProfile(id, name: name, username: username, bio: bio, avatarFile: avatar, hue: hue) }
                        self.dismiss()
                    } label: {
                        Text("Save").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("Sandbox profiles are fictional, stored only on this device, and always shown with SANDBOX markings.")
                }
            }
        }
        .onAppear {
            guard !self.didLoad else { return }
            self.didLoad = true
            self.name = self.user.name
            self.username = self.user.username ?? ""
            self.bio = self.user.bio ?? ""
            self.avatarFile = self.user.avatarFile
            self.hue = self.user.hue
        }
    }
}

// MARK: - Chats

struct ChatSummary: Identifiable {
    let user: SandboxUser
    let last: SandboxMessage?

    var id: UUID { self.user.id }
}

struct ChatsTab: View {
    @ObservedObject var store: PreviewStore

    var body: some View {
        let state = self.store.state
        let conversations: [ChatSummary] = state.otherUsers.map { user in
            ChatSummary(user: user, last: state.messages.last { $0.involves(state.actorId, user.id) })
        }
        .sorted { ($0.last?.date ?? .distantPast) > ($1.last?.date ?? .distantPast) }
        return List {
            Section {
                ForEach(conversations) { summary in
                    let user = summary.user
                    let last = summary.last
                    NavigationLink {
                        SandboxChatView(store: self.store, userId: user.id)
                    } label: {
                        HStack(spacing: 12) {
                            SandboxAvatar(user: user, size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(user.name).font(.body.weight(.semibold))
                                    Spacer()
                                    if let last = last {
                                        Text(last.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundColor(.secondary)
                                    }
                                }
                                Text(last.map { message in
                                    let who = message.fromId == state.actorId ? "You: " : ""
                                    return "\(who)🎁 \(message.gift.title)\(message.text.map { " — \($0)" } ?? "")"
                                } ?? "No gift events yet")
                                .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            } header: {
                Text("Sandbox chats of \(state.actor.name)")
            } footer: {
                Text("Local gift events only. Nothing here is sent or comes from Telegram.")
            }
        }
        .listStyle(.insetGrouped)
    }
}

struct SandboxChatView: View {
    @ObservedObject var store: PreviewStore
    let userId: UUID

    @State var sendRequest: SendRequest?
    @State var showReceive = false

    var body: some View {
        let state = self.store.state
        let user = state.user(self.userId) ?? SandboxUser(id: self.userId, name: "Removed", hue: 0)
        let messages = state.messages.filter { $0.involves(state.actorId, self.userId) }.sorted { $0.date < $1.date }
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    Text("Sandbox chat between \(state.actor.name) and \(user.name) · local only, never sent")
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.orange.opacity(0.9)))
                        .padding(.top, 8)
                    if messages.isEmpty {
                        Text("No gift events yet").font(.footnote).foregroundColor(.secondary).padding(.top, 40)
                    }
                    ForEach(messages) { message in
                        SandboxGiftBubble(store: self.store, message: message, isOutgoing: message.fromId == state.actorId)
                            .id(message.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .onAppear {
                if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: messages.count) { _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button { self.sendRequest = SendRequest(recipientId: self.userId) } label: { Label("Send gift", systemImage: "gift") }
                    .buttonStyle(.borderedProminent)
                Button { self.showReceive = true } label: { Label("Receive gift", systemImage: "tray.and.arrow.down") }
                    .buttonStyle(.bordered)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavigationLink {
                    SandboxProfileView(store: self.store, userId: self.userId)
                } label: {
                    HStack(spacing: 6) {
                        SandboxAvatar(user: user, size: 28)
                        Text(user.name).font(.headline).foregroundColor(.primary)
                        SandboxBadge()
                    }
                }
            }
        }
        .sheet(item: self.$sendRequest) { request in
            SendGiftSheet(store: self.store, request: request)
        }
        .sheet(isPresented: self.$showReceive) {
            ReceiveGiftSheet(store: self.store, senderId: self.userId, templateId: nil)
        }
    }
}

struct SandboxGiftBubble: View {
    @ObservedObject var store: PreviewStore
    let message: SandboxMessage
    let isOutgoing: Bool

    var caption: String {
        switch self.message.kind {
        case .gift:
            if self.message.isAnonymous { return self.isOutgoing ? "You sent an anonymous gift" : "Anonymous gift" }
            return self.isOutgoing ? "You sent a gift" : "Gift received"
        case .transfer:
            return self.isOutgoing ? "Transferred" : "Transferred to you"
        case .marketSale:
            return self.isOutgoing ? "Sold on the sandbox market" : "Bought on the sandbox market"
        case .upgrade:
            return "Upgraded"
        }
    }

    var body: some View {
        let exists = self.store.state.gift(self.message.gift.id) != nil
        HStack {
            if self.isOutgoing { Spacer(minLength: 50) }
            VStack(spacing: 8) {
                if exists {
                    NavigationLink {
                        OwnedGiftView(store: self.store, giftId: self.message.gift.id)
                    } label: {
                        GiftCardView(gift: self.message.gift, size: 160)
                    }
                    .buttonStyle(.plain)
                } else {
                    GiftCardView(gift: self.message.gift, size: 160)
                }
                Text(self.caption).font(.subheadline.weight(.semibold))
                if let stars = self.message.stars {
                    StarsLabel(value: stars, font: .caption)
                }
                if let text = self.message.text {
                    Text(text).font(.callout).multilineTextAlignment(.center)
                }
                HStack(spacing: 4) {
                    Text("SANDBOX").font(.system(size: 9, weight: .heavy)).foregroundColor(.orange)
                    Text(self.message.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundColor(.secondary)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(self.isOutgoing ? Color.accentColor.opacity(0.18) : Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            if !self.isOutgoing { Spacer(minLength: 50) }
        }
    }
}
