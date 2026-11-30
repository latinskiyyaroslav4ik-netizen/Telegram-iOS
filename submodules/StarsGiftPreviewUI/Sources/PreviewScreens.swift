import SwiftUI

// MARK: - Root

struct StarsGiftPreviewRootView: View {
    @ObservedObject var store: PreviewStore
    let onClose: () -> Void

    @State private var balanceDraft: Int64 = 0
    @State private var confirmReset = false

    private static let quickDeltas: [Int64] = [-1_000, 100, 1_000, 100_000]

    private var sortedInventory: [SyntheticGift] {
        self.store.state.inventory.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.isPinned != rhs.element.isPinned { return lhs.element.isPinned }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    var body: some View {
        NavigationView {
            List {
                self.balanceSection
                self.catalogSection
                self.inventorySection
                self.poolsSection
                self.ledgerSection
                self.storageSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Stars & Gifts Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close", action: self.onClose)
                }
            }
        }
        .navigationViewStyle(.stack)
        .overlay(alignment: .bottom) {
            PreviewBanner().padding(.bottom, 8)
        }
        .onAppear { self.balanceDraft = self.store.state.balance }
    }

    private var balanceSection: some View {
        Section {
            StarsLabel(value: self.store.state.balance, font: .largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 6)
            HStack {
                TextField("Set balance", value: self.$balanceDraft, format: IntegerFormatStyle<Int64>())
                    .keyboardType(.numberPad)
                Button("Set") { self.store.setBalance(self.balanceDraft) }
                    .buttonStyle(.bordered)
            }
            HStack(spacing: 8) {
                ForEach(Self.quickDeltas, id: \.self) { delta in
                    let label = delta.formatted(IntegerFormatStyle<Int64>().notation(.compactName))
                    Button(delta > 0 ? "+\(label)" : label) {
                        self.store.adjustBalance(by: delta)
                        self.balanceDraft = self.store.state.balance
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                }
                Button("0") {
                    self.store.setBalance(0, note: "zeroed")
                    self.balanceDraft = 0
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }
        } header: {
            Text("Synthetic balance")
        } footer: {
            Text("Lives in a local file. Not read from, or written to, any account.")
        }
    }

    private var catalogSection: some View {
        Section {
            ForEach(self.store.state.catalog) { item in
                NavigationLink {
                    GiftEditorView(store: self.store, giftId: item.id, list: .catalog)
                } label: {
                    GiftRow(gift: item)
                }
                .swipeActions {
                    Button(role: .destructive) {
                        self.store.removeCatalogItem(item.id)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
            Button {
                self.store.addCatalogItem()
            } label: {
                Label("Add catalog item", systemImage: "plus")
            }
        } header: {
            Text("Catalog")
        }
    }

    private var inventorySection: some View {
        Section {
            if self.store.state.inventory.isEmpty {
                Text("Empty — buy something from the catalog")
                    .foregroundColor(.secondary)
            }
            ForEach(self.sortedInventory) { gift in
                NavigationLink {
                    GiftEditorView(store: self.store, giftId: gift.id, list: .inventory)
                } label: {
                    GiftRow(gift: gift)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        self.store.removeFromInventory(gift.id)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                    Button {
                        self.store.duplicate(gift.id)
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    .tint(.blue)
                }
                .swipeActions(edge: .leading) {
                    Button {
                        self.store.togglePin(gift.id)
                    } label: {
                        Label(gift.isPinned ? "Unpin" : "Pin", systemImage: gift.isPinned ? "pin.slash" : "pin")
                    }
                    .tint(.orange)
                }
            }
            if !self.store.state.inventory.isEmpty {
                Button("Clear inventory", role: .destructive) { self.store.clearInventory() }
            }
        } header: {
            Text("Local inventory (\(self.store.state.inventory.count))")
        }
    }

    private var poolsSection: some View {
        Section {
            ForEach(GiftAttributeKind.allCases) { kind in
                NavigationLink {
                    PoolEditorView(store: self.store, kind: kind)
                } label: {
                    HStack {
                        Text(kind.title)
                        Spacer()
                        Text("\(self.store.state.pools.filter { $0.kind == kind }.count) options")
                            .foregroundColor(.secondary)
                    }
                }
            }
        } header: {
            Text("Upgrade attribute pools")
        }
    }

    private var ledgerSection: some View {
        Section {
            if self.store.state.ledger.isEmpty {
                Text("No entries").foregroundColor(.secondary)
            }
            ForEach(self.store.state.ledger.prefix(30)) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.note).font(.subheadline)
                        Text(entry.date.formatted(date: .abbreviated, time: .standard))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(entry.delta > 0 ? "+\(entry.delta.formatted())" : entry.delta.formatted())
                        .font(.subheadline.monospacedDigit())
                        .foregroundColor(entry.delta >= 0 ? .green : .red)
                }
            }
        } header: {
            Text("Synthetic ledger")
        }
    }

    private var storageSection: some View {
        Section {
            Text(self.store.fileURL.path)
                .font(.caption2.monospaced())
                .foregroundColor(.secondary)
                .textSelection(.enabled)
            if let error = self.store.lastPersistError {
                Text("Persist failed: \(error)")
                    .font(.caption)
                    .foregroundColor(.red)
            }
            Button("Reset sandbox to seed", role: .destructive) { self.confirmReset = true }
                .confirmationDialog("Reset balance, catalog, inventory, pools and ledger?", isPresented: self.$confirmReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) {
                        self.store.resetAll()
                        self.balanceDraft = self.store.state.balance
                    }
                }
        } header: {
            Text("Storage")
        }
    }
}

// MARK: - Gift editor (catalog + inventory)

struct GiftEditorView: View {
    @ObservedObject var store: PreviewStore
    let giftId: UUID
    let list: PreviewStore.GiftList

    @State private var purchaseTarget: SyntheticGift?
    @State private var upgradeRun: UpgradeRun?
    @State private var message: String?

    var body: some View {
        let gift = self.store.giftBinding(self.giftId, in: self.list)
        Form {
            Section {
                HStack {
                    Spacer()
                    GiftCardView(gift: gift.wrappedValue, size: 180)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                if gift.wrappedValue.isUpgraded {
                    FlowChips(attributes: gift.wrappedValue.attributes)
                        .listRowBackground(Color.clear)
                }
            }

            Section("Basics") {
                TextField("Title", text: gift.title)
                TextField("SF Symbol", text: gift.symbol)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                StarsField(title: "Price", value: gift.priceStars)
                StarsField(title: "Upgrade cost", value: gift.upgradeCostStars)
                Stepper("Issued: \(gift.wrappedValue.totalIssued.formatted())", value: gift.totalIssued, in: 1 ... 1_000_000, step: 100)
                HStack {
                    Text("Base hue")
                    Slider(value: gift.baseHue, in: 0 ... 1)
                }
                if self.list == .inventory {
                    Toggle("Pinned", isOn: gift.isPinned)
                    if gift.wrappedValue.isUpgraded {
                        Stepper("Serial: #\(gift.wrappedValue.serialNumber ?? 0)", value: Binding(
                            get: { gift.wrappedValue.serialNumber ?? 1 },
                            set: { gift.wrappedValue.serialNumber = $0 }
                        ), in: 1 ... max(1, gift.wrappedValue.totalIssued))
                    }
                }
            }

            Section {
                ForEach(gift.attributes) { $attribute in
                    AttributeEditorRow(attribute: $attribute)
                }
                .onDelete { offsets in
                    gift.wrappedValue.attributes.remove(atOffsets: offsets)
                }
                Menu {
                    ForEach(GiftAttributeKind.allCases) { kind in
                        Button(kind.title) {
                            gift.wrappedValue.attributes.append(GiftAttribute(kind: kind, name: "Custom \(kind.title)", rarityPermille: 100, hue: gift.wrappedValue.baseHue))
                        }
                    }
                } label: {
                    Label("Add attribute", systemImage: "plus")
                }
            } header: {
                Text("Attributes")
            } footer: {
                Text("Hand-edit any attribute to preview edge cases: long names, 0.1% rarities, missing backdrop.")
            }

            Section {
                switch self.list {
                case .catalog:
                    Button {
                        self.purchaseTarget = gift.wrappedValue
                    } label: {
                        Label("Preview purchase", systemImage: "cart")
                    }
                case .inventory:
                    if gift.wrappedValue.isUpgraded {
                        Button("Revert upgrade", role: .destructive) {
                            self.store.revertUpgrade(giftId: self.giftId)
                        }
                    } else {
                        Button {
                            self.startUpgrade()
                        } label: {
                            HStack {
                                Label("Upgrade", systemImage: "wand.and.stars")
                                Spacer()
                                StarsLabel(value: gift.wrappedValue.upgradeCostStars, font: .callout)
                            }
                        }
                    }
                    Button {
                        self.store.duplicate(self.giftId)
                        self.message = "Duplicated"
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                }
                if let message = self.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle(gift.wrappedValue.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: self.$purchaseTarget) { item in
            PurchasePreviewSheet(store: self.store, item: item)
        }
        .fullScreenCover(item: self.$upgradeRun) { run in
            UpgradeAnimationView(run: run) { apply in
                if apply {
                    switch self.store.commitUpgrade(run) {
                    case let .success(result):
                        self.message = "Upgraded → #\(result.serialNumber ?? 0)"
                    case let .failure(error):
                        self.message = error.localizedDescription
                    }
                } else {
                    self.message = "Upgrade discarded, nothing charged"
                }
                self.upgradeRun = nil
            }
        }
    }

    private func startUpgrade() {
        switch self.store.planUpgrade(giftId: self.giftId) {
        case let .success(run):
            self.message = nil
            self.upgradeRun = run
        case let .failure(error):
            self.message = error.localizedDescription
        }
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

// MARK: - Purchase preview

struct PurchasePreviewSheet: View {
    @ObservedObject var store: PreviewStore
    let item: SyntheticGift

    @Environment(\.dismiss) private var dismiss
    @State private var outcome: String?
    @State private var succeeded = false

    var body: some View {
        let balance = self.store.state.balance
        let after = balance - self.item.priceStars
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    GiftCardView(gift: self.item, size: 200)
                        .scaleEffect(self.succeeded ? 1.06 : 1)
                        .animation(.spring(response: 0.35, dampingFraction: 0.5), value: self.succeeded)

                    VStack(spacing: 10) {
                        self.row("Balance", value: balance)
                        self.row("Price", value: -self.item.priceStars)
                        Divider()
                        self.row("After purchase", value: after, highlight: after < 0 ? .red : .primary)
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))

                    if after < 0 {
                        Text("Short by \((-after).formatted()) synthetic Stars")
                            .font(.footnote)
                            .foregroundColor(.red)
                    }

                    Button {
                        switch self.store.purchase(templateId: self.item.id) {
                        case let .success(bought):
                            self.succeeded.toggle()
                            self.outcome = "\(bought.title) added to local inventory"
                        case let .failure(error):
                            self.outcome = error.localizedDescription
                        }
                    } label: {
                        Text("Confirm (synthetic)")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(after < 0)

                    if let outcome = self.outcome {
                        Text(outcome)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    PreviewBanner()
                }
                .padding()
            }
            .navigationTitle("Purchase preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { self.dismiss() }
                }
            }
        }
    }

    private func row(_ title: String, value: Int64, highlight: Color = .primary) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Image(systemName: "star.fill").foregroundColor(.yellow).font(.caption)
            Text(value.formatted())
                .monospacedDigit()
                .fontWeight(.semibold)
                .foregroundColor(highlight)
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
                    self.store.removePoolOptions(ids: offsets.map { options[$0].id })
                }
                Button {
                    self.store.addPoolOption(kind: self.kind)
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
