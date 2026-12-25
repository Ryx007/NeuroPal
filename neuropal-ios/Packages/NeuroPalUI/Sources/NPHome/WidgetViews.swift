import NPCore
import NPDay
import NPDayViews
import NPTheme
import NPTokens
import SwiftUI
import WidgetKit

// What the widgets show. The extension adds the timelines, the backgrounds
// and what the buttons do; the app's widget gallery (-NPScreen widgets) draws
// these same views.
//
// On a locked device (Lock Screen, StandBy) everything personal is hidden.
// `.privacySensitive()` only blanks text, so what is drawn (a state's shape,
// the gauge, a cover, a progress line, Pal's mood) is left out by hand
// whenever `redactionReasons` holds `.privacy`. The check-in buttons stay,
// without showing which one is chosen.

/// Everything a widget shows, from the shared container.
public struct HomeWidgetModel: Sendable {
    public var checkIn: CheckIn?
    public var since: Date?
    public var next: DayAnchor?
    public var later: [DayAnchor]
    public var reading: PalLogic.ReadingItem?
    public var cover: UIImage?
    public var appearance: Appearance
    public var now: Date
    /// False until the app was opened once: there is no day yet.
    public var started: Bool

    public init(day: DayData?, appearance: Appearance, reading: PalLogic.ReadingItem?, cover: UIImage? = nil, now: Date = Date()) {
        let d = day ?? .starter
        checkIn = d.currentCheckIn(now: now)
        since = d.stateSince(now: now)
        next = d.nextAnchor(now: now)
        later = d.anchorsAfterNext(now: now, limit: 3)
        self.reading = reading
        self.cover = cover
        self.appearance = appearance
        self.now = now
        started = day != nil
    }

    /// From the App Group: day.json, appearance.json, reading.json and its cover.
    public static func load(now: Date = Date()) -> HomeWidgetModel {
        let look = SharedContainer.read(JSONValue.self, from: ThemeStore.fileName).map { Tokens.normalizeAppearance($0) }
        let reading = ReadingSnapshot.load().map(PalLogic.ReadingItem.init)
        return HomeWidgetModel(day: DayFile.load(), appearance: look ?? .default, reading: reading,
                               cover: reading.flatMap { ReadingCover.saved(for: $0.id) }, now: now)
    }

    /// The same day a little later.
    public func at(_ date: Date, day: DayData?) -> HomeWidgetModel {
        HomeWidgetModel(day: day, appearance: appearance, reading: reading, cover: cover, now: date)
    }

    public var theme: NPTheme { NPTheme(appearance: appearance) }

    fileprivate var noAnchor: String { started ? "No more anchors today" : "Open NeuroPal once, then your day shows here." }
    fileprivate func spoken(_ a: DayAnchor) -> String {
        "Next anchor: \(a.title) at \(DayWords.clock(a, on: now)). \(DayWords.until(a, now: now))"
    }
}

/// How a check-in button behaves: the widget wraps the label in an App
/// Intent button (or a link for Overwhelmed), the gallery in a plain one.
public typealias WidgetCheckInAction = (NervousState, AnyView) -> AnyView

public enum WidgetFamilySize: Sendable { case small, medium }

private extension View {
    /// The words VoiceOver hears for a private part: what it says, or that it
    /// is hidden while the device is locked.
    func privateLabel(_ hidden: Bool, _ what: String, _ label: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(hidden ? "\(what), hidden while locked" : label)
    }
}

// MARK: - Check-in

public struct CheckInWidgetView: View {
    let model: HomeWidgetModel
    let size: WidgetFamilySize
    let action: WidgetCheckInAction
    @Environment(\.redactionReasons) private var redaction

    public init(model: HomeWidgetModel, size: WidgetFamilySize, action: @escaping WidgetCheckInAction) {
        self.model = model
        self.size = size
        self.action = action
    }

    public var body: some View {
        let theme = model.theme
        HStack(spacing: 16) {
            if size == .medium { beside.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
            VStack(spacing: 6) {
                ForEach(NervousState.allCases, id: \.self) { s in
                    action(s, AnyView(StateWidgetButton(state: s, chosen: model.checkIn?.state == s, theme: theme)))
                }
            }
            .frame(maxWidth: size == .medium ? 160 : .infinity)
        }
        .npThemeOverride(theme)
    }

    /// Pal and how it is; the next anchor under it.
    private var beside: some View {
        let theme = model.theme
        let hidden = redaction.contains(.privacy)
        let state = model.checkIn?.state
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                // His face follows the check-in, so on a locked device it is the calm one.
                PalFigure(pal: model.appearance.pal, palette: theme.palette, mood: hidden ? .okay : PalMood(state), size: 40)
                    .accessibilityHidden(true)
                Text(state.map { s in "\(s.label) since \((model.since ?? model.now).formatted(date: .omitted, time: .shortened))" }
                     ?? "How are you right now?")
                    .font(theme.font(.bodySemi, size: 14, relativeTo: .subheadline)).foregroundStyle(theme.onSurface)
                    .lineLimit(2)
                    .privacySensitive(state != nil)
                    .privateLabel(hidden && state != nil, "Check-in", state.map { "Checked in as \($0.label)" } ?? "How are you right now?")
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                if let a = model.next {
                    Text(a.title).font(theme.font(.bodySemi, size: 14, relativeTo: .subheadline)).foregroundStyle(theme.onSurface).lineLimit(1)
                    Text("At \(DayWords.clock(a, on: model.now))").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                } else {
                    Text(model.noAnchor).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).lineLimit(3)
                }
            }
            .privacySensitive(model.next != nil)
            .privateLabel(hidden && model.next != nil, "Next anchor", model.next.map(model.spoken) ?? model.noAnchor)
        }
    }
}

/// One check-in button: shape and word, the chosen one tinted and ticked.
private struct StateWidgetButton: View {
    let state: NervousState
    let chosen: Bool
    let theme: NPTheme
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        let on = chosen && !redaction.contains(.privacy)
        HStack(spacing: 8) {
            StateGlyph(state, color: on ? theme.selectedInk : theme.tint(state), size: 12)
            Text(state.label)
                .font(theme.font(on ? .bodySemi : .bodyMedium, size: 14, relativeTo: .subheadline))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) }
        }
        .foregroundStyle(on ? theme.selectedInk : theme.onSurface)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(on ? theme.selected : theme.surfaceContainer, in: theme.controlShape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state == .red ? "\(state.label). Opens the calming steps" : "Check in: \(state.label)")
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - Next anchor

public struct NextAnchorWidgetView: View {
    let model: HomeWidgetModel
    let size: WidgetFamilySize
    @Environment(\.redactionReasons) private var redaction

    public init(model: HomeWidgetModel, size: WidgetFamilySize) {
        self.model = model
        self.size = size
    }

    public var body: some View {
        let theme = model.theme
        HStack(alignment: .top, spacing: 16) {
            next.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if size == .medium && !model.later.isEmpty {
                later.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .npThemeOverride(theme)
    }

    @ViewBuilder private var next: some View {
        let theme = model.theme
        if let a = model.next {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    Text(DayWords.clock(a, on: model.now))
                        .font(theme.font(.displaySemi, size: 28, relativeTo: .title)).tracking(theme.displayTracking)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .privacySensitive()
                    Spacer(minLength: 4)
                    if !redaction.contains(.privacy) { // what kind it is says something too
                        Image(systemName: a.kind.symbol).font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 0)
                Text(a.title).font(theme.font(.bodySemi, size: 15, relativeTo: .subheadline)).lineLimit(2).privacySensitive()
                Text(DayWords.until(a, now: model.now)).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(2).minimumScaleFactor(0.9)
                    .privacySensitive()
            }
            .foregroundStyle(theme.onSurface)
            .privateLabel(redaction.contains(.privacy), "Next anchor", model.spoken(a))
        } else {
            Text(model.noAnchor).font(theme.font(.bodySemi, size: 15, relativeTo: .subheadline)).foregroundStyle(theme.onSurface)
                .frame(maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    private var later: some View {
        let theme = model.theme
        return VStack(alignment: .leading, spacing: 10) {
            Text("Later").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
            ForEach(model.later) { a in
                VStack(alignment: .leading, spacing: 0) {
                    Text(a.title).font(theme.font(.bodyMedium, size: 14, relativeTo: .subheadline)).foregroundStyle(theme.onSurface).lineLimit(1)
                    Text(DayWords.clock(a, on: model.now)).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                }
                .privacySensitive()
            }
        }
        .privateLabel(redaction.contains(.privacy), "Later",
                      "Later: " + model.later.map { "\($0.title) at \(DayWords.clock($0, on: model.now))" }.joined(separator: ", "))
    }
}

// MARK: - Continue reading

public struct ReadingWidgetView: View {
    let model: HomeWidgetModel
    let size: WidgetFamilySize
    @Environment(\.redactionReasons) private var redaction

    public init(model: HomeWidgetModel, size: WidgetFamilySize) {
        self.model = model
        self.size = size
    }

    public var body: some View {
        let theme = model.theme
        Group {
            if let r = model.reading {
                let hidden = redaction.contains(.privacy)
                let left = r.timeLeft ?? "\(Int((r.progress * 100).rounded())) % read"
                let row = size == .small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                row {
                    cover(r, hidden: hidden).frame(width: size == .small ? 48 : 92)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.title)
                            .font(theme.font(.displaySemi, size: size == .small ? 14 : 17, relativeTo: .headline))
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(size == .small ? 2 : 3)
                            .privacySensitive()
                        if size == .medium, let chapter = r.chapter {
                            Text(chapter).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).lineLimit(1).privacySensitive()
                        }
                        Spacer(minLength: 0)
                        Text(left).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).lineLimit(1).privacySensitive()
                        if size == .medium { line(hidden ? 0 : r.progress) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .privateLabel(hidden, "Continue reading", "Continue reading \(r.title). \(left)")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing open yet").font(theme.font(.displaySemi, size: 16, relativeTo: .headline)).foregroundStyle(theme.onSurface)
                    Text("Open a paper or a book in NeuroPal.").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .accessibilityElement(children: .combine)
            }
        }
        .npThemeOverride(theme)
    }

    /// The title stands on a drawn cover: on a locked device only its shape is left.
    @ViewBuilder private func cover(_ r: PalLogic.ReadingItem, hidden: Bool) -> some View {
        if hidden {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(model.theme.surfaceHigh).aspectRatio(CGFloat(2.0 / 3.0), contentMode: .fit)
        } else {
            CoverView(title: r.title, author: r.author, picture: model.cover)
        }
    }

    private func line(_ progress: Double) -> some View {
        Capsule().fill(model.theme.surfaceHighest)
            .overlay(alignment: .leading) {
                GeometryReader { geo in Capsule().fill(model.theme.accentText).frame(width: geo.size.width * CGFloat(min(1, max(0, progress)))) }
            }
            .frame(height: 4)
    }
}

// MARK: - Lock Screen

/// Circular: the check-in as a gauge around its shape (the slot is too small
/// for the word; VoiceOver says it). Locked: an empty gauge with a lock.
public struct StateAccessoryView: View {
    let model: HomeWidgetModel
    @Environment(\.redactionReasons) private var redaction
    public init(model: HomeWidgetModel) { self.model = model }

    public var body: some View {
        let hidden = redaction.contains(.privacy)
        let state = model.checkIn?.state
        Gauge(value: hidden ? 0 : NervousState.sliderLevel(state: state, level: model.checkIn?.level) ?? 0) {
            EmptyView()
        } currentValueLabel: {
            if hidden {
                Image(systemName: "lock.fill")
            } else if let state {
                StateGlyphShape(state.shape).fill(.primary).frame(width: 18, height: 18)
            } else {
                Image(systemName: "questionmark")
            }
        }
        .gaugeStyle(.accessoryCircular)
        .privacySensitive(!hidden) // while hidden, the lock above is all there is
        .privateLabel(hidden, "Check-in", state.map { "Checked in as \($0.label)" } ?? "No check-in yet")
    }
}

/// Rectangular: the next anchor.
public struct AnchorAccessoryView: View {
    let model: HomeWidgetModel
    @Environment(\.redactionReasons) private var redaction
    public init(model: HomeWidgetModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let a = model.next {
                Group {
                    Text(a.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).widgetAccentable()
                    Text("At \(DayWords.clock(a, on: model.now))").font(.system(size: 14))
                    // One line's room: the give or take is for VoiceOver and the app.
                    Text(DayWords.when(a, now: model.now)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                .privacySensitive()
            } else {
                Text(model.started ? model.noAnchor : "Open NeuroPal once").font(.system(size: 14, weight: .semibold)).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privateLabel(redaction.contains(.privacy) && model.next != nil, "Next anchor", model.next.map(model.spoken) ?? model.noAnchor)
    }
}
