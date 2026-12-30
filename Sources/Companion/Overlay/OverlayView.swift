import AppKit
import SwiftUI
import Observation
import CompanionCore

/// what the overlay draws, as plain values: built from the live `coordinator` or from `overlaypreview`.
struct OverlayContent: Equatable {
    var goal: GoalProgress?
    var suggestion: BuildSuggestion?
    var nextIconURL: URL?
    var thenIconURL: URL?
    /// enemy physical share 0…1; nil hides the damage module.
    var adShare: Double?
    var spike: SpikeAlert?
    /// Enemy jungler activity and map evidence can have different timestamps.
    var jungler: JunglerStatus?
    var guide: LaneGuide?
    var plan: TeamBuildPlan?
    var pickupDuration: Int?
    /// howling abyss only; empty hides the module.
    var augments: [AramAugment] = []
    /// Item value comparison for Tab and death.
    var goldLead: GoldLead?
    var shopping: [String] = []
    var purchaseStatus: String?
    var source: String?
    var comparison: String?
    var insights: MatchInsights?
    var liveComparison: String?
    var pace: LivePace?
    var spells = [MatchRow]()
    var tip: CoachingTip?
    var timers = [BuffReading]()
    var soul: String?
    var nextLabel: String?
    var partIcons = [URL]()
    var jungleIcon: URL?
    var language = "en"
    var report: String?

    var isEmpty: Bool {
        timers.isEmpty && insights == nil && goal == nil && suggestion == nil && adShare == nil && spike == nil && jungler == nil && augments.isEmpty
    }
}

/// a pop-up that shows on its own row (without the rest of the hud) and disappears after `duration`.
enum OverlayAlert: Hashable, Sendable {
    case nextBuy, spike, jungler, goal
}

/// one running alert: `token` changes on every re-fire, so its countdown line restarts.
struct AlertTimer: Equatable, Sendable {
    var token: Int
    var start: Date
    var duration: TimeInterval
}

/// mutable overlay state the controller drives; the view only reads it.
@MainActor @Observable
final class OverlayState {
    var content = OverlayContent()
    var moment = OverlayMoment.tab
    var preset = OverlayPreset.standard
    var choices: [String:Bool] = [:]
    var opacity = 0.86
    var order: [OverlayModule] = []
    /// visible (smart fade); the panel sits at alpha 0 otherwise.
    var active = false
    /// the whole hud (tab held, dead, preview); otherwise only the running alerts are drawn.
    var full = false
    var pinned: Set<OverlayModule> = []
    var temporaryPin: OverlayModule?
    @ObservationIgnored var freeBounds = [OverlayModule: CGRect]()
    @ObservationIgnored var bounds = [OverlayModule: CGRect]()
    @ObservationIgnored var buffBounds = [Crest: CGRect]()
    var alerts: [OverlayAlert: AlertTimer] = [:]
    /// The current moment allows the item value card.
    var showGold = false
    var rails = OverlayRails()
    /// the settings preview closes at this time; the hud shows a draining bar until then.
    var previewEndsAt: Date?

    /// the rows to draw, in order. one keyed list for both modes, so a row that stays (an alert when tab is
    /// pressed or released) keeps its identity and only moves, while the others fade in or out around it.
    func available(_ module: OverlayModule) -> Bool {
        let c = content
        switch module {
        case .coaching: return c.tip != nil && (moment != .dead || c.insights?.lastDeath != nil)
        case .pace: return c.pace != nil
        case .spells: return !c.spells.isEmpty
        case .insights: return c.insights != nil
        case .timers: return !c.timers.isEmpty || (moment == .tab && c.pickupDuration != nil)
        case .vision: return c.guide != nil && moment != .dead
        case .defense: return c.plan?.equipment.isEmpty == false
        case .goal: return c.goal != nil
        case .nextBuy:
            // Explain missing inventory in lane. Avoid duplicating the same
            // message on the components card in the shop.
            return c.suggestion != nil || (c.purchaseStatus != nil &&
                (moment == .alive || !moment.includes(.shopping, preset: preset, pins: momentPins, custom: choices)))
        case .shopping: return !c.shopping.isEmpty
        case .augments: return !c.augments.isEmpty
        case .damage: return c.adShare != nil || c.plan != nil
        case .spike: return c.spike != nil
        // The coordinator uses nil for disabled/unsupported, .noReport for a quiet game.
        case .jungler: return c.jungler != nil
        case .gold: return c.goldLead != nil || c.comparison != nil
        }
    }

    /// Heights at 1× include padding and the inter-card gap. Reserve wrapped
    /// lines only where the card allows them. A short reset or a single timer
    /// should not shrink the opposite side to fit rows that are absent.
    var cardHeights: [OverlayModule: CGFloat] {
        var sizes = [OverlayModule: CGFloat]()
        sizes[.vision] = content.guide?.overlayHeight
        if let plan = content.plan { sizes[.defense] = CGFloat(58 + 20 * plan.equipment.count) }
        // Reserve the jungler cue line even between sightings.
        sizes[.jungler] = 64
        sizes[.gold] = (content.goldLead == nil ? 0 : 76) + (content.comparison == nil ? 0 : 54)
        sizes[.shopping] = CGFloat(26 + 19 * ((content.shopping.first?.hasPrefix("Buy now:") == true ? 2 : 0) + content.shopping.count + (content.source == nil ? 0 : 1)))
        let controls = content.pickupDuration != nil ? 40 : 0
        let rows = content.timers.isEmpty ? 0 : 40 + 20 * content.timers.count
        sizes[.timers] = moment == .dead ? 56 : CGFloat(controls + rows + (content.soul == nil ? 0 : 20))
        sizes[.nextBuy] = moment == .shop ? 110 : (moment == .alive && content.report != nil ? 103 : 64)
        sizes[.shopping] = (sizes[.shopping] ?? 100) + (content.partIcons.isEmpty ? 22 : 46)
        sizes[.insights] = 100
        return sizes
    }

    var layoutReference: Set<OverlayModule> {
        var availableCards = Set(OverlayModule.allCases.filter { available($0) })
        if content.pickupDuration != nil { availableCards.insert(.timers) }
        var pins = pinned
        if let temporaryPin { pins.insert(temporaryPin) }
        return OverlayModule.layoutReference(preset: preset, pinned: pins, available: availableCards)
    }

    var availableCards: Set<OverlayModule> {
        var allowed = Set(OverlayModule.allCases.filter { available($0) })
        if moment == .dead && content.timers.isEmpty { allowed.remove(.timers) }
        return allowed
    }

    var momentPins: Set<OverlayModule> {
        moment.pins(lane: pinned, temporary: temporaryPin)
    }

    var visibleCards: [OverlayModule] {
        return moment.cards(preset: preset, ordered: order, pins: momentPins, available: availableCards,
                            custom: choices, alert: content.spike != nil && moment == .alive)
    }

}

/// the league-style hud stack: goal badge · next buy · augments (aram) · enemy damage · spike row · jungler line ·
/// item gold. in alert mode only the running alerts show, in the order they arrived, each with a countdown line.
struct OverlayView: View {
    let state: OverlayState
    let opposite: Bool
    var overrideScale: CGFloat?
    private var stack: OverlayRails.Stack {
        var stack = opposite ? state.rails.opposite : state.rails.main
        if let overrideScale { stack.scale = overrideScale }
        return stack
    }
    private var alignment: Alignment { OverlayController.alignment(stack.anchor) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    typealias Module = OverlayModule

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 1) }

    var body: some View {
        let k = stack.scale
        let content = state.content
        let list = stack.cards
        VStack(alignment: horizontal, spacing: 6 * k) {
            ForEach(list, id: \.self) { module in
                row(module, content)
                    // resolve the row's geometry as one unit: otherwise each text and image animates its own
                    // frame when the row moves, and the titles trail behind the card.
                    .geometryGroup()
                    .overlay(alignment: .topTrailing) {
                        if state.temporaryPin == module {
                            Image(systemName: "pin.fill").foregroundStyle(LeagueTheme.gold)
                                .font(.system(size: 11 * k)).offset(x: 4 * k, y: -4 * k)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("hud-panel")) } action: { rect in
                        state.bounds[module] = rect
                    }
                    .transition(transition(k))
            }
            if !opposite, state.full, let end = state.previewEndsAt {
                PreviewTimer(end: end, total: OverlayController.previewDuration)
            }
        }
        .frame(width: LeagueTheme.moduleWidth * k)
        .environment(\.hudScale, k)
        .environment(\.hudOpacity, state.opacity)
        .animation(spring, value: list)
        .animation(spring, value: content.suggestion?.next.id)
        .padding(OverlayLayout.shadowPadding * k)
        // Use the normal window compositor. A single offscreen Metal texture
        // for the whole stack can go stale across fullscreen surface changes.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .coordinateSpace(name: "hud-panel")
        .overlayPreferenceValue(CountdownSpots.self) { spots in
            GeometryReader { proxy in
                ForEach(spots, id: \.timer.token) { spot in
                    let r = proxy[spot.bounds]
                    CountdownBar(timer: spot.timer, color: spot.color, k: k)
                        .frame(width: max(r.width - 12 * k, 0), height: 2 * k)
                        .position(x: r.midX, y: r.maxY - 4 * k)
                        .transition(.opacity)
                }
            }
            .animation(spring, value: spots.map(\.timer.token))
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .environment(\.locale,Locale(identifier:content.language))
    }

    @ViewBuilder
    func row(_ module: Module, _ c: OverlayContent) -> some View {
        switch module {
        case .vision:
            if let guide = c.guide { LaneGuideCard(guide: guide) }
        case .coaching:
            if let tip = c.tip { CoachingCard(tip: tip) }
        case .pace:
            if let pace = c.pace { PaceCard(pace: pace) }
        case .spells:
            SpellLoadouts(players: c.spells)
        case .timers:
            VStack(spacing: 4 * stack.scale) {
                if state.moment == .tab, let duration = c.pickupDuration {
                    HStack(spacing: 6 * stack.scale) {
                        ForEach(Crest.allCases, id: \.self) { crest in
                            let dropped = c.timers.contains { $0.pickup && $0.label.hasPrefix(crest.rawValue) }
                            let clock = String(format: "%d:%02d", duration / 60, duration % 60)
                            GameLabel(crest.rawValue + (dropped ? " · Taken" : " + " + clock))
                                .font(LeagueTheme.body(12 * stack.scale, .semibold))
                                .foregroundStyle(crest == .red ? LeagueTheme.red : LeagueTheme.teal)
                                .frame(maxWidth: .infinity)
                                .padding(7 * stack.scale)
                                .leaguePanel(scale: stack.scale)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("hud-panel")) } action: { rect in
                                    state.buffBounds[crest] = rect
                                }
                        }
                    }
                }
                if state.moment == .dead {
                    if let first = c.timers.first(where: { ["Dragon","Elder","Baron"].contains($0.label) }) {
                        GameLabel(first.label + " · " + first.clock)
                            .font(LeagueTheme.body(12 * stack.scale)).foregroundStyle(LeagueTheme.gold)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8 * stack.scale)
                            .leaguePanel(scale: stack.scale)
                    }
                } else if !c.timers.isEmpty { BuffTimerCard(readings: c.timers, soul: c.soul) }
            }
        case .insights:
            if let insights = c.insights {
                MatchInsightsCard(insights: insights, comparison: c.liveComparison, shopping: state.moment == .shop, showLast: !stack.cards.contains(.coaching))
            }
        case .goal:
            if let goal = c.goal {
                GoalBadge(progress: goal).alertCountdown(countdown(.goal), color: GoalBadge.color(goal.state))
            }
        case .nextBuy:
            if let s = c.suggestion {
                VStack(alignment: .leading, spacing: 4 * stack.scale) {
                    HStack {
                        Text(state.moment == .shop ? "Shop · Next buy" : "Next buy")
                            .leagueLabel(scale: stack.scale, color: LeagueTheme.gold, size: 11)
                        Spacer()
                        GameLabel(s.costRemaining == 0 ? "✓ Ready" : "\(s.costRemaining)g left")
                            .foregroundStyle(s.costRemaining == 0 ? LeagueTheme.teal : LeagueTheme.gold)
                            .font(LeagueTheme.body(12 * stack.scale, .medium))
                    }
                    HStack(spacing:6 * stack.scale) {
                        if let url = c.nextIconURL { ItemIcon(url:url,size:21 * stack.scale,itemName:c.nextLabel ?? s.next.name) }
                        Text(c.nextLabel ?? s.next.name).font(LeagueTheme.title(14 * stack.scale, .semibold)).lineLimit(1)
                    }
                    if state.moment == .alive, let report = c.report {
                        Text(report).font(LeagueTheme.body(12 * stack.scale)).foregroundStyle(LeagueTheme.text)
                            .fixedSize(horizontal:false, vertical:true).lineLimit(2)
                    }
                    if state.moment == .shop, let why = c.plan?.why ?? s.reasons.first {
                        GameLabel(why).font(LeagueTheme.body(12 * stack.scale)).lineLimit(2)
                    }
                }
                .foregroundStyle(LeagueTheme.text)
                .padding(8 * stack.scale)
                .leaguePanel(scale: stack.scale)
            } else if let status = c.purchaseStatus {
                VStack(alignment: .leading, spacing: 4 * stack.scale) {
                    Text("Next buy").leagueLabel(scale: stack.scale, color: LeagueTheme.gold, size: 11)
                    GameLabel(status).font(LeagueTheme.body(12 * stack.scale)).lineLimit(2)
                }
                .foregroundStyle(LeagueTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8 * stack.scale)
                .leaguePanel(scale: stack.scale)
            }
        case .augments:
            AugmentsCard(augments: c.augments)
        case .defense:
            if let plan = c.plan { EquipmentCard(plan: plan) }
        case .damage:
            if let plan = c.plan { TeamPlanCard(plan: plan) }
            else if let ad = c.adShare { DamageMix(adShare: ad) }
        case .spike:
            if let spike = c.spike {
                Text(spike.text)
                    .font(LeagueTheme.body(12 * stack.scale, .semibold))
                    .foregroundStyle(spike.text.hasPrefix("⚠") ? LeagueTheme.red : LeagueTheme.teal)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8 * stack.scale).leaguePanel(scale: stack.scale)
            }
        case .jungler:
            if let jungler = c.jungler {
                HStack(spacing:4) {
                    if let url = c.jungleIcon { ItemIcon(url:url,size:22 * stack.scale,itemName:jungler.champion) }
                    JunglerRow(status: jungler)
                }.alertCountdown(countdown(.jungler), color: LeagueTheme.muted)
            }
        case .shopping:
            VStack(alignment: .leading, spacing: 3 * stack.scale) {
                if let gold = c.insights?.gold {
                    Text("Shopping · \(gold)g").font(LeagueTheme.title(14 * stack.scale)).foregroundStyle(LeagueTheme.gold)
                }
                if !c.partIcons.isEmpty {
                    HStack(spacing:4) {
                        ForEach(Array(c.partIcons.enumerated()),id:\.offset) { part in
                            ItemIcon(url:part.element,size:19 * stack.scale)
                        }
                    }
                }
                ForEach(Array(c.shopping.enumerated()), id: \.offset) { line in
                    GameLabel(line.element).font(.system(size: 12 * stack.scale, weight: .medium))
                        .lineLimit(line.element.hasPrefix("Buy now:") ? 3 : 1)
                }
                if let source = c.source {
                    GameLabel(source).foregroundStyle(LeagueTheme.muted)
                        .font(.system(size: 12 * stack.scale)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8 * stack.scale)
            .leaguePanel(scale: stack.scale)
        case .gold:
            if let gold = c.goldLead { GoldLeadCard(lead: gold) }
            if let comparison = c.comparison {
                Text(comparison).font(.system(size: 12 * stack.scale)).lineLimit(2)
                    .padding(8 * stack.scale).leaguePanel(scale: stack.scale)
            }
        }
    }

    /// the countdown line shows only while the row is up because of its alert; in the full hud it stays put.
    private func countdown(_ alert: OverlayAlert) -> AlertTimer? {
        state.full ? nil : state.alerts[alert]
    }

    /// rows slide in from the screen edge they are pinned to and fade; reduce motion keeps the fade only.
    private func transition(_ k: CGFloat) -> AnyTransition {
        if reduceMotion { return .opacity }
        let dx: CGFloat = alignment.horizontal == .leading ? -18 * k : alignment.horizontal == .center ? 0 : 18 * k
        let dy: CGFloat = alignment.horizontal == .center ? -8 * k : 0
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: dx, y: dy)),
                           removal: .opacity.combined(with: .offset(x: dx * 0.6, y: dy * 0.6)))
    }

    private var horizontal: HorizontalAlignment {
        switch alignment.horizontal {
        case .leading: .leading
        case .center: .center
        default: .trailing
        }
    }
}

/// a thin line along the bottom edge of an alert row that runs down until the alert disappears.
/// the run-down is a core animation on its own layer: animating it in swiftui redrew the whole hud (panels, shadows,
/// filters) every frame for the alert's lifetime.
private struct CountdownBar: View {
    let timer: AlertTimer
    let color: Color
    let k: CGFloat

    var body: some View {
        CountdownLine(timer: timer, color: NSColor(color.opacity(0.85)))
            .accessibilityHidden(true)
    }
}

private struct CountdownLine: NSViewRepresentable {
    let timer: AlertTimer
    let color: NSColor

    func makeNSView(context: Context) -> CountdownLineView { CountdownLineView() }

    func updateNSView(_ view: CountdownLineView, context: Context) {
        view.configure(start: timer.start, duration: timer.duration, color: color)
    }
}

final class CountdownLineView: NSView {
    private let bar = CALayer()
    private var start: Date?
    private var duration: TimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        bar.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer?.addSublayer(bar)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(start: Date, duration: TimeInterval, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.backgroundColor = color.cgColor
        CATransaction.commit()
        guard start != self.start || duration != self.duration else { return }
        self.start = start
        self.duration = duration
        restart()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.bounds = CGRect(origin: .zero, size: bounds.size)
        bar.position = CGPoint(x: 0, y: bounds.midY)
        bar.cornerRadius = bounds.height / 2
        CATransaction.commit()
    }

    /// runs from what is left (tab pressed and released mid-alert resumes, not restarts) down to empty.
    private func restart() {
        guard let start else { return }
        let remaining = max(start.addingTimeInterval(duration).timeIntervalSinceNow, 0)
        let from = duration > 0 ? remaining / duration : 0
        bar.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.transform = CATransform3DMakeScale(0, 1, 1)
        CATransaction.commit()
        guard remaining > 0 else { return }
        let run = CABasicAnimation(keyPath: "transform.scale.x")
        run.fromValue = from
        run.toValue = 0
        run.duration = remaining
        run.timingFunction = CAMediaTimingFunction(name: .linear)
        bar.add(run, forKey: "countdown")
    }
}

/// where a row's countdown line goes. the lines are drawn outside the hud's `drawingGroup` (a native layer can't
/// render inside a flattened metal layer), so each row only reports its bounds and the line is placed over it.
struct CountdownSpot {
    let timer: AlertTimer
    let color: Color
    let bounds: Anchor<CGRect>
}

struct CountdownSpots: PreferenceKey {
    static let defaultValue: [CountdownSpot] = []
    static func reduce(value: inout [CountdownSpot], nextValue: () -> [CountdownSpot]) { value += nextValue() }
}

private extension View {
    func alertCountdown(_ timer: AlertTimer?, color: Color) -> some View {
        anchorPreference(key: CountdownSpots.self, value: .bounds) { anchor in
            timer.map { [CountdownSpot(timer: $0, color: color, bounds: anchor)] } ?? []
        }
    }
}

/// panel geometry shared by the view and the controller.
enum OverlayLayout {
    /// transparent margin around the modules so shadows and the spike slide are not clipped.
    static let shadowPadding: CGFloat = 14
}


/// "preview closes in 4s" with a thin bar that drains over the preview's length.
private struct PreviewTimer: View {
    let end: Date
    let total: Duration
    @Environment(\.hudScale) private var k

    var body: some View {
        let seconds = Double(total.components.seconds)
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            VStack(spacing: 4 * k) {
                Text("Preview closes in \(Int(left.rounded(.up)))s")
                    .font(LeagueTheme.body(11 * k, .semibold))
                    .foregroundStyle(LeagueTheme.muted)
                    .monospacedDigit()
                Capsule().fill(LeagueTheme.navyDeep)
                    .frame(height: 3 * k)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(LeagueTheme.gold).frame(width: g.size.width * (left / seconds))
                        }
                    }
            }
            .padding(.horizontal, 10 * k)
            .padding(.vertical, 6 * k)
            .frame(maxWidth: .infinity)
            .leaguePanel(scale: k, shadow: false)
        }
    }
}
