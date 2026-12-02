import SwiftUI

struct PreviewBanner: View {
    var body: some View {
        Text("SYNTHETIC PREVIEW · LOCAL DATA ONLY")
            .font(.caption2.weight(.heavy))
            .tracking(1)
            .foregroundColor(.black)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.orange))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct StarsLabel: View {
    let value: Int64
    var font: Font = .body

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
            Text(self.value.formatted())
                .monospacedDigit()
        }
        .font(self.font)
    }
}

struct StarsField: View {
    let title: String
    @Binding var value: Int64

    var body: some View {
        HStack {
            Text(self.title)
            Spacer()
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
                .font(.caption)
            TextField("0", value: self.$value, format: IntegerFormatStyle<Int64>())
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 140)
        }
    }
}

struct GiftCardView: View {
    let gift: SyntheticGift
    var size: CGFloat = 160

    private func wrap(_ h: Double) -> Double {
        let r = h.truncatingRemainder(dividingBy: 1)
        return r < 0 ? r + 1 : r
    }

    var body: some View {
        let hue = self.wrap(self.gift.displayHue)
        let showsText = self.size >= 100
        ZStack {
            RoundedRectangle(cornerRadius: self.size * 0.16, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hue: hue, saturation: 0.50, brightness: 0.95),
                            Color(hue: hue, saturation: 0.85, brightness: 0.42),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: self.size * 0.75
                    )
                )
            if self.gift.isUpgraded, let pattern = self.gift.attribute(.pattern) {
                PatternRing(seed: pattern.name)
                    .opacity(0.30)
            }
            VStack(spacing: self.size * 0.04) {
                Image(systemName: self.gift.symbol)
                    .font(.system(size: self.size * (showsText ? 0.32 : 0.44), weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: self.size * 0.04)
                if showsText {
                    Text(self.gift.title)
                        .font(.system(size: self.size * 0.09, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let serial = self.gift.serialNumber, self.gift.isUpgraded {
                        Text(self.gift.totalIssued > 0 ? "#\(serial) of \(self.gift.totalIssued.formatted())" : "#\(serial)")
                            .font(.system(size: self.size * 0.065, weight: .semibold).monospacedDigit())
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
            }
            .padding(self.size * 0.08)
        }
        .frame(width: self.size, height: self.size)
        .clipShape(RoundedRectangle(cornerRadius: self.size * 0.16, style: .continuous))
    }
}

struct PatternRing: View {
    let seed: String

    var body: some View {
        Canvas { ctx, size in
            let h = stableHash(self.seed)
            let perRing = 6 + Int(h % 5)
            let phase = Double(h % 100) / 100.0
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let base = Double(min(size.width, size.height))
            for ring in 1 ... 2 {
                let radius = base * (0.22 + 0.14 * Double(ring))
                let count = perRing * ring
                let dot = base * (0.025 + 0.008 * Double(ring))
                for i in 0 ..< count {
                    let a = Double(i) / Double(count) * 2 * .pi + phase
                    let x = Double(center.x) + radius * cos(a)
                    let y = Double(center.y) + radius * sin(a)
                    let rect = CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)
                    ctx.fill(Path(ellipseIn: rect), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct AttributeChip: View {
    let attribute: GiftAttribute

    var body: some View {
        HStack(spacing: 4) {
            Text(self.attribute.kind.title)
                .foregroundColor(.secondary)
            Text(self.attribute.name)
                .fontWeight(.semibold)
            Text(self.attribute.rarityLabel)
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.15)))
    }
}

struct GiftRow: View {
    let gift: SyntheticGift

    private var subtitle: String {
        if self.gift.isUpgraded {
            let names = self.gift.attributes.map(\.name).joined(separator: " · ")
            return "#\(self.gift.serialNumber ?? 0) · \(names)"
        }
        if self.gift.ownerId == nil {
            let supply = self.gift.isLimited
                ? (self.gift.remainingSupply == 0 ? "sold out" : "\(self.gift.remainingSupply.formatted()) of \(self.gift.totalIssued.formatted()) left")
                : "unlimited"
            return "\(supply) · upgrade \(self.gift.upgradeCostStars.formatted())"
        }
        return "regular · upgrade \(self.gift.upgradeCostStars.formatted())"
    }

    var body: some View {
        HStack(spacing: 12) {
            GiftCardView(gift: self.gift, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(self.gift.title)
                        .font(.body.weight(.semibold))
                    if self.gift.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    if self.gift.isHidden {
                        Image(systemName: "eye.slash")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Text(self.subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            StarsLabel(value: self.gift.priceStars, font: .callout)
        }
        .padding(.vertical, 2)
    }
}

struct AttributeEditorRow: View {
    @Binding var attribute: GiftAttribute

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(self.attribute.kind.title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text(self.attribute.rarityLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            TextField("Name", text: self.$attribute.name)
            Stepper("Weight: \(self.attribute.rarityPermille)‰", value: self.$attribute.rarityPermille, in: 0 ... 1000, step: 5)
            if self.attribute.kind == .backdrop {
                HStack {
                    Circle()
                        .fill(Color(hue: self.attribute.hue, saturation: 0.7, brightness: 0.85))
                        .frame(width: 18, height: 18)
                    Slider(value: self.$attribute.hue, in: 0 ... 1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
