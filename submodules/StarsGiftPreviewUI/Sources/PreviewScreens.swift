import UIKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared helpers

extension View {
    /// One-button alert for operation results and errors.
    func sandboxNotice(_ notice: Binding<String?>) -> some View {
        return self.alert(
            "Sandbox",
            isPresented: Binding(get: { notice.wrappedValue != nil }, set: { if !$0 { notice.wrappedValue = nil } }),
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(notice.wrappedValue ?? "") }
        )
    }

    /// Close button, acting-user switcher, balance chip and settings on every sandbox tab.
    func sandboxChrome(store: PreviewStore, onClose: @escaping () -> Void) -> some View {
        return self.modifier(SandboxChrome(store: store, onClose: onClose))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        return UIActivityViewController(activityItems: self.items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// Picker over sandbox users.
struct UserPicker: View {
    let title: String
    let users: [SandboxUser]
    @Binding var selection: UUID?

    var body: some View {
        Picker(self.title, selection: self.$selection) {
            Text("Choose…").tag(UUID?.none)
            ForEach(self.users) { user in
                Text(user.name).tag(UUID?.some(user.id))
            }
        }
    }
}

struct LabeledRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(self.title)
            Spacer()
            Text(self.value).foregroundColor(.secondary).monospacedDigit()
        }
    }
}

func compactStars(_ value: Int64) -> String {
    return value.formatted(IntegerFormatStyle<Int64>().notation(.compactName))
}

// MARK: - Root

struct StarsGiftPreviewRootView: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    var body: some View {
        TabView {
            NavigationView { WalletTab(store: self.store).sandboxChrome(store: self.store, onClose: self.onClose) }
                .navigationViewStyle(.stack)
                .tabItem { Label("Wallet", systemImage: "star.circle.fill") }
            NavigationView { GiftsTab(store: self.store).sandboxChrome(store: self.store, onClose: self.onClose) }
                .navigationViewStyle(.stack)
                .tabItem { Label("Gifts", systemImage: "gift.fill") }
            NavigationView { MarketTab(store: self.store).sandboxChrome(store: self.store, onClose: self.onClose) }
                .navigationViewStyle(.stack)
                .tabItem { Label("Market", systemImage: "bag.fill") }
            NavigationView { ProfilesTab(store: self.store).sandboxChrome(store: self.store, onClose: self.onClose) }
                .navigationViewStyle(.stack)
                .tabItem { Label("Profiles", systemImage: "person.crop.circle.fill") }
            NavigationView { ChatsTab(store: self.store).sandboxChrome(store: self.store, onClose: self.onClose) }
                .navigationViewStyle(.stack)
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right.fill") }
        }
        .overlay(alignment: .bottom) {
            PreviewBanner().padding(.bottom, 54)
        }
    }
}

struct SandboxChrome: ViewModifier {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var showBalance = false
    @State var showSettings = false
    @State var notice: String?

    func body(content: Content) -> some View {
        let state = self.store.state
        return content
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close", action: self.onClose)
                }
                ToolbarItem(placement: .principal) {
                    Menu {
                        Section("Act as sandbox user") {
                            ForEach(state.users) { user in
                                Button {
                                    self.notice = self.store.run { try $0.switchActor(to: user.id) }
                                } label: {
                                    if user.id == state.actorId {
                                        Label("\(user.name) · ★ \(state.balance(of: user.id).formatted())", systemImage: "checkmark")
                                    } else {
                                        Text("\(user.name) · ★ \(state.balance(of: user.id).formatted())")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            SandboxAvatar(user: state.actor, size: 24)
                            Text(state.actor.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            SandboxBadge()
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                        }
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        self.showBalance = true
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill").foregroundColor(.yellow)
                            Text(compactStars(state.balance)).font(.footnote.weight(.semibold)).monospacedDigit()
                        }
                    }
                    Button {
                        self.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: self.$showBalance) {
                QuickBalanceSheet(store: self.store)
            }
            .sheet(isPresented: self.$showSettings) {
                SettingsView(store: self.store)
            }
            .sandboxNotice(self.$notice)
    }
}

// MARK: - Quick balance

struct QuickBalanceSheet: View {
    @ObservedObject var store: PreviewStore
    @Environment(\.dismiss) var dismiss

    @State var amount: Int64 = 0
    @State var notice: String?

    static let presets: [Int64] = [1_000, 10_000, 100_000, 1_000_000]

    var body: some View {
        let state = self.store.state
        NavigationView {
            List {
                Section {
                    WalletBalanceCard(balance: state.balance, owner: state.actor.name)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    HStack {
                        Image(systemName: "star.fill").foregroundColor(.yellow)
                        TextField("Amount", value: self.$amount, format: IntegerFormatStyle<Int64>())
                            .keyboardType(.numberPad)
                            .font(.title3.monospacedDigit())
                    }
                    HStack(spacing: 8) {
                        Button("Set") {
                            let amount = self.amount
                            _ = self.store.run { $0.setBalance(amount) }
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Add") {
                            let amount = self.amount
                            self.notice = self.store.run { try $0.adjustBalance(by: amount) }
                        }
                        .buttonStyle(.bordered)
                        Button("Subtract") {
                            let amount = self.amount
                            self.notice = self.store.run { try $0.adjustBalance(by: -amount) }
                        }
                        .buttonStyle(.bordered)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickBalanceSheet.presets, id: \.self) { preset in
                                Button("+\(compactStars(preset))") {
                                    self.notice = self.store.run { try $0.adjustBalance(by: preset) }
                                }
                                .buttonStyle(.bordered)
                            }
                            Button("Max") {
                                _ = self.store.run { s in s.setBalance(s.config.maxBalance) }
                            }
                            .buttonStyle(.bordered)
                            Button("Start") {
                                _ = self.store.run { $0.resetBalance() }
                            }
                            .buttonStyle(.bordered)
                            Button("0") {
                                _ = self.store.run { $0.setBalance(0) }
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
                } header: {
                    Text("\(state.actor.name)'s synthetic balance")
                } footer: {
                    Text("Up to \(state.config.maxBalance.formatted()) Stars. Start resets to the starting balance from Settings.")
                }
                Section("Every sandbox wallet") {
                    ForEach(state.users) { user in
                        Button {
                            self.notice = self.store.run { try $0.switchActor(to: user.id) }
                            self.amount = self.store.state.balance
                        } label: {
                            HStack {
                                SandboxAvatar(user: user, size: 30)
                                Text(user.name).foregroundColor(.primary)
                                if user.id == state.actorId {
                                    Text("acting").font(.caption2.weight(.bold)).foregroundColor(.orange)
                                }
                                Spacer()
                                StarsLabel(value: state.balance(of: user.id), font: .callout)
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Synthetic Stars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { self.dismiss() }
                }
            }
            .sandboxNotice(self.$notice)
            .onAppear { self.amount = state.balance }
        }
    }
}

// MARK: - Wallet

struct WalletTab: View {
    @ObservedObject var store: PreviewStore

    @State var incomingFrom: UUID?
    @State var incomingAmount: Int64 = 500
    @State var incomingNote = ""
    @State var showIncoming = false
    @State var kindFilter: LedgerKind?
    @State var notice: String?

    var body: some View {
        let state = self.store.state
        let mine = state.ledger.filter { ($0.userId ?? SandboxUser.selfId) == state.actorId }
        let history = self.kindFilter.map { kind in mine.filter { $0.kind == kind } } ?? mine
        let refundable = mine.filter { $0.kind == .purchase && $0.isRefundable && !$0.isRefunded }
        List {
            Section {
                WalletBalanceCard(balance: state.balance, owner: state.actor.name)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                HStack(spacing: 10) {
                    WalletAction(title: "Receive Stars", systemImage: "arrow.down.circle.fill") { self.showIncoming = true }
                    NavigationLink {
                        GiftsTab(store: self.store)
                    } label: {
                        WalletActionLabel(title: "Buy gifts", systemImage: "gift.fill")
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        MarketTab(store: self.store)
                    } label: {
                        WalletActionLabel(title: "Market", systemImage: "bag.fill")
                    }
                    .buttonStyle(.plain)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if !refundable.isEmpty {
                Section {
                    ForEach(refundable.prefix(10)) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.note).font(.subheadline)
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Refund \((-entry.delta).formatted())") {
                                self.notice = self.store.run { try $0.refund(entryId: entry.id) } ?? "Refunded"
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } header: {
                    Text("Refundable purchases")
                } footer: {
                    Text("Refundable while every gift bought is still yours, not upgraded and not listed.")
                }
            }

            Section {
                if history.isEmpty {
                    Text("No transactions").foregroundColor(.secondary)
                }
                ForEach(history.prefix(200)) { entry in
                    LedgerRow(entry: entry, counterparty: state.user(entry.counterpartyId))
                }
            } header: {
                HStack {
                    Text("Transactions (\(history.count))")
                    Spacer()
                    Menu {
                        Button("All") { self.kindFilter = nil }
                        ForEach(LedgerKind.allCases) { kind in
                            Button(kind.title) { self.kindFilter = kind }
                        }
                    } label: {
                        Label(self.kindFilter?.title ?? "All", systemImage: "line.3.horizontal.decrease.circle").font(.caption)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: self.$showIncoming) {
            SheetContainer(title: "Receive Stars") {
                Form {
                    Section {
                        ContactStrip(users: state.otherUsers, selection: self.$incomingFrom)
                        StarsField(title: "Amount", value: self.$incomingAmount)
                        TextField("Note (optional)", text: self.$incomingNote)
                    } header: {
                        Text("From sandbox user")
                    }
                    Section {
                        Button {
                            guard let from = self.incomingFrom else {
                                self.notice = "Choose a sandbox user"
                                return
                            }
                            let amount = self.incomingAmount, note = self.incomingNote
                            self.notice = self.store.run { try $0.receiveStars(amount, from: from, note: note) }
                                ?? "Received ★ \(amount.formatted()) synthetic Stars"
                            self.showIncoming = false
                        } label: {
                            Text("Receive (synthetic)").frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .sandboxNotice(self.$notice)
        .onAppear {
            if self.incomingFrom == nil { self.incomingFrom = state.otherUsers.first?.id }
        }
    }
}

struct WalletAction: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            WalletActionLabel(title: self.title, systemImage: self.systemImage)
        }
        .buttonStyle(.plain)
    }
}

struct WalletActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: self.systemImage).font(.system(size: 20, weight: .semibold)).foregroundColor(.accentColor)
            Text(self.title).font(.caption.weight(.medium)).foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

struct WalletBalanceCard: View {
    let balance: Int64
    var owner: String = "You"

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                SandboxBadge(text: "SANDBOX WALLET")
                Spacer()
                Text(self.owner).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            }
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color.yellow.opacity(0.55), Color.orange.opacity(0)], center: .center, startRadius: 4, endRadius: 70))
                    .frame(width: 140, height: 140)
                Image(systemName: "star.fill")
                    .font(.system(size: 58, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .orange.opacity(0.5), radius: 10)
            }
            .frame(height: 110)
            Text(self.balance.formatted())
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Text("Synthetic Stars · stored only on this device")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        )
        .padding(.vertical, 4)
    }
}

struct LedgerRow: View {
    let entry: LedgerEntry
    let counterparty: SandboxUser?

    var icon: String {
        switch self.entry.kind {
        case .manual: return "slider.horizontal.3"
        case .incoming: return "arrow.down.circle.fill"
        case .purchase: return "cart.fill"
        case .refund: return "arrow.uturn.backward.circle.fill"
        case .upgrade: return "wand.and.stars"
        case .sent: return "paperplane.fill"
        case .received: return "gift.fill"
        case .transfer: return "arrow.left.arrow.right.circle.fill"
        case .convert: return "star.circle.fill"
        case .marketBuy: return "bag.fill"
        case .marketSale: return "tag.fill"
        case .other: return "circle"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: self.icon)
                .font(.system(size: 17))
                .foregroundColor(.accentColor)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(self.entry.kind.title).font(.subheadline.weight(.semibold))
                    if self.entry.isRefunded {
                        Text("refunded").font(.caption2).foregroundColor(.secondary)
                    }
                }
                Text(self.entry.note).font(.caption).foregroundColor(.secondary).lineLimit(2)
                Text(self.entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            if self.entry.delta != 0 {
                Text(self.entry.delta > 0 ? "+\(self.entry.delta.formatted())" : self.entry.delta.formatted())
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundColor(self.entry.delta > 0 ? .green : .red)
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var store: PreviewStore
    @Environment(\.dismiss) var dismiss

    @State var shareItem: ShareItem?
    @State var importMode: ImportMode?
    @State var confirmReset = false
    @State var collectionName = "My sandbox gifts"
    @State var notice: String?

    enum ImportMode {
        case full
        case collection
    }

    var body: some View {
        let config = self.store.configBinding
        let state = self.store.state
        NavigationView {
            List {
                Section {
                    Stepper("Convert rate: \(config.wrappedValue.conversionPercent)%", value: config.conversionPercent, in: 0 ... 100, step: 5)
                    Stepper("Market fee: \(config.wrappedValue.marketFeePercent)%", value: config.marketFeePercent, in: 0 ... 100)
                    StarsField(title: "Starting balance", value: config.startingBalance)
                } header: {
                    Text("Rules")
                } footer: {
                    Text("Convert rate: share of a regular gift's price returned in Stars. Market fee: withheld from sale proceeds. Starting balance: used by resets and new wallets.")
                }

                Section {
                    ForEach(GiftAttributeKind.allCases) { kind in
                        NavigationLink {
                            PoolEditorView(store: self.store, kind: kind)
                        } label: {
                            HStack {
                                Text(kind.title)
                                Spacer()
                                Text("\(state.pools.filter { $0.kind == kind }.count) options").foregroundColor(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Collectible attributes")
                }

                Section {
                    TextField("Collection name", text: self.$collectionName)
                    Button {
                        do {
                            self.shareItem = ShareItem(url: try self.store.exportCollectionURL(name: self.collectionName))
                        } catch {
                            self.notice = "Export failed: \(error.localizedDescription)"
                        }
                    } label: {
                        Label("Export catalog as gift collection", systemImage: "square.grid.2x2")
                    }
                    Button {
                        self.importMode = .collection
                    } label: {
                        Label("Import gift collection…", systemImage: "square.and.arrow.down.on.square")
                    }
                } header: {
                    Text("Gift collections")
                } footer: {
                    Text("A collection holds catalog gifts, attribute options and their images — no balances, owners or transactions. Importing adds to the catalog.")
                }

                Section {
                    Button {
                        do {
                            self.shareItem = ShareItem(url: try self.store.exportFileURL())
                        } catch {
                            self.notice = "Export failed: \(error.localizedDescription)"
                        }
                    } label: {
                        Label("Export whole sandbox", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        self.importMode = .full
                    } label: {
                        Label("Import whole sandbox from file…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        guard let text = UIPasteboard.general.string, let data = text.data(using: .utf8) else {
                            self.notice = "Clipboard has no text"
                            return
                        }
                        self.notice = self.store.importData(data) ?? "Imported from clipboard"
                    } label: {
                        Label("Import from clipboard", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("A whole-sandbox import replaces everything (balances, gifts, users, market, chats, history). Exports contain only synthetic data.")
                }

                Section {
                    LabeledRow(title: "Acting as", value: state.actor.name)
                    LabeledRow(title: "Catalog items", value: "\(state.catalog.count)")
                    LabeledRow(title: "Gifts (all users)", value: "\(state.inventory.count)")
                    LabeledRow(title: "Sandbox users", value: "\(state.users.count)")
                    LabeledRow(title: "Market listings", value: "\(state.listings.count)")
                    LabeledRow(title: "Chat messages", value: "\(state.messages.count)")
                    LabeledRow(title: "Transactions", value: "\(state.ledger.count)")
                    Text(self.store.fileURL.path)
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    if let error = self.store.lastPersistError {
                        Text("Persist failed: \(error)").font(.caption).foregroundColor(.red)
                    }
                    Button("Reset entire sandbox", role: .destructive) { self.confirmReset = true }
                } header: {
                    Text("Storage")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sandbox Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { self.dismiss() }
                }
            }
            .sheet(item: self.$shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .fileImporter(
                isPresented: Binding(get: { self.importMode != nil }, set: { if !$0 { self.importMode = nil } }),
                allowedContentTypes: [.json, .plainText]
            ) { result in
                let mode = self.importMode ?? .full
                self.importMode = nil
                switch result {
                case let .success(url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        self.notice = "Could not read the file"
                        return
                    }
                    switch mode {
                    case .full:
                        self.notice = self.store.importData(data) ?? "Sandbox imported"
                    case .collection:
                        self.notice = self.store.importCatalog(data) ?? "Collection imported"
                    }
                case let .failure(error):
                    self.notice = error.localizedDescription
                }
            }
            .confirmationDialog("Reset balances, catalog, gifts, users, market, chats and history? Rules are kept.", isPresented: self.$confirmReset, titleVisibility: .visible) {
                Button("Reset everything", role: .destructive) { self.store.resetAll() }
            }
            .sandboxNotice(self.$notice)
        }
    }
}

// MARK: - Pool editor

struct PoolEditorView: View {
    @ObservedObject var store: PreviewStore
    let kind: GiftAttributeKind

    var body: some View {
        let options = self.store.state.pools.filter { $0.kind == self.kind }
        let total = options.reduce(0) { $0 + max(0, $1.rarityPermille) }
        List {
            Section {
                ForEach(options) { option in
                    AttributeEditorRow(attribute: self.store.poolBinding(option.id))
                }
                .onDelete { offsets in
                    let ids = Set(offsets.map { options[$0].id })
                    self.store.perform { s in s.pools.removeAll { ids.contains($0.id) } }
                }
                Button {
                    let kind = self.kind
                    self.store.perform { s in
                        s.pools.append(GiftAttribute(kind: kind, name: "New \(kind.title)", rarityPermille: 100, hue: Double.random(in: 0 ... 1)))
                    }
                } label: {
                    Label("Add option", systemImage: "plus")
                }
            } footer: {
                Text(total == 1000
                    ? "Rarities sum to 1000‰ — labels equal real odds."
                    : "Rarities sum to \(total)‰ — random rolls are relative, so actual odds are rarity / \(total).")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("\(self.kind.title) options")
        .navigationBarTitleDisplayMode(.inline)
    }
}
