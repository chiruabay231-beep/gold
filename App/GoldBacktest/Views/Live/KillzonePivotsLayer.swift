import SwiftUI
import BacktestKit
import UserNotifications

/// Settings of the "ICT Killzones + Pivots [TFO]" layer: the calculation
/// settings plus colours and line styles. Saved as JSON in AppStorage.
struct KillzonePivotsSettings: Codable, Hashable {
    var config = KillzonePivots.Config()
    var sessionColors: [RGBAColor] = [
        RGBAColor(red: 0.161, green: 0.384, blue: 1.0),     // Asia, blue
        RGBAColor(red: 0.949, green: 0.212, blue: 0.271),   // London, red
        RGBAColor(red: 0.031, green: 0.6, blue: 0.506),     // NY AM, green
        RGBAColor(red: 0.98, green: 0.75, blue: 0.0),       // NY Lunch, yellow
        RGBAColor(red: 0.612, green: 0.153, blue: 0.69),    // NY PM, purple
    ]
    var boxOpacity = 0.12
    var showBoxBorder = false
    var pivotWidth = 1.0
    /// Thickness of every other line of the indicator (FVG, MSS, sweeps, SMT, opens…), × 1 = normal.
    var lineScale = 1.0
    var boxBorderWidth = 1.0
    var pivotStyle = LineStyle.solid
    var mitigatedStyle = LineStyle.dotted
    var openColors: [RGBAColor] = Array(repeating: RGBAColor(red: 0.471, green: 0.482, blue: 0.525), count: 4)
    var openStyle = LineStyle.dashed
    var timestampColor = RGBAColor(red: 0.471, green: 0.482, blue: 0.525)
    var timestampStyle = LineStyle.dotted
    /// "Ngày mới": a dashed line at each trading day's open (dayOpenHour in New York, summer time followed: 18:00 =
    /// gold's open after the daily break, 6:00 in Vietnam in winter / 5:00 in summer), its date and VN time on top.
    var dayOpenLines = true
    var dayOpenHour = 18.0
    var dayOpenColor = RGBAColor(red: 0.961, green: 0.647, blue: 0.141)
    /// D/W/M lines: one colour per period, one style and width for all.
    var dayLinesColor = RGBAColor(red: 0.471, green: 0.482, blue: 0.525)
    var weekLinesColor = RGBAColor(red: 0.949, green: 0.212, blue: 0.271)
    var monthLinesColor = RGBAColor(red: 0.612, green: 0.153, blue: 0.69)
    var periodStyle = LineStyle.solid
    /// Monday's first FVG after 09:30 (VN).
    var weekFVGColor = RGBAColor(red: 0.161, green: 0.384, blue: 1.0)
    var periodWidth = 1.0
    var labelColor = RGBAColor(red: 0.471, green: 0.482, blue: 0.525)
    var macroColor = RGBAColor(red: 0.471, green: 0.482, blue: 0.525)
    /// Macros as a coloured bar across their time ("bar"), or the dotted box round their candles ("box").
    var macroStyle = "bar"
    /// The bar just over the window's high (true) or at the bottom of the chart (false).
    var macroBarAtHigh = false
    var macroBarHeight = 6.0
    var macroBarOpacity = 0.75
    /// A colour for each macro, by name (others: `macroColor`).
    var macroColors: [String: RGBAColor] = KillzonePivotsSettings.defaultMacroColors
    var fvgBullColor = RGBAColor(red: 0.031, green: 0.6, blue: 0.506)
    var fvgBearColor = RGBAColor(red: 0.949, green: 0.212, blue: 0.271)
    var fvgOpacity = 0.22
    /// Gaps that line up with a higher-timeframe gap: background and 50% line.
    var fvgZoneColor = RGBAColor(red: 0.55, green: 0.56, blue: 0.6)
    var fvgZoneMidColor = RGBAColor(red: 0.612, green: 0.153, blue: 0.69)
    var viColor = RGBAColor(red: 0.98, green: 0.6, blue: 0.0)
    var dayHighColor = RGBAColor(red: 0.031, green: 0.6, blue: 0.506)
    var dayLowColor = RGBAColor(red: 0.949, green: 0.212, blue: 0.271)
    var dayLevelStyle = LineStyle.solid
    var mssBullColor = RGBAColor(red: 0.031, green: 0.6, blue: 0.506)
    var mssBearColor = RGBAColor(red: 0.949, green: 0.212, blue: 0.271)
    var sweepColor = RGBAColor(red: 0.98, green: 0.6, blue: 0.0)
    var smtBullColor = RGBAColor(red: 0.031, green: 0.6, blue: 0.506)
    var smtBearColor = RGBAColor(red: 0.949, green: 0.212, blue: 0.271)
    /// Market compared for SMT; empty = automatic (silver for gold…).
    var smtSymbol = ""

    static let defaultMacroColors: [String: RGBAColor] = {
        let blue = RGBAColor(red: 0.161, green: 0.384, blue: 1.0), orange = RGBAColor(red: 1.0, green: 0.596, blue: 0.0)
        return ["London 1": blue, "London 2": blue, "NY AM 1": orange, "NY AM 2": orange, "NY AM 3": orange,
                "NY Lunch": RGBAColor(red: 0.612, green: 0.153, blue: 0.69), "NY PM": RGBAColor(red: 0.0, green: 0.737, blue: 0.831),
                "Last Hour": RGBAColor(red: 0.914, green: 0.118, blue: 0.388)]
    }()

    func colorOfMacro(_ name: String) -> RGBAColor { macroColors[name] ?? macroColor }

    static let storageKey = "live.killzonePivots"

    init() {}

    // Missing keys keep their defaults so saved settings survive new options.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = KillzonePivotsSettings()
        config = try c.decodeIfPresent(KillzonePivots.Config.self, forKey: .config) ?? d.config
        sessionColors = try c.decodeIfPresent([RGBAColor].self, forKey: .sessionColors) ?? d.sessionColors
        boxOpacity = try c.decodeIfPresent(Double.self, forKey: .boxOpacity) ?? d.boxOpacity
        showBoxBorder = try c.decodeIfPresent(Bool.self, forKey: .showBoxBorder) ?? d.showBoxBorder
        pivotWidth = try c.decodeIfPresent(Double.self, forKey: .pivotWidth) ?? d.pivotWidth
        lineScale = try c.decodeIfPresent(Double.self, forKey: .lineScale) ?? d.lineScale
        boxBorderWidth = try c.decodeIfPresent(Double.self, forKey: .boxBorderWidth) ?? d.boxBorderWidth
        pivotStyle = try c.decodeIfPresent(LineStyle.self, forKey: .pivotStyle) ?? d.pivotStyle
        dayOpenLines = try c.decodeIfPresent(Bool.self, forKey: .dayOpenLines) ?? d.dayOpenLines
        dayOpenHour = try c.decodeIfPresent(Double.self, forKey: .dayOpenHour) ?? d.dayOpenHour
        dayOpenColor = try c.decodeIfPresent(RGBAColor.self, forKey: .dayOpenColor) ?? d.dayOpenColor
        mitigatedStyle = try c.decodeIfPresent(LineStyle.self, forKey: .mitigatedStyle) ?? d.mitigatedStyle
        openColors = try c.decodeIfPresent([RGBAColor].self, forKey: .openColors) ?? d.openColors
        openStyle = try c.decodeIfPresent(LineStyle.self, forKey: .openStyle) ?? d.openStyle
        timestampColor = try c.decodeIfPresent(RGBAColor.self, forKey: .timestampColor) ?? d.timestampColor
        timestampStyle = try c.decodeIfPresent(LineStyle.self, forKey: .timestampStyle) ?? d.timestampStyle
        dayLinesColor = try c.decodeIfPresent(RGBAColor.self, forKey: .dayLinesColor) ?? d.dayLinesColor
        weekLinesColor = try c.decodeIfPresent(RGBAColor.self, forKey: .weekLinesColor) ?? d.weekLinesColor
        monthLinesColor = try c.decodeIfPresent(RGBAColor.self, forKey: .monthLinesColor) ?? d.monthLinesColor
        periodStyle = try c.decodeIfPresent(LineStyle.self, forKey: .periodStyle) ?? d.periodStyle
        weekFVGColor = try c.decodeIfPresent(RGBAColor.self, forKey: .weekFVGColor) ?? d.weekFVGColor
        periodWidth = try c.decodeIfPresent(Double.self, forKey: .periodWidth) ?? d.periodWidth
        labelColor = try c.decodeIfPresent(RGBAColor.self, forKey: .labelColor) ?? d.labelColor
        macroColor = try c.decodeIfPresent(RGBAColor.self, forKey: .macroColor) ?? d.macroColor
        macroStyle = try c.decodeIfPresent(String.self, forKey: .macroStyle) ?? d.macroStyle
        macroBarAtHigh = try c.decodeIfPresent(Bool.self, forKey: .macroBarAtHigh) ?? d.macroBarAtHigh
        macroBarHeight = try c.decodeIfPresent(Double.self, forKey: .macroBarHeight) ?? d.macroBarHeight
        macroBarOpacity = try c.decodeIfPresent(Double.self, forKey: .macroBarOpacity) ?? d.macroBarOpacity
        macroColors = try c.decodeIfPresent([String: RGBAColor].self, forKey: .macroColors) ?? d.macroColors
        fvgBullColor = try c.decodeIfPresent(RGBAColor.self, forKey: .fvgBullColor) ?? d.fvgBullColor
        fvgBearColor = try c.decodeIfPresent(RGBAColor.self, forKey: .fvgBearColor) ?? d.fvgBearColor
        fvgOpacity = try c.decodeIfPresent(Double.self, forKey: .fvgOpacity) ?? d.fvgOpacity
        fvgZoneColor = try c.decodeIfPresent(RGBAColor.self, forKey: .fvgZoneColor) ?? d.fvgZoneColor
        fvgZoneMidColor = try c.decodeIfPresent(RGBAColor.self, forKey: .fvgZoneMidColor) ?? d.fvgZoneMidColor
        viColor = try c.decodeIfPresent(RGBAColor.self, forKey: .viColor) ?? d.viColor
        dayHighColor = try c.decodeIfPresent(RGBAColor.self, forKey: .dayHighColor) ?? d.dayHighColor
        dayLowColor = try c.decodeIfPresent(RGBAColor.self, forKey: .dayLowColor) ?? d.dayLowColor
        dayLevelStyle = try c.decodeIfPresent(LineStyle.self, forKey: .dayLevelStyle) ?? d.dayLevelStyle
        mssBullColor = try c.decodeIfPresent(RGBAColor.self, forKey: .mssBullColor) ?? d.mssBullColor
        mssBearColor = try c.decodeIfPresent(RGBAColor.self, forKey: .mssBearColor) ?? d.mssBearColor
        sweepColor = try c.decodeIfPresent(RGBAColor.self, forKey: .sweepColor) ?? d.sweepColor
        smtBullColor = try c.decodeIfPresent(RGBAColor.self, forKey: .smtBullColor) ?? d.smtBullColor
        smtBearColor = try c.decodeIfPresent(RGBAColor.self, forKey: .smtBearColor) ?? d.smtBearColor
        smtSymbol = try c.decodeIfPresent(String.self, forKey: .smtSymbol) ?? d.smtSymbol
    }

    static func decode(_ json: String) -> KillzonePivotsSettings {
        guard let data = json.data(using: .utf8), !json.isEmpty,
              let settings = try? JSONDecoder().decode(KillzonePivotsSettings.self, from: data) else { return KillzonePivotsSettings() }
        return settings
    }

    var json: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func sessionColor(_ index: Int) -> Color {
        sessionColors.indices.contains(index) ? sessionColors[index].color : .gray
    }

    func linesColor(_ period: KillzonePivots.Period) -> Color {
        switch period {
        case .day: return dayLinesColor.color
        case .week: return weekLinesColor.color
        case .month: return monthLinesColor.color
        }
    }

    func openColor(_ index: Int) -> Color {
        openColors.indices.contains(index) ? openColors[index].color : .gray
    }
}

/// What the chart draws for the layer.
struct KillzonePivotsLayer {
    var boxes: [SessionBox] = []
    var segments: [ChartSegment] = []
    var verticalLines: [ChartVerticalLine] = []
    var notes: [ChartNote] = []
    var output = KillzonePivots.Output()

    static let weekdays = ["", "CN", "T2", "T3", "T4", "T5", "T6", "T7"]

    init() {}

    init(candles: [Candle], barInterval: TimeInterval, settings: KillzonePivotsSettings, comparison: [Candle] = [],
         focusIndex: Int? = nil, minuteBars: [Candle] = []) {
        let config = settings.config
        let scale = CGFloat(settings.lineScale)
        output = KillzonePivots.compute(candles: candles, barInterval: barInterval, config: config, comparison: comparison,
                                        focusIndex: focusIndex, minuteBars: minuteBars)
        for box in output.boxes {
            let session = config.sessions[box.session]
            boxes.append(SessionBox(id: "kz-\(box.session)-\(box.range.lowerBound)", range: box.range, high: box.high, low: box.low,
                                    label: config.showBoxLabels ? session.name : "", color: settings.sessionColor(box.session),
                                    style: .filled, fillOpacity: settings.boxOpacity, showBorder: settings.showBoxBorder,
                                    borderWidth: CGFloat(settings.boxBorderWidth)))
        }
        for (k, gap) in output.fvgs.enumerated() {
            // Edges from the gap to the candle that touched it (or the forming one);
            // a gap shared with the higher timeframe also gets a background.
            let color = (gap.bullish ? settings.fvgBullColor : settings.fvgBearColor).color.opacity(gap.touched ? 0.6 : 1)
            let start = Double(gap.start) - 0.5
            let end = Double(max(gap.start, gap.end)) + 0.5
            if gap.confluence {
                boxes.append(SessionBox(id: "fvg-\(k)-\(gap.start)", range: gap.start...max(gap.start, gap.end), high: gap.top,
                                        low: gap.bottom, label: "", color: settings.fvgZoneColor.color, style: .filled,
                                        fillOpacity: settings.fvgOpacity))
            }
            segments.append(ChartSegment(start: start, end: end, price: gap.top, color: color, width: 1.2 * scale))
            segments.append(ChartSegment(start: start, end: end, price: gap.bottom, color: color, width: 1.2 * scale))
            if config.fvgMidline {
                // 50% (consequent encroachment) line with the name in the middle.
                segments.append(ChartSegment(start: start, end: end, price: gap.mid,
                                             color: gap.confluence ? settings.fvgZoneMidColor.color : color,
                                             width: scale, dash: gap.confluence ? [5, 4] : [1.5, 3],
                                             label: "FVG", centerLabel: true))
            }
        }
        for gap in output.weekFVGs {
            // A band to the end of the week (the right edge while it runs), its 50% line and its name.
            let color = settings.weekFVGColor.color
            let last = gap.end ?? max(gap.start, candles.count - 1)
            boxes.append(SessionBox(id: "wfvg-\(gap.start)", range: gap.start...max(gap.start, last), high: gap.top, low: gap.bottom,
                                    label: "", color: color, style: .filled, fillOpacity: 0.12))
            let start = Double(gap.start) - 0.5
            let end = gap.end.map { Double($0) + 0.5 }
            segments.append(ChartSegment(start: start, end: end, price: gap.top, color: color, width: scale,
                                         label: "FVG T2 \(gap.bullish ? "tăng" : "giảm")"))
            segments.append(ChartSegment(start: start, end: end, price: gap.bottom, color: color, width: scale))
            segments.append(ChartSegment(start: start, end: end, price: (gap.top + gap.bottom) / 2, color: color.opacity(0.7),
                                         width: 0.8 * scale, dash: [4, 3]))
        }
        for gap in output.volumeImbalances {
            // VI: two thin dashed edges and the name in the middle, until a candle touches it.
            let color = settings.viColor.color.opacity(gap.touched ? 0.55 : 1)
            let start = Double(gap.start) - 0.5
            let end = Double(max(gap.start, gap.end)) + 0.5
            segments.append(ChartSegment(start: start, end: end, price: gap.top, color: color, width: 0.8 * scale, dash: [3, 2]))
            segments.append(ChartSegment(start: start, end: end, price: gap.bottom, color: color, width: 0.8 * scale, dash: [3, 2]))
            segments.append(ChartSegment(start: start, end: end, price: gap.mid, color: color.opacity(0.0), width: 0.5,
                                         label: "VI", centerLabel: true))
        }
        for brk in output.breaks {
            let color = (brk.bullish ? settings.mssBullColor : settings.mssBearColor).color
            segments.append(ChartSegment(start: Double(brk.start), end: Double(brk.end), price: brk.price, color: color,
                                         width: (brk.shift ? 1.4 : 1) * scale, dash: brk.shift ? [] : [4, 3],
                                         label: brk.shift ? "MSS" : "BOS"))
        }
        for sweep in output.sweeps {
            // A short dashed line from the level to the bar that took it.
            segments.append(ChartSegment(start: Double(max(sweep.levelStart, sweep.index - 12)), end: Double(sweep.index) + 0.5,
                                         price: sweep.price, color: settings.sweepColor.color, width: 1.2 * scale, dash: [2, 2],
                                         label: "$ \(sweep.label)"))
        }
        for div in output.smt {
            let color = (div.bullish ? settings.smtBullColor : settings.smtBearColor).color
            segments.append(ChartSegment(start: Double(div.start), end: Double(div.end), price: div.startPrice, color: color,
                                         width: 1.4 * scale, label: div.bullish ? "SMT tăng" : "SMT giảm", endPrice: div.endPrice))
        }
        for box in output.macroBoxes {
            let macro = config.macros[box.macro]
            let label = config.macroTimeLabels
                ? "\(KillzonePivotsSettingsView.clock(macro.start))–\(KillzonePivotsSettingsView.clock(macro.end))"
                : macro.name
            let bar = settings.macroStyle != "box"
            boxes.append(SessionBox(id: "macro-\(box.macro)-\(box.range.lowerBound)", range: box.range, high: box.high,
                                    low: box.low, label: label, color: settings.colorOfMacro(macro.name).color,
                                    style: bar ? (settings.macroBarAtHigh ? .barHigh : .barBottom) : .dotted,
                                    fillOpacity: settings.macroBarOpacity,
                                    borderWidth: CGFloat(settings.boxBorderWidth), barHeight: CGFloat(settings.macroBarHeight)))
        }
        for level in output.levels {
            var segment = ChartSegment(start: Double(level.start), end: level.end.map(Double.init), price: level.price,
                                       color: .gray, width: scale, label: level.label)
            switch level.kind {
            case .pivotHigh(let s), .pivotLow(let s):
                segment.color = settings.sessionColor(s)
                segment.width = CGFloat(settings.pivotWidth)
                segment.dash = (level.mitigated ? settings.mitigatedStyle : settings.pivotStyle).dash
                if !config.showPivotLabels { segment.label = "" }
            case .midpoint(let s):
                segment.color = settings.sessionColor(s).opacity(0.8)
                segment.dash = LineStyle.dotted.dash
            case .open(let m):
                segment.color = settings.openColor(m)
                segment.dash = settings.openStyle.dash
            case .period(let period, let part):
                // Open, last period's high / low (fainter once crossed) and its middle, dotted.
                segment.color = settings.linesColor(period).opacity(level.mitigated ? 0.6 : part == .middle ? 0.75 : 1)
                segment.width = CGFloat(settings.periodWidth)
                segment.dash = part == .middle ? LineStyle.dotted.dash : settings.periodStyle.dash
            case .dayHigh(let weekday), .dayLow(let weekday):
                // "Đỉnh T3" / "Đáy T3": which day of the week made it.
                let isHigh: Bool
                if case .dayHigh = level.kind { isHigh = true } else { isHigh = false }
                segment.color = (isHigh ? settings.dayHighColor : settings.dayLowColor).color
                // Reached by price: stops at that candle, dotted.
                segment.dash = (level.mitigated ? LineStyle.dotted : settings.dayLevelStyle).dash
                segment.label = "\(isHigh ? "Đỉnh" : "Đáy") \(Self.weekdays[min(max(weekday, 0), 7)])"
                // In the middle of the line, clear of the pivot labels at the right edge.
                segment.centerLabel = true
            }
            segments.append(segment)
        }
        for stamp in output.stamps {
            verticalLines.append(ChartVerticalLine(index: stamp.index, color: settings.timestampColor.color.opacity(0.8),
                                                   dash: settings.timestampStyle.dash.isEmpty ? [] : settings.timestampStyle.dash,
                                                   width: scale))
        }
        for divider in output.dividers {
            verticalLines.append(ChartVerticalLine(index: divider.index, color: settings.linesColor(divider.period).opacity(0.6),
                                                   dash: settings.periodStyle.dash, width: CGFloat(settings.periodWidth)))
        }
        if settings.dayOpenLines, barInterval < 86_400, candles.count > 1 {
            verticalLines += Self.dayOpens(candles, openHour: settings.dayOpenHour, color: settings.dayOpenColor.color)
        }
        for label in output.dayLabels {
            notes.append(ChartNote(index: label.index, text: Self.weekdays[label.weekday], color: settings.labelColor.color,
                                   top: config.dayOfWeekOnTop))
        }
    }
}

extension KillzonePivotsLayer {
    /// Each trading day's start on the bars: where the day counted from `openHour` in New York changes.
    static func dayOpens(_ candles: [Candle], openHour: Double, color: Color) -> [ChartVerticalLine] {
        guard let ny = TimeZone(identifier: "America/New_York") else { return [] }
        let open = openHour * 3600
        func day(_ t: Date) -> Int {
            Int(floor((t.timeIntervalSince1970 + Double(ny.secondsFromGMT(for: t)) - open) / 86_400))
        }
        let vn = DateFormatter()
        vn.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        vn.dateFormat = "dd/MM HH:mm"
        var out: [ChartVerticalLine] = []
        var prev = day(candles[0].time)
        for i in 1..<candles.count {
            let d = day(candles[i].time)
            guard d != prev else { continue }
            prev = d
            // The open itself (the first bar may start a little after it, e.g. after a gap).
            var at = Double(d) * 86_400 + open - Double(ny.secondsFromGMT(for: candles[i].time))
            at = Double(d) * 86_400 + open - Double(ny.secondsFromGMT(for: Date(timeIntervalSince1970: at)))
            out.append(ChartVerticalLine(index: i, color: color.opacity(0.6), dash: [4, 4],
                                         label: vn.string(from: Date(timeIntervalSince1970: at)), width: 1))
        }
        return out
    }
}

/// Rebuilds the layer only when the bars or settings change, not on every price tick.
final class KillzonePivotsCache {
    /// The main chart's cache tells the user when price crosses PDH / PDL / PWH… ("Báo khi giá phá High/Low").
    private let announces: Bool
    private var announced = Set<String>()
    private var announcedChart: String?

    init(announces: Bool = false) {
        self.announces = announces
    }

    private var key: String?
    private var cached = KillzonePivotsLayer()
    private var settingsJSON: String?
    private var cachedSettings = KillzonePivotsSettings()

    /// Decoded settings, re-read only when the saved JSON changes.
    func settings(json: String) -> KillzonePivotsSettings {
        if json != settingsJSON {
            settingsJSON = json
            cachedSettings = KillzonePivotsSettings.decode(json)
        }
        return cachedSettings
    }

    /// `focusIndex`: right edge of the screen when scrolled back, so the "days to show"
    /// follow the bars being looked at. It only changes the key every few hours of bars,
    /// so scrolling doesn't recompute on every frame.
    func layer(candles: [Candle], barInterval: TimeInterval, settings: KillzonePivotsSettings, enabled: Bool,
               comparison: [Candle] = [], focusIndex: Int? = nil, live: Bool = true, symbol: String = "",
               minuteBars: [Candle] = []) -> KillzonePivotsLayer {
        guard enabled else { return KillzonePivotsLayer() }
        let focus = focusIndex.flatMap { candles.indices.contains($0) ? $0 : nil }
        let focusBucket = focus.map { Int(candles[$0].time.timeIntervalSince1970 / 21_600) } ?? -1
        // The forming bar's high/low can mitigate pivots, so it is part of the key.
        let last = candles.last
        let other = comparison.last
        let newKey = "\(candles.count)-\(candles.first?.time.timeIntervalSince1970 ?? 0)-\(last?.high ?? 0)-\(last?.low ?? 0)-\(barInterval)-\(settings.hashValue)"
            + "-\(comparison.count)-\(other?.time.timeIntervalSince1970 ?? 0)-\(other?.high ?? 0)-\(other?.low ?? 0)-\(focusBucket)"
            + "-\(minuteBars.count)-\(minuteBars.last?.time.timeIntervalSince1970 ?? 0)"
        if newKey != key {
            key = newKey
            cached = KillzonePivotsLayer(candles: candles, barInterval: barInterval, settings: settings, comparison: comparison,
                                         focusIndex: focus, minuteBars: minuteBars)
            if announces, live, settings.config.alertPeriodBreaks { announce(cached.output.periodBreaks, chart: "\(symbol)-\(barInterval)") }
        }
        return cached
    }

    /// Once per level; on a new symbol or timeframe the first pass only notes what is already crossed.
    private func announce(_ breaks: [KillzonePivots.PeriodBreak], chart: String) {
        let first = chart != announcedChart
        if first {
            announcedChart = chart
            announced = []
        }
        for item in breaks {
            let id = "\(item.label)|\(item.price)"
            guard announced.insert(id).inserted, !first else { continue }
            let text = "Giá \(item.high ? "vượt lên trên" : "xuống dưới") \(item.label) \(String(format: "%.2f", item.price))"
            let spoken = "\(item.label) \(item.high ? "bị phá lên" : "bị phá xuống")"
            Task { @MainActor in VoiceAnnouncer.shared.speak(spoken) }
            let content = UNMutableNotificationContent()
            content.title = "Phá \(item.label)"
            content.body = text
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "period-\(id)", content: content, trigger: nil))
        }
    }
}

/// Session range table (TFO's range table): latest range and the average of recent sessions.
struct KillzoneRangeTable: View {
    let layer: KillzonePivotsLayer
    let settings: KillzonePivotsSettings
    let decimals: Int
    let theme: ChartTheme

    var body: some View {
        if !layer.output.ranges.isEmpty {
            Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 2) {
                GridRow {
                    Text("Phiên").gridColumnAlignment(.leading)
                    Text("Biên độ")
                    Text("TB \(settings.config.rangeAverageCount)")
                }
                .foregroundColor(theme.text)
                ForEach(layer.output.ranges, id: \.session) { stat in
                    GridRow {
                        Text(settings.config.sessions[stat.session].name)
                            .foregroundColor(settings.sessionColor(stat.session))
                            .gridColumnAlignment(.leading)
                        Text(CandleChart.format(stat.latest, decimals))
                        Text(CandleChart.format(stat.average, decimals))
                    }
                    .foregroundColor(theme.primaryText)
                }
            }
            .font(.system(size: 10).monospacedDigit())
            .padding(6)
            .background(theme.background.opacity(0.9), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.grid, lineWidth: 1))
        }
    }
}

