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
}

struct SandboxBadge: View {
    var text = "SANDBOX"

    var body: some View {
        Text(self.text)
            .font(.caption2.weight(.heavy))
            .tracking(0.8)
            .foregroundColor(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.orange))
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

/// Picker over sandbox users, optionally excluding some.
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

// MARK: - Root

struct StarsGiftPreviewRootView: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    var body: some View {
        TabView {
            WalletTab(store: self.store, onClose: self.onClose)
                .tabItem { Label("Wallet", systemImage: "star.circle.fill") }
            GiftsTab(store: self.store, onClose: self.onClose)
                .tabItem { Label("Gifts", systemImage: "gift.fill") }
            MarketTab(store: self.store, onClose: self.onClose)
                .tabItem { Label("Market", systemImage: "cart.fill") }
            UsersTab(store: self.store, onClose: self.onClose)
                .tabItem { Label("Sandbox Users", systemImage: "person.2.fill") }
            SettingsTab(store: self.store, onClose: self.onClose)
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .overlay(alignment: .bottom) {
            PreviewBanner().padding(.bottom, 54)
        }
    }
}

struct CloseToolbar: ToolbarContent {
    let onClose: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button("Close", action: self.onClose)
        }
    }
}

// MARK: - Wallet

struct WalletTab: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var amountDraft: Int64 = 0
    @State var incomingFrom: UUID?
    @State var incomingAmount: Int64 = 500
    @State var incomingNote = ""
    @State var kindFilter: LedgerKind?
    @State var confirmReset = false
    @State var notice: String?

    private var others: [SandboxUser] {
        self.store.state.users.filter { !$0.isSelf }
    }

    private var history: [LedgerEntry] {
        let all = self.store.state.ledger
        guard let kind = self.kindFilter else { return all }
        return all.filter { $0.kind == kind }
    }

    private var refundable: [LedgerEntry] {
        self.store.state.ledger.filter { $0.kind == .purchase && $0.isRefundable && !$0.isRefunded }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    WalletBalanceCard(balance: self.store.state.balance)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    HStack {
                        Image(systemName: "star.fill").foregroundColor(.yellow)
                        TextField("Amount", value: self.$amountDraft, format: IntegerFormatStyle<Int64>())
                            .keyboardType(.numberPad)
                    }
                    HStack(spacing: 8) {
                        Button("Set") {
                            _ = self.store.run { $0.setBalance(self.amountDraft) }
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Add") {
                            self.notice = self.store.run { try $0.adjustBalance(by: self.amountDraft) }
                        }
                        .buttonStyle(.bordered)
                        Button("Subtract") {
                            self.notice = self.store.run { try $0.adjustBalance(by: -self.amountDraft) }
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Button("Reset", role: .destructive) { self.confirmReset = true }
                            .buttonStyle(.bordered)
                    }
                } header: {
                    Text("Adjust balance")
                } footer: {
                    Text("Reset returns to the starting balance from Settings (\(self.store.state.config.startingBalance.formatted())). Balance is capped at \(self.store.state.config.maxBalance.formatted()).")
                }

                Section {
                    UserPicker(title: "From", users: self.others, selection: self.$incomingFrom)
                    StarsField(title: "Amount", value: self.$incomingAmount)
                    TextField("Note (optional)", text: self.$incomingNote)
                    Button {
                        guard let from = self.incomingFrom else {
                            self.notice = "Choose a sandbox user first"
                            return
                        }
                        self.notice = self.store.run { try $0.receiveStars(self.incomingAmount, from: from, note: self.incomingNote) }
                            ?? "Received \(self.incomingAmount.formatted()) synthetic Stars"
                    } label: {
                        Label("Receive Stars", systemImage: "arrow.down.circle")
                    }
                } header: {
                    Text("Simulate incoming Stars")
                }

                if !self.refundable.isEmpty {
                    Section {
                        ForEach(self.refundable.prefix(10)) { entry in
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
                        Text("A purchase can be refunded while every gift it bought is still yours, not upgraded and not listed.")
                    }
                }

                Section {
                    if self.history.isEmpty {
                        Text("No transactions").foregroundColor(.secondary)
                    }
                    ForEach(self.history.prefix(200)) { entry in
                        LedgerRow(entry: entry, counterparty: self.store.state.user(entry.counterpartyId))
                    }
                } header: {
                    HStack {
                        Text("Transaction history (\(self.history.count))")
                        Spacer()
                        Menu {
                            Button("All") { self.kindFilter = nil }
                            ForEach(LedgerKind.allCases) { kind in
                                Button(kind.title) { self.kindFilter = kind }
                            }
                        } label: {
                            Label(self.kindFilter?.title ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sandbox Wallet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(onClose: self.onClose) }
            .confirmationDialog("Reset balance to \(self.store.state.config.startingBalance.formatted())?", isPresented: self.$confirmReset, titleVisibility: .visible) {
                Button("Reset balance", role: .destructive) { _ = self.store.run { $0.resetBalance() } }
            }
            .sandboxNotice(self.$notice)
            .onAppear {
                if self.incomingFrom == nil { self.incomingFrom = self.others.first?.id }
                self.amountDraft = self.store.state.balance
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct WalletBalanceCard: View {
    let balance: Int64

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                SandboxBadge(text: "SANDBOX WALLET")
                Spacer()
            }
            HStack(spacing: 8) {
                Image(systemName: "star.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.yellow)
                Text(self.balance.formatted())
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            Text("Synthetic Stars · stored only on this device")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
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

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(self.entry.kind.title).font(.subheadline.weight(.semibold))
                    if self.entry.isRefunded {
                        Text("refunded").font(.caption2).foregroundColor(.secondary)
                    }
                }
                Text(self.entry.note).font(.caption).foregroundColor(.secondary).lineLimit(2)
                Text(self.entry.date.formatted(date: .abbreviated, time: .standard)).font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            if self.entry.delta != 0 {
                Text(self.entry.delta > 0 ? "+\(self.entry.delta.formatted())" : self.entry.delta.formatted())
                    .font(.subheadline.monospacedDigit())
                    .foregroundColor(self.entry.delta > 0 ? .green : .red)
            }
        }
    }
}

// MARK: - Settings

struct SettingsTab: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State var shareItem: ShareItem?
    @State var importMode: ImportMode?
    @State var confirmReset = false
    @State var notice: String?

    enum ImportMode {
        case full
        case catalog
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
                    Text("Convert rate is the share of a regular gift's price returned in Stars. The market fee is withheld from your sale proceeds.")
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
                    Text("Collectible attribute pools")
                }

                Section {
                    Button {
                        do {
                            self.shareItem = ShareItem(url: try self.store.exportFileURL())
                        } catch {
                            self.notice = "Export failed: \(error.localizedDescription)"
                        }
                    } label: {
                        Label("Export sandbox (.json)", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        self.importMode = .full
                    } label: {
                        Label("Import sandbox from file…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        self.importMode = .catalog
                    } label: {
                        Label("Import catalog items from file…", systemImage: "square.grid.2x2")
                    }
                    Button {
                        guard let text = UIPasteboard.general.string, let data = text.data(using: .utf8) else {
                            self.notice = "Clipboard has no text"
                            return
                        }
                        self.notice = self.store.importData(data) ?? "Imported from clipboard"
                    } label: {
                        Label("Import sandbox from clipboard", systemImage: "doc.on.clipboard")
                    }
                } header: {
                    Text("Import / export")
                } footer: {
                    Text("Exports contain only synthetic sandbox data. A full import replaces everything in the sandbox; a catalog import only adds new catalog items.")
                }

                Section {
                    LabeledRow(title: "Balance", value: state.balance.formatted())
                    LabeledRow(title: "Catalog items", value: "\(state.catalog.count)")
                    LabeledRow(title: "Gifts (all users)", value: "\(state.inventory.count)")
                    LabeledRow(title: "Your gifts", value: "\(state.ownGifts.count)")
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
            .toolbar { CloseToolbar(onClose: self.onClose) }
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
                    case .catalog:
                        self.notice = self.store.importCatalog(data) ?? "Catalog items imported"
                    }
                case let .failure(error):
                    self.notice = error.localizedDescription
                }
            }
            .confirmationDialog("Reset balance, catalog, gifts, users, market, chats and history? Rules are kept.", isPresented: self.$confirmReset, titleVisibility: .visible) {
                Button("Reset everything", role: .destructive) { self.store.resetAll() }
            }
            .sandboxNotice(self.$notice)
        }
        .navigationViewStyle(.stack)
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
                    self.store.perform { s in
                        s.pools.append(GiftAttribute(kind: self.kind, name: "New \(self.kind.title)", rarityPermille: 100, hue: Double.random(in: 0 ... 1)))
                    }
                } label: {
                    Label("Add option", systemImage: "plus")
                }
            } footer: {
                Text(total == 1000
                    ? "Weights sum to 1000‰ — labels equal real odds."
                    : "Weights sum to \(total)‰ — rolls are relative, so actual odds are weight / \(total).")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("\(self.kind.title) pool")
        .navigationBarTitleDisplayMode(.inline)
    }
}
