import SwiftUI

/// Slot-machine roll over the attribute pools, decelerating into the precomputed
/// result, then a reveal burst. Nothing is charged until Apply.
struct UpgradeAnimationView: View {
    let run: UpgradeRun
    let onFinish: (Bool) -> Void

    private enum Phase {
        case rolling
        case reveal
    }

    // Tuning
    private let rollDuration: TimeInterval = 2.4
    private let initialStepsPerSecond: Double = 18
    private let deceleration: Double = 3     // steps/s² lost while rolling
    private let burstLifetime: TimeInterval = 1.4

    @State private var phase: Phase = .rolling
    @State private var start = Date()
    @State private var revealAt = Date.distantFuture

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TimelineView(.animation) { timeline in
                self.content(now: timeline.date)
            }
            VStack {
                PreviewBanner().padding(.top, 8)
                Spacer()
            }
        }
        .onAppear {
            self.start = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + self.rollDuration) {
                self.revealAt = Date()
                withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) {
                    self.phase = .reveal
                }
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let t = now.timeIntervalSince(self.start)
        let revealing = self.phase == .reveal
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                if revealing {
                    ParticleBurst(t: now.timeIntervalSince(self.revealAt), lifetime: self.burstLifetime, hue: self.run.result.displayHue)
                }
                GiftCardView(gift: revealing ? self.run.result : self.rollingGift(t: t), size: 220)
                    .scaleEffect(revealing ? 1.0 : 0.88 + 0.03 * sin(t * 12))
                    .rotation3DEffect(.degrees(revealing ? 0 : sin(t * 6) * 10), axis: (x: 0, y: 1, z: 0))
                    .shadow(color: Color(hue: self.run.result.displayHue, saturation: 0.8, brightness: 1).opacity(revealing ? 0.7 : 0.2), radius: revealing ? 40 : 12)
            }
            .frame(height: 300)

            VStack(spacing: 10) {
                ForEach(GiftAttributeKind.allCases) { kind in
                    let attribute = revealing ? self.run.result.attribute(kind) : self.rollingAttribute(kind, t: t)
                    HStack {
                        Text(kind.title)
                            .foregroundColor(.white.opacity(0.6))
                        Spacer()
                        Text(attribute?.name ?? "—")
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                        if revealing, let attribute = attribute {
                            Text(attribute.rarityLabel)
                                .monospacedDigit()
                                .foregroundColor(.yellow)
                        }
                    }
                    .font(.body)
                }
                if revealing, let serial = self.run.result.serialNumber {
                    Text(self.run.result.totalIssued > 0 ? "#\(serial) of \(self.run.result.totalIssued.formatted())" : "#\(serial)")
                        .font(.headline.monospacedDigit())
                        .foregroundColor(.white)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 32)

            Spacer()

            if revealing {
                VStack(spacing: 10) {
                    Button {
                        self.onFinish(true)
                    } label: {
                        HStack {
                            Text("Apply")
                            StarsLabel(value: self.run.before.upgradeCostStars, font: .headline)
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Discard") { self.onFinish(false) }
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Text("Rolling…")
                    .foregroundColor(.white.opacity(0.6))
                    .padding(.bottom, 60)
            }
        }
    }

    /// Integral of a linearly decelerating step rate: steps(t) = v0·t − ½·a·t²
    private func stepIndex(t: TimeInterval, offset: Int) -> Int {
        let clamped = min(max(0, t), self.rollDuration)
        let steps = self.initialStepsPerSecond * clamped - 0.5 * self.deceleration * clamped * clamped
        return Int(steps) + offset
    }

    private func rollingAttribute(_ kind: GiftAttributeKind, t: TimeInterval) -> GiftAttribute? {
        let options = self.run.pools.filter { $0.kind == kind }
        guard !options.isEmpty else { return nil }
        let offset: Int
        switch kind {
        case .model: offset = 0
        case .backdrop: offset = 3
        case .pattern: offset = 7
        }
        return options[self.stepIndex(t: t, offset: offset) % options.count]
    }

    private func rollingGift(t: TimeInterval) -> SyntheticGift {
        var gift = self.run.before
        gift.isUpgraded = true
        gift.serialNumber = nil
        gift.attributes = GiftAttributeKind.allCases.compactMap { self.rollingAttribute($0, t: t) }
        return gift
    }
}

struct ParticleBurst: View {
    let t: TimeInterval
    let lifetime: TimeInterval
    let hue: Double

    private let count = 48

    var body: some View {
        Canvas { ctx, size in
            guard self.t >= 0, self.t < self.lifetime else { return }
            let cx = Double(size.width) / 2
            let cy = Double(size.height) / 2
            ctx.opacity = max(0, 1 - self.t / self.lifetime)
            for i in 0 ..< self.count {
                let angle = Double(i) / Double(self.count) * 2 * .pi + Double(i % 3) * 0.13
                let speed = 140 + Double((i * 37) % 90)
                let distance = speed * self.t
                let x = cx + cos(angle) * distance
                let y = cy + sin(angle) * distance + 70 * self.t * self.t
                let r = 2.5 + Double(i % 4)
                let h = (self.hue + Double(i % 5) * 0.03).truncatingRemainder(dividingBy: 1)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                    with: .color(Color(hue: h, saturation: 0.6, brightness: 1))
                )
            }
        }
        .frame(width: 380, height: 380)
        .allowsHitTesting(false)
    }
}
