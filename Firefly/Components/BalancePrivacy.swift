import SwiftUI

/// Whether balances should be concealed right now: either the user hid them, or the app isn't
/// active, so the app switcher never shows them.
@propertyWrapper
struct BalancesConcealed: DynamicProperty {
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false
    @Environment(\.scenePhase) private var scenePhase

    var wrappedValue: Bool {
        amountHidden || scenePhase != .active
    }
}

/// Small eye that hides or shows every balance in the app. It sits beside the figures it hides
/// rather than in the toolbar, where its glass platter would outweigh them.
struct HideBalancesButton: View {
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false

    var body: some View {
        Button {
            withAnimation(.snappy) { amountHidden.toggle() }
        } label: {
            Image(systemName: amountHidden ? "eye.slash.fill" : "eye.fill")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: amountHidden)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // A full-size tap target that only takes up the glyph's space in the layout
        .padding(-14)
        .accessibilityLabel(amountHidden ? "Show Balances" : "Hide Balances")
        .sensoryFeedback(.impact(weight: .light), trigger: amountHidden)
    }
}

/// A balance that dissolves into drifting specks while balances are hidden, and condenses back
/// when they're shown. The specks always cover the same width, so they don't hint at the amount.
///
/// Style it from outside like a `Text` (font, line limit), except for the colour: the specks
/// aren't drawn by SwiftUI, so they can't pick up a foreground style.
struct BalanceText: View {
    let text: String
    var color = Color.primary
    var alignment: HorizontalAlignment = .leading
    /// Tapping a hidden balance shows it for a few seconds. Turn off inside links and buttons.
    var tapToPeek = true
    /// Shows the balance even though balances are hidden, for a peek the container controls.
    var isPeeking = false

    @BalancesConcealed private var concealed
    @AppStorage(UserDefaultKeys.amountHidden) private var amountHidden = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var tapPeeking = false
    @State private var origin = Self.defaultOrigin
    @State private var size = CGSize.zero

    /// How long a peeked balance stays visible.
    static let peekDuration = Duration.seconds(4)
    /// Where the wave starts when the eye button sets it off, rather than a tap on the number.
    private static let defaultOrigin = UnitPoint.topTrailing

    private var isHidden: Bool {
        // Peeking never applies while the app is inactive
        concealed && !(scenePhase == .active && (isPeeking || tapPeeking))
    }

    var body: some View {
        DissolvingText(
            text: text,
            color: color,
            alignment: alignment,
            origin: origin,
            reveal: isHidden ? 0 : 1
        )
        // Leaving the app hides at once, so the app switcher's snapshot can't catch the number
        .animation(scenePhase == .active ? .easeInOut(duration: 0.8) : nil, value: isHidden)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .contentShape(.rect)
            .gesture(peekGesture, isEnabled: tapToPeek && amountHidden)
            .sensoryFeedback(.impact(weight: .light), trigger: tapPeeking) { _, peeking in peeking }
            .task(id: tapPeeking) {
                guard tapPeeking else { return }
                try? await Task.sleep(for: Self.peekDuration)
                if !Task.isCancelled {
                    tapPeeking = false
                }
            }
            .onChange(of: amountHidden) {
                origin = Self.defaultOrigin
                tapPeeking = false
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isHidden ? Text("Balance hidden") : Text(text))
            .accessibilityActions {
                if tapToPeek, isHidden {
                    Button("Show Balance") { tapPeeking = true }
                }
            }
    }

    private var peekGesture: some Gesture {
        SpatialTapGesture().onEnded { tap in
            if size.width > 0, size.height > 0 {
                origin = UnitPoint(x: tap.location.x / size.width, y: tap.location.y / size.height)
            }
            tapPeeking.toggle()
        }
    }
}

// MARK: - Effect

/// Draws one frame of the change between number and dust. `reveal` runs from 0 (all dust) to
/// 1 (all number) as a soft-edged wave spreading from `origin`.
private struct DissolvingText: View, Animatable {
    let text: String
    let color: Color
    let alignment: HorizontalAlignment
    let origin: UnitPoint
    var reveal: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var seed = UInt64.random(in: 0 ... UInt64(UInt32.max))

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        DissolveLayout(reveal: reveal, isTrailing: alignment == .trailing) {
            Text(text)
                .opacity(reduceMotion ? reveal : 1)
                .mask {
                    if reduceMotion {
                        Rectangle()
                    } else {
                        WaveMask(origin: origin, reveal: reveal)
                    }
                }

            // Sizes the dust: the same digits whatever the real amount is
            Text(verbatim: "888,888")
                .hidden()
                .overlay {
                    if reveal < 1 {
                        dust
                    }
                }
                .allowsHitTesting(false)
        }
        .foregroundStyle(color)
    }

    @ViewBuilder
    private var dust: some View {
        if reduceMotion {
            SpeckCanvas(seed: seed, wave: nil)
                .opacity(1 - reveal)
        } else {
            DustEmitter(color: color, origin: origin, reveal: reveal)
            if reveal > 0 {
                SpeckCanvas(seed: seed) { Wave(origin: origin, reveal: reveal, size: $0) }
            }
        }
    }
}

/// Lays the number and the dust over each other, taking the width of whichever is showing.
private nonisolated struct DissolveLayout: Layout {
    let reveal: Double
    let isTrailing: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let number = subviews[0].sizeThatFits(proposal)
        let dust = subviews[1].sizeThatFits(proposal)
        return CGSize(
            width: dust.width + (number.width - dust.width) * reveal,
            height: max(number.height, dust.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for subview in subviews {
            subview.place(
                at: CGPoint(x: isTrailing ? bounds.maxX : bounds.minX, y: bounds.midY),
                anchor: isTrailing ? .trailing : .leading,
                proposal: proposal
            )
        }
    }
}

/// How far the wave has spread, shared by the number's mask and the dust so they stay in step.
private struct Wave {
    static let softness: CGFloat = 44

    let center: CGPoint
    let front: CGFloat

    init(origin: UnitPoint, reveal: Double, size: CGSize) {
        center = CGPoint(x: origin.x * size.width, y: origin.y * size.height)
        let farthest = hypot(
            max(center.x, size.width - center.x),
            max(center.y, size.height - center.y)
        )
        front = (farthest + Self.softness) * reveal
    }

    /// 0 where it's still dust, 1 where the number has fully formed.
    func progress(at point: CGPoint) -> Double {
        let distance = hypot(point.x - center.x, point.y - center.y)
        return min(max((front - distance) / Self.softness, 0), 1)
    }
}

private struct WaveMask: View {
    let origin: UnitPoint
    let reveal: Double

    var body: some View {
        GeometryReader { proxy in
            let wave = Wave(origin: origin, reveal: reveal, size: proxy.size)
            if wave.front > 0 {
                RadialGradient(
                    stops: [
                        .init(color: .black, location: max(0, 1 - Wave.softness / wave.front)),
                        .init(color: .clear, location: 1),
                    ],
                    center: origin,
                    startRadius: 0,
                    endRadius: wave.front
                )
                // Early on the front is narrower than its own soft edge; fade it in
                .opacity(min(1, wave.front / Wave.softness))
            }
        }
    }
}

/// Shared by the emitter and the specks drawn around it, so they look alike.
private enum Dust {
    static let areaPerSpeck: CGFloat = 4.5
    static let maxSpecks = 1_200

    /// Specks live where the digits are, not in the line's empty top and bottom.
    static func area(in line: CGRect) -> CGRect {
        line.insetBy(dx: 0, dy: line.height * 0.14)
    }

    static func speckCount(in area: CGRect) -> Int {
        min(maxSpecks, Int(area.width * area.height / areaPerSpeck))
    }
}

/// The drifting dust. Core Animation runs the particles in the system's own render process, so
/// the app does no work per frame while balances stay hidden.
private struct DustEmitter: UIViewRepresentable {
    let color: Color
    let origin: UnitPoint
    let reveal: Double

    func makeUIView(context _: Context) -> DustEmitterView {
        DustEmitterView()
    }

    func updateUIView(_ view: DustEmitterView, context: Context) {
        view.update(color: color.resolve(in: context.environment).cgColor, origin: origin, reveal: reveal)
    }
}

private final class DustEmitterView: UIView {
    override static var layerClass: AnyClass {
        CAEmitterLayer.self
    }

    private static let lifetime: Float = 1.6
    /// One white speck, tinted by the emitter cell's colour.
    private static let speck: CGImage? = {
        let size = CGSize(width: 1.3, height: 1.3)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }.cgImage
    }()

    private var color = UIColor.label.cgColor
    private var origin = UnitPoint.center
    private var reveal = 0.0
    private var emittedSize = CGSize.zero
    /// Clears the dust where the number has formed; the opposite of the number's `WaveMask`.
    private let waveMask = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        waveMask.type = .radial
        waveMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(color: CGColor, origin: UnitPoint, reveal: Double) {
        self.origin = origin
        self.reveal = reveal
        if color != self.color {
            self.color = color
            emittedSize = .zero
        }
        setNeedsLayout()
        layoutIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        // SwiftUI already animates `reveal`; implicit animations would lag behind it
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if bounds.size != emittedSize {
            emittedSize = bounds.size
            configureEmitter()
        }
        updateMask()
        CATransaction.commit()
    }

    private func configureEmitter() {
        guard let emitter = layer as? CAEmitterLayer else { return }
        let area = Dust.area(in: bounds)

        let cell = CAEmitterCell()
        cell.contents = Self.speck
        cell.contentsScale = 3
        cell.color = color
        cell.lifetime = Self.lifetime
        cell.lifetimeRange = 0.6
        cell.birthRate = Float(Dust.speckCount(in: area)) / Self.lifetime
        cell.scale = 0.77
        cell.scaleRange = 0.23
        cell.velocity = 4
        cell.velocityRange = 3
        cell.emissionRange = 2 * .pi
        cell.alphaSpeed = -1 / Self.lifetime

        emitter.emitterShape = .rectangle
        emitter.emitterMode = .surface
        emitter.emitterPosition = CGPoint(x: area.midX, y: area.midY)
        emitter.emitterSize = area.size
        emitter.emitterCells = [cell]
    }

    private func updateMask() {
        let wave = Wave(origin: origin, reveal: reveal, size: bounds.size)
        guard wave.front > 0 else {
            layer.mask = nil
            return
        }
        // Larger than the view, since specks drift past its edges
        let frame = bounds.insetBy(dx: -16, dy: -16)
        let center = CGPoint(
            x: (wave.center.x - frame.minX) / frame.width,
            y: (wave.center.y - frame.minY) / frame.height
        )
        waveMask.frame = frame
        waveMask.startPoint = center
        waveMask.endPoint = CGPoint(
            x: center.x + wave.front / frame.width,
            y: center.y + wave.front / frame.height
        )
        waveMask.locations = [NSNumber(value: max(0, 1 - Wave.softness / wave.front)), 1]
        layer.mask = waveMask
    }
}

/// Specks drawn by the app itself: the ones thrown outwards along the edge of a passing wave,
/// or, without a wave, a still patch for Reduce Motion. Never on screen for long while moving.
private struct SpeckCanvas: View {
    /// Room around the number for specks to scatter into.
    private static let bleed: CGFloat = 20
    /// Specks are drawn in a few groups of equal opacity, which is far cheaper than one by one.
    private static let opacityLevels = 5

    let seed: UInt64
    let wave: ((CGSize) -> Wave)?

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .padding(-Self.bleed)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let line = CGRect(origin: .zero, size: size).insetBy(dx: Self.bleed, dy: Self.bleed)
        let area = Dust.area(in: line)
        guard area.width > 0, area.height > 0 else { return }

        let wave = wave?(line.size)
        var levels = [Path](repeating: Path(), count: Self.opacityLevels)

        for index in 0..<Dust.speckCount(in: area) {
            var random = SpeckRandom(seed: seed &+ UInt64(index))
            let start = CGPoint(
                x: random.next() * area.width,
                y: random.next() * area.height + (area.minY - line.minY)
            )
            let side = 0.7 + random.next() * 0.6
            var point = CGPoint(x: line.minX + start.x, y: line.minY + start.y)
            var opacity = 0.7

            if let wave {
                // Fades in as the wave arrives and out as it leaves, pushed outwards meanwhile
                let formed = wave.progress(at: start)
                let distance = max(hypot(start.x - wave.center.x, start.y - wave.center.y), 1)
                let push = formed * (8 + random.next() * 14)
                point.x += (start.x - wave.center.x) / distance * push
                point.y += (start.y - wave.center.y) / distance * push
                opacity = sin(formed * .pi) * (0.4 + random.next() * 0.6)
            }

            // To the nearest level, so specks the wave has passed drop out altogether
            let level = Int((opacity * Double(Self.opacityLevels)).rounded()) - 1
            guard level >= 0 else { continue }
            levels[min(level, Self.opacityLevels - 1)]
                .addRect(CGRect(x: point.x, y: point.y, width: side, height: side))
        }

        for (level, path) in levels.enumerated() {
            context.opacity = Double(level + 1) / Double(Self.opacityLevels)
            context.fill(path, with: .foreground)
        }
    }
}

/// Small repeatable random source (SplitMix64) giving values in 0..<1.
private struct SpeckRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9e37_79b9_7f4a_7c15
    }

    mutating func next() -> Double {
        state &+= 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        value ^= value >> 31
        return Double(value >> 11) / Double(1 << 53)
    }
}

#Preview {
    @Previewable @AppStorage(UserDefaultKeys.amountHidden) var hidden = false
    VStack(spacing: 32) {
        BalanceText(text: "¥1,768,755")
            .font(.largeTitle.bold())
        BalanceText(text: "¥0", color: .green)
            .font(.title2.bold())
        HideBalancesButton()
    }
    .padding(40)
}
