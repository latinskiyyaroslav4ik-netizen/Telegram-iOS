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

    var id: String { self.rawValue }
}

struct MarketRow: Identifiable {
    let listing: MarketListing
    let gift: SyntheticGift

    var id: UUID { self.listing.id }
}

struct MarketTab: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var scope: MarketScope = .forSale
    @State var sort: MarketSort = .newest
    @State var search = ""
    @State var pendingBuy: MarketListing?
    @State var repricing: MarketListing?
    @State var notice: String?

    private var rows: [MarketRow] {
        let state = self.store.state
        let query = self.search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var rows: [MarketRow] = state.listings.compactMap { listing -> MarketRow? in
            guard let gift = state.gift(listing.giftId) else { return nil }
            let mine = listing.sellerId == SandboxUser.selfId
            if (self.scope == .mine) != mine { return nil }
            if !query.isEmpty {
                let haystack = ([gift.title, "#\(gift.serialNumber ?? 0)"] + gift.attributes.map(\.name)).joined(separator: " ").lowercased()
                if !haystack.contains(query) { return nil }
            }
            return MarketRow(listing: listing, gift: gift)
        }
        switch self.sort {
        case .newest: rows.sort { $0.listing.listedAt > $1.listing.listedAt }
        case .priceAscending: rows.sort { $0.listing.price < $1.listing.price }
        case .priceDescending: rows.sort { $0.listing.price > $1.listing.price }
        case .rarity: rows.sort { ($0.gift.rarityPermille ?? Int.max) < ($1.gift.rarityPermille ?? Int.max) }
        }
        return rows
    }

    var body: some View {
        let state = self.store.state
        NavigationView {
            List {
                Section {
                    Picker("Scope", selection: self.$scope) {
                        ForEach(MarketScope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    if self.rows.isEmpty {
                        Text(self.scope == .forSale
                             ? "No listings — tap ••• → Generate listings"
                             : "List an upgraded collectible from My Gifts → gift → List on sandbox market")
                            .foregroundColor(.secondary)
                    }
                    ForEach(self.rows) { row in
                        let listing = row.listing
                        let gift = row.gift
                        HStack(spacing: 12) {
                            NavigationLink {
                                OwnedGiftView(store: self.store, giftId: gift.id)
                            } label: {
                                HStack(spacing: 12) {
                                    GiftCardView(gift: gift, size: 52)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(gift.title) #\(gift.serialNumber ?? 0)").font(.body.weight(.semibold))
                                        Text(gift.attributes.map(\.name).joined(separator: " · ")).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                        Text("Seller: \(state.user(listing.sellerId)?.name ?? "?")").font(.caption2).foregroundColor(.secondary)
                                    }
                                }
                            }
                            Spacer(minLength: 4)
                            if listing.sellerId == SandboxUser.selfId {
                                Menu {
                                    Section("Simulate a buyer") {
                                        ForEach(state.users.filter { !$0.isSelf }) { buyer in
                                            Button("Sell to \(buyer.name)") {
                                                switch self.store.perform({ try $0.simulateSale(listingId: listing.id, buyerId: buyer.id) }) {
                                                case let .success(proceeds): self.notice = "Sold — you received ★ \(proceeds.formatted())"
                                                case let .failure(error): self.notice = error.localizedDescription
                                                }
                                            }
                                        }
                                    }
                                    Button("Change price…") { self.repricing = listing }
                                    Button("Delist", role: .destructive) {
                                        self.notice = self.store.run { try $0.delist(listingId: listing.id) }
                                    }
                                } label: {
                                    StarsLabel(value: listing.price, font: .callout.weight(.semibold))
                                }
                            } else {
                                Button {
                                    self.pendingBuy = listing
                                } label: {
                                    StarsLabel(value: listing.price, font: .callout.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                } header: {
                    Text("\(self.rows.count) listing(s) · fee \(state.config.marketFeePercent)%")
                } footer: {
                    Text("Sellers and buyers are sandbox users. Proceeds and payments only change the synthetic balance.")
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: self.$search, prompt: "Search listings")
            .navigationTitle("Sandbox Market")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                CloseToolbar(onClose: self.onClose)
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            self.notice = self.store.run { try $0.generateListings(count: 5) } ?? "Added up to 5 listings from sandbox users"
                        } label: {
                            Label("Generate listings", systemImage: "sparkles")
                        }
                        Picker("Sort", selection: self.$sort) {
                            ForEach(MarketSort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog(
                self.pendingBuy.map { "Buy for ★ \($0.price.formatted()) synthetic Stars?" } ?? "",
                isPresented: Binding(get: { self.pendingBuy != nil }, set: { if !$0 { self.pendingBuy = nil } }),
                titleVisibility: .visible
            ) {
                Button("Buy") {
                    guard let listing = self.pendingBuy else { return }
                    self.notice = self.store.run { try $0.buy(listingId: listing.id) } ?? "Bought — it's in My Gifts"
                    self.pendingBuy = nil
                }
            }
            .sheet(item: self.$repricing) { listing in
                RepriceSheet(store: self.store, listing: listing)
            }
            .sandboxNotice(self.$notice)
        }
        .navigationViewStyle(.stack)
    }
}

struct RepriceSheet: View {
    @ObservedObject var store: PreviewStore
    let listing: MarketListing

    @State var price: Int64 = 0
    @State var outcome: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        SheetContainer(title: "Change price") {
            Form {
                StarsField(title: "New price", value: self.$price)
                LabeledRow(title: "You receive", value: "★ \(self.store.state.saleProceeds(price: self.price).formatted())")
                Button("Save") {
                    let price = self.price
                    if let error = self.store.run({ try $0.updateListingPrice(listingId: self.listing.id, price: price) }) {
                        self.outcome = error
                    } else {
                        self.dismiss()
                    }
                }
                if let outcome = self.outcome {
                    Text(outcome).font(.footnote).foregroundColor(.red)
                }
            }
        }
        .onAppear { self.price = self.listing.price }
    }
}

// MARK: - Users

struct SandboxAvatar: View {
    let user: SandboxUser
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(
                colors: [Color(hue: self.user.hue, saturation: 0.55, brightness: 0.95), Color(hue: self.user.hue, saturation: 0.8, brightness: 0.6)],
                startPoint: .top, endPoint: .bottom
            ))
            Text(self.user.initials)
                .font(.system(size: self.size * 0.38, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
        }
        .frame(width: self.size, height: self.size)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "hammer.circle.fill")
                .font(.system(size: self.size * 0.32))
                .foregroundColor(.orange)
                .background(Circle().fill(Color(.systemBackground)))
        }
    }
}

struct UsersTab: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var newName = ""
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        NavigationView {
            List {
                Section {
                    ForEach(state.users) { user in
                        NavigationLink {
                            SandboxProfileView(store: self.store, userId: user.id)
                        } label: {
                            HStack(spacing: 12) {
                                SandboxAvatar(user: user)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(user.name).font(.body.weight(.semibold))
                                        SandboxBadge()
                                    }
                                    let count = state.inventory.filter { $0.ownerId == user.id && !$0.isHidden }.count
                                    let chats = state.messages.filter { $0.involves(SandboxUser.selfId, user.id) }.count
                                    Text(user.isSelf ? "your sandbox profile · \(count) gift(s)" : "\(count) gift(s) · \(chats) chat event(s)")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                        .deleteDisabled(user.isSelf)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { state.users[$0].id }
                        for id in ids {
                            if let error = self.store.run({ try $0.removeUser(id) }) { self.notice = error }
                        }
                    }
                } footer: {
                    Text("Fictional local users for testing. They don't exist on Telegram and nothing is sent to anyone.")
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
            .navigationTitle("Sandbox Users")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(onClose: self.onClose) }
            .sandboxNotice(self.$notice)
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Profile

struct SandboxProfileView: View {
    @ObservedObject var store: PreviewStore
    let userId: UUID

    @State var showSend = false
    @State var showReceive = false
    @State var showHidden = false
    @State var rename = ""

    var body: some View {
        let state = self.store.state
        let user = state.user(self.userId) ?? SandboxUser(id: self.userId, name: "Removed", hue: 0)
        let gifts = state.inventory
            .filter { $0.ownerId == self.userId && (self.showHidden || !$0.isHidden) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.acquiredAt > rhs.acquiredAt
            }
        let pinned = gifts.filter { $0.isPinned }
        let collectibles = gifts.filter { $0.isUpgraded }.count
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    SandboxAvatar(user: user, size: 96)
                    HStack(spacing: 6) {
                        Text(user.name).font(.title2.weight(.bold))
                        SandboxBadge(text: "SANDBOX PROFILE")
                    }
                    Text("\(gifts.count) gift(s) · \(collectibles) collectible(s)")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                .padding(.top, 12)

                HStack(spacing: 10) {
                    if !user.isSelf {
                        NavigationLink {
                            SandboxChatView(store: self.store, userId: self.userId)
                        } label: {
                            ProfileActionLabel(title: "Chat", systemImage: "bubble.left.fill")
                        }
                        Button { self.showSend = true } label: { ProfileActionLabel(title: "Send gift", systemImage: "gift.fill") }
                        Button { self.showReceive = true } label: { ProfileActionLabel(title: "Gift me", systemImage: "tray.and.arrow.down.fill") }
                    } else {
                        Button { self.showReceive = true } label: { ProfileActionLabel(title: "Receive", systemImage: "tray.and.arrow.down.fill") }
                    }
                }
                .padding(.horizontal)

                if !pinned.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PINNED").font(.caption.weight(.semibold)).foregroundColor(.secondary).padding(.horizontal)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(pinned) { gift in
                                    NavigationLink {
                                        OwnedGiftView(store: self.store, giftId: gift.id)
                                    } label: {
                                        GiftCardView(gift: gift, size: 110)
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("GIFTS").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                        Spacer()
                        if user.isSelf {
                            Toggle("Show hidden", isOn: self.$showHidden).font(.caption).fixedSize()
                        }
                    }
                    .padding(.horizontal)
                    if gifts.isEmpty {
                        Text("No gifts yet").foregroundColor(.secondary).frame(maxWidth: .infinity).padding()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                        ForEach(gifts) { gift in
                            NavigationLink {
                                OwnedGiftView(store: self.store, giftId: gift.id)
                            } label: {
                                VStack(spacing: 4) {
                                    GiftCardView(gift: gift, size: 104)
                                        .opacity(gift.isHidden ? 0.45 : 1)
                                    if let from = gift.senderId, !gift.isAnonymous, let sender = state.user(from) {
                                        Text("from \(sender.name)").font(.caption2).foregroundColor(.secondary).lineLimit(1)
                                    } else if gift.isAnonymous {
                                        Text("anonymous").font(.caption2).foregroundColor(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("RENAME").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    HStack {
                        TextField(user.name, text: self.$rename).textFieldStyle(.roundedBorder)
                        Button("Save") {
                            let name = self.rename
                            self.store.perform { $0.renameUser(self.userId, to: name) }
                            self.rename = ""
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal)

                PreviewBanner().padding(.vertical, 20)
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(user.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: self.$showSend) {
            SendGiftSheet(store: self.store, recipientId: self.userId, templateId: nil)
        }
        .sheet(isPresented: self.$showReceive) {
            ReceiveGiftSheet(store: self.store, senderId: user.isSelf ? nil : self.userId, templateId: nil)
        }
    }
}

struct ProfileActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: self.systemImage).font(.system(size: 18, weight: .semibold))
            Text(self.title).font(.caption.weight(.medium))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

// MARK: - Chat

struct SandboxChatView: View {
    @ObservedObject var store: PreviewStore
    let userId: UUID

    @State var showSend = false
    @State var showReceive = false

    var body: some View {
        let state = self.store.state
        let user = state.user(self.userId) ?? SandboxUser(id: self.userId, name: "Removed", hue: 0)
        let messages = state.messages.filter { $0.involves(SandboxUser.selfId, self.userId) }.sorted { $0.date < $1.date }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    HStack {
                        Spacer()
                        Text("Sandbox chat with \(user.name) · local only, never sent")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.orange.opacity(0.9)))
                        Spacer()
                    }
                    .padding(.top, 8)
                    if messages.isEmpty {
                        Text("No gift events yet").font(.footnote).foregroundColor(.secondary).padding(.top, 40)
                    }
                    ForEach(messages) { message in
                        SandboxGiftBubble(message: message, isOutgoing: message.fromId == SandboxUser.selfId)
                            .id(message.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .onAppear {
                if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button { self.showSend = true } label: { Label("Send gift", systemImage: "gift") }
                    .buttonStyle(.borderedProminent)
                Button { self.showReceive = true } label: { Label("Receive gift", systemImage: "tray.and.arrow.down") }
                    .buttonStyle(.bordered)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .navigationTitle(user.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    SandboxAvatar(user: user, size: 28)
                    Text(user.name).font(.headline)
                    SandboxBadge()
                }
            }
        }
        .sheet(isPresented: self.$showSend) {
            SendGiftSheet(store: self.store, recipientId: self.userId, templateId: nil)
        }
        .sheet(isPresented: self.$showReceive) {
            ReceiveGiftSheet(store: self.store, senderId: self.userId, templateId: nil)
        }
    }
}

struct SandboxGiftBubble: View {
    let message: SandboxMessage
    let isOutgoing: Bool

    private var caption: String {
        switch self.message.kind {
        case .gift:
            if self.message.isAnonymous { return self.isOutgoing ? "You sent an anonymous gift" : "Anonymous gift" }
            return self.isOutgoing ? "You sent a gift" : "Gift received"
        case .transfer:
            return self.isOutgoing ? "You transferred a collectible" : "Collectible transferred to you"
        case .marketSale:
            return self.isOutgoing ? "Sold on the sandbox market" : "Bought on the sandbox market"
        case .upgrade:
            return "Upgraded"
        }
    }

    var body: some View {
        HStack {
            if self.isOutgoing { Spacer(minLength: 50) }
            VStack(spacing: 8) {
                GiftCardView(gift: self.message.gift, size: 150)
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
