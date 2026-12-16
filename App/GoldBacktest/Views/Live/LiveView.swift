import SwiftUI
import UIKit
import BacktestKit

/// Live chart laid out like TradingView's mobile app: symbol header with a
/// layer legend, chart with drawing tools and ICT layers, bottom tool bar.
struct LiveView: View {
    @Environment(AppStore.self) private var store
    @Environment(LiveMarket.self) private var market
    @Environment(PaperTrader.self) private var trader
    @Environment(BotController.self) private var bot
    @Environment(NewsStore.self) private var news
    @Environment(MT5Trader.self) private var mt5
    @Environment(MemberFeed.self) private var memberFeed
    /// Price at the moment each red news came out (by release time).
    @State private var newsReference: [Date: Double] = [:]
    @AppStorage("news.vietnamese") private var newsVietnamese = false
    /// Split view: this chart and the correlated market (gold / silver), with SMT on both.
    @AppStorage("live.compare") private var compareMode = false
    /// Two charts side by side (chia dọc): taken out, the two charts are always stacked (chia ngang).
    private let splitColumns = false
    @State private var comparisonCache = KillzonePivotsCache()
    @State private var comparisonPriceRange: ClosedRange<Double>?
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("live.theme") private var themeName = "tradingView"
    @AppStorage("live.showEMA200") private var showEMA200 = true
    @AppStorage("live.killzonePivots.on") private var killzonesSetting = true
    @AppStorage(KillzonePivotsSettings.storageKey) private var killzonePivotsJSON = ""
    @AppStorage("live.volume") private var showVolume = true
    @AppStorage("live.highLow") private var showHighLow = true
    @AppStorage("live.candleStyle") private var candleStyle = CandleStyle.candles.rawValue
    @AppStorage("live.magnet") private var magnet = false
    @AppStorage("live.keepTool") private var keepTool = false
    @AppStorage("live.hideDrawings") private var hideDrawings = false
    @AppStorage("live.lockDrawings") private var lockDrawings = false
    @AppStorage("live.candleColors") private var candleColorsJSON = ""
    @AppStorage("live.precision") private var precision = -1
    @AppStorage("live.timeZone") private var timeZoneID = ""
    @AppStorage("position.balance") private var accountBalance = 0.0
    @AppStorage("position.riskPercent") private var riskPercent = 1.0
    @AppStorage("position.contractSize") private var contractSize = 100.0
    @State private var showAppSettings = false
    @State private var confirmCloseAll = false
    /// Where the open-positions pill was dragged to, as fractions of the screen (-1: not moved).
    @AppStorage("live.pillX") private var pillX = -1.0
    @AppStorage("live.pillY") private var pillY = -1.0
    @GestureState private var pillDrag: CGSize = .zero
    /// A timeframe change during replay, waiting for the new bars.
    @State private var replayResume: ReplayResume?

    struct ReplayResume: Equatable {
        var time: Date?
        var interval: BinanceClient.Interval
    }
    @State private var showAutoStopSettings = false
    @State private var replay = ReplaySession()
    @State private var replaySummary: String?
    @AppStorage("live.showTradeButtons") private var tradeButtonsSetting = true
    /// Timeframes shown in the row under the price; the rest are in the ▾ picker.
    @AppStorage("live.favoriteIntervals") private var favoriteIntervalsText = "15s,30s,1m,5m,15m,30m,1h,4h,1D"
    /// Once: 15s, 30s and 30m added to a row saved before they were in it (as on the website).
    @AppStorage("live.favoriteIntervalsV2") private var favoriteIntervalsV2 = false
    @State private var showIntervalPicker = false
    @State private var showIndicatorSheet = false
    @State private var showMoreSheet = false
    /// Opens another sheet once the f(x) / ••• sheet has gone.
    @State private var afterSheet: (() -> Void)?
    /// Position drawing waiting for confirmation before it becomes a demo order.
    @State private var demoOrderDrawing: Drawing?
    /// Limit order being placed by dragging its line on the chart.
    /// The order being prepared in the order sheet (drawn on the chart).
    @State private var orderTicket: OrderTicket?
    /// The order sheet opens low (prices, type, price, volume); drag up for SL/TP and the button.
    @State private var ticketDetent = LiveView.ticketCompact
    static let ticketCompact = PresentationDetent.height(118)
    static let ticketFull = PresentationDetent.fraction(0.56)
    /// Prices of trade lines while they are being dragged.
    @State private var lineOverrides: [String: Double] = [:]
    /// A dragged MT5 SL / TP / pending price waiting for Xác nhận (real money): its line stays at the new
    /// price until then; Huỷ puts it back.
    @State private var pendingMove: PendingMove?
    /// The order picked on the chart (its lines tapped) and the SL / TP being set for it in the bar.
    @State private var selectedTradeGroup: String?
    @State private var levelEdit: TradeLevelBar.Edit?

    struct PendingMove {
        var lineID: String
        var message: String
        var send: () async -> Void
    }
    @AppStorage("trade.lots") private var defaultLots = 0.01
    @AppStorage(VoiceSettings.backgroundKey) private var runInBackground = false
    @AppStorage(VoiceSettings.keepAwakeKey) private var keepAwake = false
    @State private var settingsDrawing: Drawing?

    @State private var viewport = ChartViewport.live
    @State private var showSymbolPicker = false
    @State private var showDrawingBar = false
    /// The "Bản vẽ" sheet with every drawing tool.
    @State private var showDrawingTools = false
    @AppStorage(DrawingFavorites.onChartKey) private var favoritesOnChart = true
    /// Thước ngắm: the crosshair shows only while this is on.
    @State private var crosshairMode = false
    /// Crosshair time shared by the two charts of the compare split.
    @State private var linkedCrosshairTime: Date?
    @State private var activeTool: DrawingTool?
    @State private var selectedDrawingID: UUID?
    /// Mascots on this symbol's chart, the one picked, and the last trade that closed (they cheer or sulk).
    @State private var mascots: [ChartMascot] = []
    @State private var selectedMascotID: UUID?
    @State private var mascotTrade: (win: Bool, at: Date)?
    @State private var askMascot = false
    @State private var editingTextDrawing: Drawing?
    @State private var drawingText = ""
    @State private var legendExpanded = true
    @State private var fullScreen = false
    @State private var showFullIntervalPicker = false
    /// "bottom" (under the chart) or "top" (above it).
    @AppStorage("live.tradeBarPosition") private var tradeBarPosition = "bottom"
    @State private var confirmClear = false
    @State private var killzoneCache = KillzonePivotsCache(announces: true)
    /// Custom indicators (tab Chỉ báo) ticked for the Live chart.
    @AppStorage(LiveIndicators.storageKey) private var liveIndicatorIDs = ""
    @State private var indicatorCache = LiveIndicatorCache()
    /// Results reused between frames while the chart is dragged.
    @State private var frameCache = LiveFrameCache()
    /// Drawings shared with the website through the VPS (MT5 charts).
    @State private var drawingSync = DrawingSync()
    @AppStorage(LiveIndicators.sharkKey) private var sharkSetting = false
    @AppStorage(LiveIndicators.sharkMultipleKey) private var sharkMultiple = 2.5
    @AppStorage(LiveIndicators.sharkMaxBubblesKey) private var sharkMaxBubbles = 0
    @AppStorage(LiveIndicators.sharkZonesKey) private var sharkZonesOn = true
    @State private var showKillzoneSettings = false
    @State private var showOandaSettings = false
    /// OANDA instrument to open once a token has been saved.
    @State private var pendingOandaInstrument: String?

    @AppStorage(ChartBackground.key) private var chartBackgroundJSON = ""
    @AppStorage("live.showGrid") private var showGrid = true
    @AppStorage(StandOut.key) private var standOutOn = false
    @AppStorage(TimeframeRingStyle.enabledKey) private var tfRingOn = true
    @AppStorage(TimeframeRingStyle.colorKey) private var tfRingHex = TimeframeRingStyle.defaultHex
    /// Where the timeframe ring is open on the chart (nil = closed).
    @State private var ringAt: CGPoint?
    private var theme: ChartTheme {
        (themeName == "binance" ? ChartTheme.binance : .tradingView).with(background: ChartBackground.decode(chartBackgroundJSON))
    }

    // In a member's app the owner decides which of these show (Thành viên & mã mời).
    private var showKillzonePivots: Bool { killzonesSetting && memberFeed.allows(.killzones) }
    private var showSharkFlow: Bool { sharkSetting && memberFeed.allows(.sharkflow) }
    private var canTrade: Bool { memberFeed.allows(.demo) }
    private var showTradeButtons: Bool {
        get { tradeButtonsSetting && canTrade }
        nonmutating set { tradeButtonsSetting = newValue }
    }
    private var drawingKey: String { "\(market.source.rawValue):\(market.symbol)" }
    private var drawings: [Drawing] { store.drawings(for: drawingKey) }

    var body: some View {
        VStack(spacing: 0) {
            // Drawings shared with the website (its own small view: the body is long enough for the compiler).
            DrawingSyncRunner(sync: drawingSync, store: store, enabled: market.source == .mt5, symbol: market.symbol,
                              key: drawingKey, drawings: drawings)
            header
            if showTradeButtons && tradeBarOnTop { tradeBar }
            charts
            indicatorPanes
            if showTradeButtons && !tradeBarOnTop { tradeBar }
        }
        // The open positions float over the screen, dragged wherever they are in the way least.
        .overlay {
            if canTrade {
                GeometryReader { geo in floatingPositions(in: geo.size) }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if !favoriteIntervalsV2 {
                favoriteIntervalsV2 = true
                var favorites = favoriteIntervals
                favorites.formUnion([.s15, .s30, .m30])
                favoriteIntervalsText = LiveMarket.intervals.filter { favorites.contains($0) }.map(Self.label).joined(separator: ",")
            }
            UIApplication.shared.isIdleTimerDisabled = keepAwake
            market.start(store: store)
            // Strategy signals only run while the bot is on.
            market.track(strategy: bot.isRunning ? bot.strategyID : nil)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                BackgroundAudio.shared.stop()
                market.start(store: store)
            case .inactive:
                // Start before iOS suspends the app, while audio may still begin.
                if runInBackground { BackgroundAudio.shared.start() }
            case .background:
                if runInBackground { BackgroundAudio.shared.start() } else { market.stop() }
            @unknown default:
                break
            }
        }
        .onChange(of: keepAwake) { _, value in UIApplication.shared.isIdleTimerDisabled = value }
        .task {
            // The calendar feed asks for few requests; NewsStore refreshes at most every 15 minutes.
            while !Task.isCancelled {
                await news.refresh(vietnamese: newsVietnamese)
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            }
        }
        .task(id: nextNewsTime) { await noteNewsPrice() }

        .task(id: "\(market.source.rawValue):\(market.symbol):\(killzoneSettings.config.showWeekFVG):\(killzoneSettings.config.weekFVGWeeks):\(killzoneSettings.config.weekFVGHour):\(killzoneSettings.config.weekFVGZoneID)") {
            // "FVG đầu tuần": Monday-morning M1 bars, again every minute while a Monday morning runs.
            guard showKillzonePivots, killzoneSettings.config.showWeekFVG else { return }
            while !Task.isCancelled {
                let config = killzoneSettings.config
                await market.loadMondayMinutes(weeks: config.weekFVGWeeks, hour: config.weekFVGHour, zoneID: config.weekFVGZoneID)
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
            }
        }
        .task(id: replayResume) {
            if let resume = replayResume { await resumeReplay(resume) }
        }
        .task(id: market.source == .mt5) {
            // Orders on an MT5 chart go to the broker account: keep its positions fresh.
            guard market.source == .mt5 else { return }
            await mt5.watch()
        }
        .alert("Dời lệnh MT5?", isPresented: Binding(get: { pendingMove != nil }, set: { if !$0, let m = pendingMove { lineOverrides[m.lineID] = nil; pendingMove = nil } })) {
            Button("Huỷ", role: .cancel) {
                if let m = pendingMove { lineOverrides[m.lineID] = nil }
                pendingMove = nil
            }
            Button("Xác nhận") {
                guard let m = pendingMove else { return }
                pendingMove = nil
                Task {
                    await m.send()
                    lineOverrides[m.lineID] = nil
                }
            }
        } message: {
            Text(pendingMove?.message ?? "")
        }
        .alert("Lệnh MT5", isPresented: Binding(get: { mt5.lastError != nil }, set: { if !$0 { mt5.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(mt5.lastError ?? "")
        }
        .task(id: "\(market.symbolKey)|\(market.interval.rawValue)|\(compareTarget ?? "")") {
            market.setComparison(symbol: compareTarget)
        }
        .task(id: compareMode ? market.symbolKey : "") {
            // The MT5 market's SMT pair among the account's own symbols, from the VPS.
            if compareMode { await market.findServerPair() }
        }
        .sheet(isPresented: $showAutoStopSettings) { AutoStopSettingsView() }
        .alert("Kết quả replay", isPresented: Binding(get: { replaySummary != nil }, set: { if !$0 { replaySummary = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(replaySummary ?? "")
        }
        .sheet(isPresented: $showAppSettings) { AppSettingsView() }
        .sheet(isPresented: $showDrawingTools) {
            DrawingToolsSheet(activeTool: activeTool, crosshair: $crosshairMode) { tool in
                activeTool = tool
                selectedDrawingID = nil
                showDrawingBar = true
            }
        }
        .sheet(isPresented: $showIndicatorSheet, onDismiss: runAfterSheet) {
            LiveIndicatorSheet(onKillzoneSettings: { afterSheet = { showKillzoneSettings = true } },
                               onManage: { afterSheet = { store.showIndicators = true } })
        }
        .sheet(isPresented: $showMoreSheet, onDismiss: runAfterSheet) {
            LiveMoreSheet(onSettings: { afterSheet = { showAppSettings = true } },
                          onDemo: { afterSheet = { store.selectedTab = .trade } },
                          onAutoFit: { viewport.manualPriceRange = nil },
                          onClearDrawings: { afterSheet = { confirmClear = true } })
        }
        // In full screen the order sheet opens over the full-screen chart instead.
        .sheet(isPresented: Binding(get: { orderTicket != nil && !fullScreen }, set: { if !$0 { orderTicket = nil } })) {
            ticketSheet
        }
        .confirmationDialog(demoOrderTitle, isPresented: Binding(get: { demoOrderDrawing != nil },
                                                                 set: { if !$0 { demoOrderDrawing = nil } }),
                            titleVisibility: .visible) {
            if let drawing = demoOrderDrawing, let levels = drawing.positionLevels {
                Button("Lệnh chờ tại \(CandleChart.format(levels.entry, currentDecimals))") { placeDemoOrder(drawing, market: false) }
                Button("Vào ngay giá \(CandleChart.format(currentPrice, currentDecimals))") { placeDemoOrder(drawing, market: true) }
            }
            Button("Huỷ", role: .cancel) { demoOrderDrawing = nil }
        }
        .sheet(isPresented: $showSymbolPicker) {
            SymbolPickerView(currentID: market.symbolKey, onOpen: { item in
                switch item.source {
                case .oanda: open(oanda: item.symbol)
                default: open(symbol: item.symbol, source: item.source)
                }
            }, onOandaToken: {
                showSymbolPicker = false
                pendingOandaInstrument = nil
                // Open the token sheet once the picker has gone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showOandaSettings = true }
            })
        }
        .alert("Nhãn / ghi chú", isPresented: Binding(get: { editingTextDrawing != nil },
                                                      set: { if !$0 { editingTextDrawing = nil } })) {
            TextField("VD: Vùng OB H4", text: $drawingText)
            Button("Huỷ", role: .cancel) { editingTextDrawing = nil }
            Button("Lưu") { saveText() }
        }
        .confirmationDialog("Xoá tất cả hình vẽ của \(Self.displayName(market.symbol))?", isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("Xoá tất cả", role: .destructive) {
                store.clearDrawings(key: drawingKey)
                selectedDrawingID = nil
            }
        }
        .sheet(isPresented: $showOandaSettings, onDismiss: { pendingOandaInstrument = nil }) {
            OandaSettingsView {
                if let instrument = pendingOandaInstrument {
                    open(oanda: instrument)
                } else if market.source == .oanda {
                    market.restart()
                }
                pendingOandaInstrument = nil
            }
        }
        .sheet(isPresented: $showKillzoneSettings) {
            KillzonePivotsSettingsView(json: $killzonePivotsJSON)
        }
        .sheet(item: $settingsDrawing) { drawing in
            DrawingSettingsView(drawing: drawing, decimals: priceDecimals ?? CandleChart.decimals(for: market.candles.last?.close ?? 1),
                                sizing: positionSizing) { changed in
                drawingChanged(changed)
            }
        }
        .fullScreenCover(isPresented: $fullScreen) {
            FullScreenChart(title: "\(Self.displayName(market.symbol)) · \(Self.label(market.interval))", theme: theme,
                            titleView: AnyView(fullScreenTitle),
                            onClose: { fullScreen = false }) {
                VStack(spacing: 0) {
                    ohlcLegend
                    if showTradeButtons && tradeBarOnTop { tradeBar }
                    charts
                    if showTradeButtons && !tradeBarOnTop { tradeBar }
                    rangeBar
                }
            }
            .sheet(isPresented: Binding(get: { orderTicket != nil && fullScreen }, set: { if !$0 { orderTicket = nil } })) {
                ticketSheet
            }
        }
    }

    /// SELL | lot | BUY, under the chart or above it (••• → Biểu đồ).
    private var tradeBar: some View {
        VStack(spacing: 4) {
            // A prop account on an MT5 chart: what is left before its daily and overall loss limits.
            if tradesMT5, let prop = mt5.prop, prop.enabled { PropChip(prop: prop.live(equity: liveMT5Equity)) }
            if tradesMT5, let day = mt5.dayLock, day.isLocked || (day.target ?? 0) > 0 { DayLockChip(state: day) }
            TradeBar(bid: liveQuote.bid, ask: liveQuote.ask, decimals: currentDecimals, lots: $defaultLots,
                     onSell: { marketOrder(.short) }, onBuy: { marketOrder(.long) },
                     onTicket: { side in openTicket(side: side, kind: .market) })
        }
    }

    /// The MT5 account's equity at this chart's live price (its positions on this symbol moved with the tick).
    private var liveMT5Equity: Double? {
        guard let state = mt5.state, let equity = state.equity else { return nil }
        return equity + state.positions.reduce(0) {
            $0 + ($1.symbol == market.symbol ? $1.liveProfit(bid: liveQuote.bid, ask: liveQuote.ask) - $1.profit : 0)
        }
    }

    private var tradeBarOnTop: Bool { tradeBarPosition == "top" }

    private var ticketSheet: some View {
        OrderTicketSheet(ticket: $orderTicket, lots: $defaultLots, bid: liveQuote.bid, ask: liveQuote.ask,
                         decimals: currentDecimals, contractSize: PaperAccount.contractSize(for: market.symbolKey),
                         distance: defaultDistance, accountLabel: orderAccountLabel,
                         compact: ticketDetent == Self.ticketCompact,
                         onExpand: { ticketDetent = Self.ticketFull },
                         onSubmit: { submitTicket() })
            .presentationDetents([Self.ticketCompact, Self.ticketFull], selection: $ticketDetent)
            .presentationDragIndicator(.visible)
            // The chart stays usable: drag the order's lines while the sheet is open.
            .presentationBackgroundInteraction(.enabled(upThrough: Self.ticketFull))
    }

    /// TradingView's line over the chart: O H L C and the change of the bar under the crosshair (or the last one).
    private var ohlcLegend: some View {
        let candles = chartCandles
        let bar = linkedCrosshairTime.flatMap { t in candles.last(where: { $0.time <= t }) } ?? candles.last
        let d = currentDecimals
        return HStack(spacing: 8) {
            if let bar {
                let change = bar.close - bar.open
                let pct = bar.open != 0 ? change / bar.open * 100 : 0
                let color = change >= 0 ? theme.up : theme.down
                ForEach(Array(zip(["O", "H", "L", "C"], [bar.open, bar.high, bar.low, bar.close]).enumerated()), id: \.offset) { item in
                    HStack(spacing: 2) {
                        Text(item.element.0).foregroundColor(theme.text)
                        Text(CandleChart.format(item.element.1, d)).foregroundColor(color)
                    }
                }
                Text(String(format: "%+.\(d)f (%+.2f%%)", change, pct)).foregroundColor(color)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    /// Under the full-screen chart: how far back to show (of the loaded bars), and the clock.
    private var rangeBar: some View {
        let ranges: [(String, Double?)] = [("1N", 1), ("5N", 5), ("1T", 30), ("3T", 91), ("6T", 182), ("1Năm", 365), ("Tất cả", nil)]
        return HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(ranges, id: \.0) { range in
                        Button {
                            showRange(days: range.1)
                        } label: {
                            Text(range.0)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(theme.text)
                                .padding(.horizontal, 8)
                                .frame(height: 26)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Self.clockText(context.date))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundColor(theme.text)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .overlay(alignment: .top) { Rectangle().fill(theme.grid).frame(height: 1) }
    }

    /// The last `days` days of the loaded bars on screen (all of them for nil).
    private func showRange(days: Double?) {
        let candles = chartCandles
        guard let last = candles.last?.time else { return }
        var count = Double(candles.count)
        if let days {
            let from = last.addingTimeInterval(-days * 86_400)
            count = Double(candles.count - (candles.firstIndex { $0.time >= from } ?? 0))
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            viewport.rightOffset = 0
            viewport.visibleCount = min(max(count + viewport.rightPadding, 15), 1500)
        }
    }

    static func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let hours = TimeZone.current.secondsFromGMT(for: date) / 3600
        return "\(formatter.string(from: date)) UTC\(hours >= 0 ? "+" : "−")\(abs(hours))"
    }

    /// Full screen: "XAUUSD · 1m ▾" — tap for the timeframes.
    private var fullScreenTitle: some View {
        Button { showFullIntervalPicker = true } label: {
            HStack(spacing: 5) {
                Text("\(Self.displayName(market.symbol)) · \(Self.label(market.interval))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(theme.primaryText)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).stroke(theme.grid, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showFullIntervalPicker) {
            IntervalPicker(current: market.interval, favorites: favoriteIntervals,
                           onSelect: { interval in
                               selectInterval(interval)
                               showFullIntervalPicker = false
                           },
                           onToggleFavorite: toggleFavorite)
                .presentationCompactAdaptation(.popover)
        }
    }

    // MARK: - Header (TradingView style)

    private var header: some View {
        let last = currentPrice
        let changePct = market.ticker?.changePercent ?? 0
        let changeAbs = last - last / (1 + changePct / 100)
        let decimals = priceDecimals ?? CandleChart.decimals(for: last)
        let changeColor = changePct >= 0 ? theme.up : theme.down
        return VStack(alignment: .leading, spacing: 6) {
            if memberFeed.isPreview {
                HStack {
                    Text("👁 Đang xem như thành viên").font(.system(size: 12, weight: .semibold)).foregroundColor(.orange)
                    Spacer()
                    previewBadge
                }
            }
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        // Tap the symbol to switch market.
                        symbolMenu
                        statusDot
                        if replay.isActive {
                            Text("REPLAY")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange, in: Capsule())
                        }
                    }
                    HStack(spacing: 8) {
                        Text(CandleChart.format(last, decimals))
                            .foregroundColor(theme.primaryText)
                            .contentTransition(.numericText())
                        Text(String(format: "%+.\(decimals)f (%+.2f%%)", changeAbs, changePct))
                            .foregroundColor(changeColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .font(.system(size: 14).monospacedDigit())
                    if market.needsOandaToken {
                        Button("Nhập token OANDA") { showOandaSettings = true }
                            .font(.system(size: 12))
                            .foregroundColor(theme.accent)
                    } else if case .reconnecting(let reason) = market.status {
                        Text(reason).font(.system(size: 12)).foregroundColor(theme.down).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if !memberFeed.memberMode { LiveBotControl(theme: theme, height: Self.headerButtonHeight * 2 + Self.headerButtonGap) }
                if canTrade {
                    VStack(spacing: Self.headerButtonGap) {
                        tradeToggleButton
                        pendingButton
                    }
                }
            }
            legend
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    /// This market's open positions on the account the chart trades: count, lots, money.
    private var openSummary: (count: Int, lots: Double, profit: Double) {
        if tradesMT5 {
            let rows = mt5.positions(market.symbol)
            return (rows.count, rows.reduce(0) { $0 + $1.lots },
                    rows.reduce(0) { $0 + $1.liveProfit(bid: liveQuote.bid, ask: liveQuote.ask) })
        }
        let rows = trader.account.positions.filter { $0.symbol == market.symbolKey }
        return (rows.count, rows.reduce(0) { $0 + $1.lots }, rows.reduce(0) { $0 + (trader.profit($1) ?? 0) })
    }

    /// "+12.30 · 2 lệnh · 0.20 lot" and ✕ to close them all, floating over the chart.
    /// Drag it anywhere on the screen (kept for next time); double-tap puts it back.
    @ViewBuilder
    private func floatingPositions(in size: CGSize) -> some View {
        let summary = openSummary
        if summary.count > 0 {
            let pill = positionsPill(summary)
            let center = pillCenter(in: size)
            pill
                .position(x: center.x + pillDrag.width, y: center.y + pillDrag.height)
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .updating($pillDrag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            let x = min(max(center.x + value.translation.width, 70), size.width - 70)
                            let y = min(max(center.y + value.translation.height, 26), size.height - 26)
                            pillX = Double(x / max(size.width, 1))
                            pillY = Double(y / max(size.height, 1))
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring(response: 0.3)) { pillX = -1; pillY = -1 }
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.85), value: pillX)
        }
    }

    /// Where the pill sits: where it was left, or under BUY/SELL · Lệnh chờ at first.
    private func pillCenter(in size: CGSize) -> CGPoint {
        if pillX >= 0, pillY >= 0 {
            return CGPoint(x: min(max(pillX * size.width, 70), size.width - 70),
                           y: min(max(pillY * size.height, 26), size.height - 26))
        }
        return CGPoint(x: size.width - 14 - 72, y: 178)
    }

    private func positionsPill(_ summary: (count: Int, lots: Double, profit: Double)) -> some View {
        let color = summary.profit >= 0 ? theme.up : theme.down
        return HStack(spacing: 9) {
            Capsule().fill(color).frame(width: 3.5, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: "%+.2f", summary.profit))
                    .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(color)
                    .contentTransition(.numericText())
                Text("\(summary.count) lệnh · \(QuickTradePanel.lotText(summary.lots)) lot")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(theme.text)
            }
            .lineLimit(1)
            .fixedSize()
            if tradesMT5 && mt5.closingCount > 0 {
                // Closing: the server and the app make sure every one of them goes.
                ProgressView().controlSize(.small).frame(width: 28, height: 28)
                    .accessibilityLabel("Đang đóng \(mt5.closingCount) lệnh")
            } else {
                Button { confirmCloseAll = true } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(theme.down)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.down.opacity(0.14)))
                        .overlay(Circle().stroke(theme.down.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng lệnh \(Self.displayName(market.symbol)): tất cả, lệnh lãi hoặc lệnh lỗ")
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.background.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(color.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(theme.isLight ? 0.14 : 0.40), radius: 12, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .bulkCloseDialog("Đóng lệnh \(Self.displayName(market.symbol)) nào?", isPresented: $confirmCloseAll,
                         profits: openProfits) { kind in closePositions(kind) }
    }

    /// Money now of each open position on this chart's symbol.
    private var openProfits: [Double] {
        if tradesMT5 { return mt5.positions(market.symbol).map { $0.liveProfit(bid: liveQuote.bid, ask: liveQuote.ask) } }
        return trader.account.positions.filter { $0.symbol == market.symbolKey }.map { trader.profit($0) ?? 0 }
    }

    /// Closes this symbol's positions: all of them, those in profit or those at a loss.
    private func closePositions(_ kind: BulkClose) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        if tradesMT5 {
            let bid = liveQuote.bid, ask = liveQuote.ask
            let tickets = mt5.positions(market.symbol).filter { kind.includes($0.liveProfit(bid: bid, ask: ask)) }.map(\.ticket)
            let symbol = market.symbol
            sendMT5 { await mt5.closeAll(tickets, symbol: symbol) }
        } else {
            for p in trader.account.positions where p.symbol == market.symbolKey && kind.includes(trader.profit(p) ?? 0) {
                trader.close(p)
            }
        }
    }

    /// The owner trying the member side: tap to go back.
    private var previewBadge: some View {
        Button { memberFeed.disconnect() } label: {
            Label("Thoát xem thử", systemImage: "eye.slash")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundColor(.white)
                .background(Capsule().fill(Color.orange))
        }
        .buttonStyle(.plain)
    }

    static let headerButtonWidth: CGFloat = 118
    static let headerButtonHeight: CGFloat = 32
    static let headerButtonGap: CGFloat = 6

    /// SELL | BUY: shows or hides the SELL · lot · BUY bar. Both words keep their colour;
    /// while the bar is shown the button is filled red to blue.
    private var tradeToggleButton: some View {
        let on = showTradeButtons
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showTradeButtons.toggle()
        } label: {
            HStack(spacing: 0) {
                Text("SELL")
                    .foregroundColor(on ? .white : theme.down)
                    .frame(maxWidth: .infinity)
                Rectangle()
                    .fill(on ? Color.white.opacity(0.45) : theme.grid)
                    .frame(width: 1, height: 15)
                Text("BUY")
                    .foregroundColor(on ? .white : theme.accent)
                    .frame(maxWidth: .infinity)
            }
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .tracking(0.6)
            .frame(width: Self.headerButtonWidth, height: Self.headerButtonHeight)
            .background {
                if on {
                    LinearGradient(colors: [theme.down, theme.accent], startPoint: .leading, endPoint: .trailing)
                } else {
                    HStack(spacing: 0) {
                        theme.down.opacity(theme.isLight ? 0.07 : 0.12)
                        theme.accent.opacity(theme.isLight ? 0.07 : 0.12)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(on ? Color.white.opacity(0.25) : theme.grid, lineWidth: 1))
            .shadow(color: .black.opacity(on ? 0.22 : 0.06), radius: on ? 6 : 3, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Ẩn nút giao dịch" : "Hiện nút giao dịch")
    }

    /// Lệnh chờ: the order ticket (limit / stop with SL and TP); "Đóng" while it is open.
    private var pendingButton: some View {
        let open = orderTicket != nil
        return Button { toggleTicket() } label: {
            HStack(spacing: 6) {
                Image(systemName: open ? "xmark" : "clock.badge.checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(open ? .white : theme.accent)
                Text(open ? "Đóng" : "Lệnh chờ")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(open ? .white : theme.primaryText)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: Self.headerButtonWidth, height: Self.headerButtonHeight)
            .background {
                if open {
                    LinearGradient(colors: [theme.accent, theme.accent.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                } else {
                    theme.grid.opacity(theme.isLight ? 0.35 : 0.55)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(open ? Color.white.opacity(0.25) : theme.grid, lineWidth: 1))
            .shadow(color: .black.opacity(open ? 0.22 : 0.06), radius: open ? 6 : 3, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var statusDot: some View {
        Circle()
            .fill(market.status == .live ? theme.up : (market.status == .loading ? BinanceTheme.yellow : theme.down))
            .frame(width: 7, height: 7)
    }

    private var activeLayerNames: [String] {
        var names: [String] = []
        if showKillzonePivots { names.append(Self.killzonePivotsName) }
        if showEMA200 { names.append("EMA 200") }
        names += selectedIndicators.map(\.title)
        names += customIndicators.errors.map { "⚠︎ \($0)" }
        if bot.isRunning, let strategy = store.strategies.first(where: { $0.id == bot.strategyID }) {
            names.append("🤖 Bot: \(strategy.name)")
        }
        return names
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Layer names and the next red news on the left, the chart tools on their own at the right:
            // the timeframes get a row of their own below.
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    if legendExpanded { layerNames }
                    newsInfo.fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                chartTools
            }
            // Dòng tiền cá mập: two lines of words, the full width. For the first minute
            // after a red USD news the verdict of the news takes its place.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let flash = releasedNews(at: context.date) {
                    newsFlash(flash, now: context.date)
                } else if legendExpanded, let flow = sharkFlow, chartCandles.count > 2 {
                    SharkFlowSummary(output: flow, total: chartCandles.count, theme: theme, showZones: sharkZonesOn,
                                     decimals: priceDecimals ?? CandleChart.decimals(for: chartCandles.last?.close ?? 1))
                }
            }
            timeframeRow
        }
    }

    @ViewBuilder
    private var layerNames: some View {
        ForEach(activeLayerNames, id: \.self) { name in
            if name == Self.killzonePivotsName {
                // Tap the name to open its settings, like TradingView's legend.
                Button { showKillzoneSettings = true } label: {
                    HStack(spacing: 6) {
                        Text(name)
                        Image(systemName: "gearshape").font(.system(size: 10))
                        if killzoneLayer.output.hiddenByTimeframe {
                            Text("· killzone ẩn trên khung này").foregroundColor(theme.text)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundColor(theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .buttonStyle(.plain)
            } else {
                Text(name)
                    .font(.system(size: 12))
                    .foregroundColor(theme.primaryText)
                    .lineLimit(1)
            }
        }
    }

    /// Chart tools, small, right under BUY/SELL and Lệnh chờ.
    private var chartTools: some View {
        HStack(spacing: 0) {
            layoutButton
            toolbarButton("backward.end.alt", active: replay.isActive) { toggleReplay() }
            toolbarButton("pencil.tip", active: showDrawingBar) {
                if showDrawingBar {
                    showDrawingBar = false
                    activeTool = nil
                } else {
                    showDrawingTools = true
                }
            }
            toolbarButton("function", active: false) { showIndicatorSheet = true }
            toolbarButton("ellipsis", active: false) { showMoreSheet = true }
            toolbarButton("arrow.up.left.and.arrow.down.right", active: false) {
                fullScreen = true
            }
        }
    }

    /// Show/hide the layer names, the favourite timeframes, ▾ for all of them.
    private var timeframeRow: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { legendExpanded.toggle() }
            } label: {
                Image(systemName: legendExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.text)
                    .frame(width: 26, height: 24)
                    .background(theme.grid.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
            // The chosen timeframes, one tap to switch; ▾ opens all of them.
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(rowIntervals, id: \.self) { interval in
                            Button { selectInterval(interval) } label: {
                                // Plain words, the current one filled (no frames to be cut at the edges).
                                Text(Self.label(interval))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(interval == market.interval ? .white : theme.primaryText)
                                    .frame(minWidth: 34, minHeight: 24)
                                    .background(interval == market.interval ? theme.accent : .clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .id(interval)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                }
                // Timeframes past the edges fade out instead of being cut off.
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .onAppear { proxy.scrollTo(market.interval, anchor: .center) }
            }
            Button { showIntervalPicker = true } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.text)
                    .frame(width: 26, height: 24)
                    .background(theme.grid.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
            .accessibilityLabel("Tất cả khung thời gian")
            .popover(isPresented: $showIntervalPicker) {
                IntervalPicker(current: market.interval, favorites: favoriteIntervals,
                               onSelect: { interval in
                                   selectInterval(interval)
                                   showIntervalPicker = false
                               },
                               onToggleFavorite: toggleFavorite)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    /// Favourite timeframes, in the order of all timeframes.
    private var favoriteIntervals: Set<BinanceClient.Interval> {
        let labels = Set(favoriteIntervalsText.split(separator: ",").map(String.init))
        return Set(LiveMarket.intervals.filter { labels.contains(Self.label($0)) })
    }

    /// The row: favourites plus the current timeframe.
    private var rowIntervals: [BinanceClient.Interval] {
        let favorites = favoriteIntervals
        return LiveMarket.intervals.filter { favorites.contains($0) || $0 == market.interval }
    }

    private func toggleFavorite(_ interval: BinanceClient.Interval) {
        var favorites = favoriteIntervals
        if favorites.contains(interval) { favorites.remove(interval) } else { favorites.insert(interval) }
        favoriteIntervalsText = LiveMarket.intervals.filter { favorites.contains($0) }.map(Self.label).joined(separator: ",")
    }


    // MARK: - Chart

    static let killzonePivotsName = "ICT Killzones + Pivots [TFO]"

    private var killzoneSettings: KillzonePivotsSettings { killzoneCache.settings(json: killzonePivotsJSON) }

    /// Market shown beside the chart in compare mode (silver for gold, or the SMT symbol set in the indicator).
    private var compareTarget: String? {
        guard compareMode else { return nil }
        // Each market's own pair (gold ⇄ silver, Nasdaq → S&P 500…); the symbol typed in the SMT settings only
        // for markets without one, so it never sticks to every symbol (silver on a Nasdaq chart).
        let custom = killzoneSettings.smtSymbol.trimmingCharacters(in: .whitespaces)
        if market.comparisonPairPending { return nil }
        return market.defaultComparisonSymbol ?? (custom.isEmpty ? nil : custom)
    }

    /// Last bar on screen when scrolled back into history; nil at the live edge.
    private var focusIndex: Int? {
        guard viewport.rightOffset > 1 else { return nil }
        return viewport.range(total: chartCandles.count).upperBound - 1
    }

    /// SMT is only drawn while the two markets are side by side.
    private var smtComparison: [Candle] { compareMode ? comparisonChartCandles : [] }

    /// Monday-morning 1-minute bars for "FVG đầu tuần", cut at the replayed bar.
    private var mondayMinutes: [Candle] {
        guard killzoneSettings.config.showWeekFVG else { return [] }
        let bars = market.mondayMinuteBars
        guard replay.isActive, let last = chartCandles.last?.time else { return bars }
        let end = last.addingTimeInterval(market.interval.seconds)
        return bars.filter { $0.time < end }
    }

    /// The comparison bars, cut at the replayed bar so replay shows no future.
    private var comparisonChartCandles: [Candle] {
        guard replay.isActive, let last = chartCandles.last?.time else { return market.comparisonCandles }
        return market.comparisonCandles.filter { $0.time <= last }
    }

    private var killzoneLayer: KillzonePivotsLayer {
        killzoneCache.layer(candles: chartCandles, barInterval: market.interval.seconds,
                            settings: killzoneSettings, enabled: showKillzonePivots, comparison: smtComparison,
                            focusIndex: focusIndex, live: !replay.isActive, symbol: market.symbol,
                            minuteBars: mondayMinutes)
    }

    /// One chart, or in compare mode the two markets stacked (side by side in landscape).
    @ViewBuilder
    private var charts: some View {
        if compareMode {
            GeometryReader { geometry in
                // Bố cục: chia dọc = side by side, chia ngang = stacked. Stacked, the two
                // frames touch: no time axis on the upper chart, the lower chart's OHLC inside.
                // Side by side the left chart has its price axis on the left, so the frames touch in the middle.
                let wide = splitColumns
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    chartPanel(timeAxis: wide, axisLeading: wide)
                        .frame(width: wide ? geometry.size.width / 2 : nil)
                    comparisonPanel
                        .frame(width: wide ? geometry.size.width / 2 : nil)
                }
                .background(theme.grid)
            }
        } else {
            chartPanel(timeAxis: true)
        }
    }

    /// Scroll and zoom follow the main chart; the price axis is its own.
    private var comparisonViewport: Binding<ChartViewport> {
        Binding(get: {
            var shared = viewport
            shared.manualPriceRange = comparisonPriceRange
            return shared
        }, set: { new in
            if new.visibleCount != viewport.visibleCount { viewport.visibleCount = new.visibleCount }
            if new.rightOffset != viewport.rightOffset { viewport.rightOffset = new.rightOffset }
            comparisonPriceRange = new.manualPriceRange
        })
    }

    private var comparisonPanel: some View {
        // Bar for bar with the main chart (same times), so both scroll together candle for candle.
        let candles = comparisonChartCandles.isEmpty ? [] : frameCache.aligned(comparisonChartCandles, to: chartCandles)
        var layer = comparisonCache.layer(candles: candles, barInterval: market.interval.seconds, settings: killzoneSettings,
                                          enabled: showKillzonePivots,
                                          focusIndex: viewport.rightOffset > 1 ? viewport.range(total: candles.count).upperBound - 1 : nil)
        // The main chart's SMT, at this market's own two highs (lows) on the same candles.
        if showKillzonePivots {
            let settings = killzoneSettings
            for div in killzoneLayer.output.smt where candles.indices.contains(div.otherStart) && candles.indices.contains(div.otherEnd) {
                layer.segments.append(ChartSegment(start: Double(div.otherStart), end: Double(div.otherEnd), price: div.otherStartPrice,
                                                   color: (div.bullish ? settings.smtBullColor : settings.smtBearColor).color,
                                                   width: 1.4 * CGFloat(settings.lineScale), label: div.bullish ? "SMT tăng" : "SMT giảm",
                                                   endPrice: div.otherEndPrice))
            }
        }
        let name = market.comparisonSymbol.map { Self.displayName($0) } ?? "—"
        return ZStack(alignment: .topTrailing) {
            if candles.count > 2 {
                CandleChart(candles: candles,
                            showVolume: false,
                            countdownInterval: replay.isActive ? nil : market.interval.seconds,
                            theme: theme,
                            sessionBoxes: layer.boxes,
                            segments: layer.segments,
                            verticalLines: layer.verticalLines,
                            notes: layer.notes,
                            timeEvents: replay.isActive ? [] : newsTimeEvents,
                            candleStyle: CandleStyle(rawValue: candleStyle) ?? .candles,
                            candleColors: frameCache.candleColors(candleColorsJSON),
                            timeZone: ChartTimeZones.zone(timeZoneID),
                            framed: true,
                            crosshairMode: crosshairMode,
                            showGrid: showGrid,
                            headerInside: true,
                            linkedCrosshair: $linkedCrosshairTime,
                            viewport: comparisonViewport)
                .standingOut(standOutOn)
            } else {
                VStack(spacing: 8) {
                    if let error = market.comparisonError {
                        Text(error).foregroundColor(theme.text)
                    } else if market.comparisonPairPending {
                        ProgressView()
                        Text("Đang tìm mã so sánh cho \(Self.displayName(market.symbol))…").foregroundColor(theme.text)
                    } else if market.comparisonSymbol == nil {
                        Text("Không có mã so sánh cho \(Self.displayName(market.symbol)).\nNhập mã trong cài đặt Killzones → SMT.")
                            .multilineTextAlignment(.center)
                            .foregroundColor(theme.text)
                    } else {
                        ProgressView()
                        Text("Đang tải \(name)…").foregroundColor(theme.text)
                    }
                }
                .font(.footnote)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.background)
            }
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(theme.grid.opacity(0.9)))
                .padding(.top, splitColumns ? 24 : 6)
                .padding(.trailing, 72)
                .allowsHitTesting(false)
        }
    }

    /// A tap on a free spot of the chart opens the ring there (not while drawing or picking a replay bar).
    private var ringTap: ((CGPoint) -> Void)? {
        guard tfRingOn, activeTool == nil, !replay.isPicking else { return nil }
        return { point in ringAt = point }
    }

    /// MT5's timeframe ring where the chart was tapped; a tap anywhere else closes it.
    @ViewBuilder
    private var ringOverlay: some View {
        if let at = ringAt {
            GeometryReader { geometry in
                let half = TimeframeRing.size / 2
                let x = min(max(at.x, half + 4), max(half + 4, geometry.size.width - half - 4))
                let y = min(max(at.y, half + 4), max(half + 4, geometry.size.height - half - 4))
                ZStack {
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture { ringAt = nil }
                    TimeframeRing(current: market.interval, color: TimeframeRingStyle.color(tfRingHex), compareOn: compareMode,
                                  onPick: { interval in ringAt = nil; selectInterval(interval) },
                                  onIndicators: { ringAt = nil; showIndicatorSheet = true },
                                  onCompare: { ringAt = nil; compareMode.toggle(); viewport.rightOffset = 0 },
                                  onSettings: { ringAt = nil; showAppSettings = true })
                        .position(x: x, y: y)
                }
            }
        }
    }

    private func chartPanel(timeAxis: Bool, axisLeading: Bool = false) -> some View {
        let axisInset: CGFloat = axisLeading ? 66 : 0
        let settings = killzoneSettings
        let layer = killzoneCache.layer(candles: chartCandles, barInterval: market.interval.seconds,
                                        settings: settings, enabled: showKillzonePivots, comparison: smtComparison,
                                        focusIndex: focusIndex, live: !replay.isActive, symbol: market.symbol,
                            minuteBars: mondayMinutes)
        return ZStack(alignment: .trailing) {
            CandleChart(candles: chartCandles,
                        overlays: overlays,
                        showVolume: showVolume,
                        countdownInterval: replay.isActive ? nil : market.interval.seconds,
                        theme: theme,
                        sessionBoxes: layer.boxes,
                        segments: layer.segments,
                        verticalLines: layer.verticalLines,
                        notes: layer.notes,
                        timeEvents: replay.isActive ? [] : newsTimeEvents,
                        bubbles: sharkBubbles,
                        maxBubbles: sharkMaxBubbles,
                        zones: sharkZones,
                        askPrice: liveQuote.ask > liveQuote.bid ? liveQuote.ask : nil,
                        priceLines: tradeLines,
                        onPriceLineDrag: { id, price, ended in tradeLineDragged(id: id, price: price, ended: ended) },
                        onPriceLineClose: { id in tradeLineClosed(id: id) },
                        onPriceLineCancel: { id in if pendingMove?.lineID != id { lineOverrides[id] = nil } },
                        onActiveLineGroup: { group in
                            guard group != selectedTradeGroup else { return }
                            selectedTradeGroup = group.flatMap { tradeInfo($0) == nil ? nil : $0 }
                            levelEdit = nil
                        },
                        onPickBar: replay.isPicking ? { index in
                            UISelectionFeedbackGenerator().selectionChanged()
                            replay.choose(index: index)
                        } : nil,
                        pickIndex: replay.isPicking ? replay.candidate : nil,
                        onNeedOlder: { loadOlderBars() },
                        showHighLowLabels: showHighLow,
                        drawings: hideDrawings ? [] : drawings,
                        drawingTool: activeTool,
                        selectedDrawingID: selectedDrawingID,
                        onDrawingCreated: { drawing in drawingCreated(drawing) },
                        onDrawingChanged: { drawing in store.updateDrawing(drawing, key: drawingKey) },
                        onSelectDrawing: { id in selectedDrawingID = id },
                        // No OHLC / EMA row over the chart: shown on it while the crosshair is out
                        // (full screen has its own OHLC line).
                        showHeader: !fullScreen,
                        headerOnCrosshair: true,
                        candleStyle: CandleStyle(rawValue: candleStyle) ?? .candles,
                        magnet: magnet,
                        candleColors: frameCache.candleColors(candleColorsJSON),
                        priceDecimals: priceDecimals,
                        timeZone: ChartTimeZones.zone(timeZoneID),
                        drawingsLocked: lockDrawings,
                        positionSizing: positionSizing,
                        framed: true,
                        crosshairMode: crosshairMode,
                        showTimeAxis: timeAxis,
                        showGrid: showGrid,
                        // Side by side: both headers inside, so the two frames make one rectangle.
                        headerInside: axisLeading,
                        axisLeading: axisLeading,
                        // The pending-order panel closes with a tap on the chart.
                        onBackgroundTap: orderTicket == nil ? nil : { orderTicket = nil },
                        onBackgroundTapAt: ringTap,
                        // Also in full screen, for the OHLC line of the bar under the crosshair.
                        linkedCrosshair: compareMode || fullScreen ? $linkedCrosshairTime : nil,
                        mascots: mascots,
                        mascotMood: { mascotMood($0) },
                        selectedMascotID: selectedMascotID,
                        onSelectMascot: { selectedMascotID = $0 },
                        onMascotMoved: { id, time, price in editMascot(id) { $0.time = time; $0.price = price } },
                        viewport: $viewport)
            .standingOut(standOutOn)
            .overlay { ringOverlay }
            .background(mascotWatcher)
        }
        .overlay(alignment: .leading) {
            if showDrawingBar {
                DrawingToolbar(activeTool: $activeTool, crosshair: $crosshairMode, magnet: $magnet, keepTool: $keepTool,
                               lockAll: $lockDrawings, hideDrawings: $hideDrawings, theme: theme,
                               onAllTools: { showDrawingTools = true },
                               onUndo: {
                                   store.undoDrawing(key: drawingKey)
                                   selectedDrawingID = nil
                               },
                               onRemoveAll: { confirmClear = true },
                               onMascot: { askMascot = true }) {
                    showDrawingBar = false
                    activeTool = nil
                }
                .padding(.leading, 6 + axisInset)
                .opacity(ChartLoupe.shared.active ? 0 : 1)
                .allowsHitTesting(!ChartLoupe.shared.active)
            }
        }
        .overlay(alignment: .topLeading) {
            // Bản vẽ → Hiển thị mục yêu thích trên Biểu đồ.
            if favoritesOnChart, !showDrawingBar {
                FavoriteToolsBar(activeTool: $activeTool, crosshair: $crosshairMode, theme: theme) { showDrawingTools = true }
                    .movableBar(FavoriteToolsBar.barKey)
                    .padding(.leading, 6 + axisInset)
                    .padding(.top, 40)
            }
        }
        .overlay(alignment: .topTrailing) {
            if showKillzonePivots, settings.config.showRangeTable {
                KillzoneRangeTable(layer: layer, settings: settings,
                                   decimals: priceDecimals ?? CandleChart.decimals(for: chartCandles.last?.close ?? 1),
                                   theme: theme)
                    .padding(.trailing, axisLeading ? 6 : 72)
                    .padding(.top, 40)
                    .allowsHitTesting(false)
                    .opacity(ChartLoupe.shared.active ? 0 : 1)
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
            if !replay.isActive, let group = selectedTradeGroup, let info = tradeInfo(group) {
                TradeLevelBar(info: info, edit: $levelEdit, theme: theme,
                              money: { price in tradeMoney(group, price) },
                              problem: { field, price in levelProblem(info, isPosition: !group.hasPrefix("mord"), field: field, price: price) },
                              onConfirm: { field, price in applyLevel(group, field: field, price: price) },
                              onClose: { selectedTradeGroup = nil; levelEdit = nil })
            }
            if replay.isActive {
                ReplayControlBar(replay: replay, profit: trader.account.balance - trader.account.startingBalance + trader.openProfit,
                                 trades: trader.account.history.count, theme: theme, onExit: { endReplay() })
            }
            }
            .padding(.bottom, 24)
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if let tool = activeTool {
                    HStack(spacing: 8) {
                        Text("\(tool.title): \(tool.hint)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white)
                        NextTemplateMenu(tool: tool)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.accent, in: Capsule())
                }
                if let id = selectedMascotID, let mascot = mascots.first(where: { $0.id == id }) {
                    mascotBar(mascot)
                }
                if let drawing = selectedDrawing {
                    DrawingActionsBar(drawing: drawing, theme: theme,
                                      onChange: { changed in drawingChanged(changed) },
                                      onEditText: {
                                          drawingText = drawing.text
                                          editingTextDrawing = drawing
                                      },
                                      onClone: {
                                          let copy = drawing.cloned(shift: market.interval.seconds * 5)
                                          store.addDrawing(copy, key: drawingKey)
                                          selectedDrawingID = copy.id
                                      },
                                      onSettings: { settingsDrawing = drawing },
                                      onDelete: {
                                          store.removeDrawing(drawing.id, key: drawingKey)
                                          selectedDrawingID = nil
                                      },
                                      onPlaceOrder: { demoOrderDrawing = drawing })
                    .movableBar(DrawingActionsBar.barKey)
                }
            }
            .padding(.top, 8)
        }
    }

    private var priceDecimals: Int? { precision >= 0 ? precision : nil }

    // MARK: - Demo trading

    /// Bars on the chart: the live feed, or the bars revealed so far in replay.
    private var chartCandles: [Candle] { replay.isActive ? replay.visibleCandles : market.candles }

    private var currentPrice: Double {
        if replay.isActive { return replay.visibleCandles.last?.close ?? 0 }
        if let t = market.ticker?.lastPrice { return t }
        // MT5 bars are bid prices: the live bid, not the last bar's close (a kept bar from before while a new
        // timeframe loads).
        if market.source == .mt5, let q = market.quote, q.bid > 0 { return q.bid }
        return market.candles.last?.close ?? 0
    }

    // MARK: - Replay and history

    private func loadOlderBars() {
        Task {
            let added = await market.loadOlder()
            if replay.isActive { replay.prepend(added) }
        }
    }

    private func toggleReplay() {
        if replay.isActive {
            endReplay()
        } else {
            orderTicket = nil
            replay.begin(candles: market.candles, symbolKey: market.symbolKey, trader: trader)
            viewport = .live
        }
    }

    private func endReplay() {
        guard let account = replay.end() else { return }
        viewport = .live
        let trades = account.history
        guard !trades.isEmpty || !account.positions.isEmpty else { return }
        let wins = trades.filter { $0.profit > 0 }.count
        let total = account.balance - account.startingBalance
        replaySummary = String(format: "%d lệnh đã đóng · thắng %d (%.0f%%)\nLãi/lỗ: %+.2f USD", trades.count, wins,
                               trades.isEmpty ? 0 : Double(wins) / Double(trades.count) * 100, total)
            + (account.positions.isEmpty ? "" : "\n\(account.positions.count) lệnh còn mở bị bỏ qua.")
    }

    /// Changes timeframe. In replay the replay stays at the same moment: the new
    /// timeframe's bars are loaded (older ones too if needed) and it goes on from there.
    private func selectInterval(_ interval: BinanceClient.Interval) {
        guard interval != market.interval else { return }
        if replay.isActive {
            replay.pause()
            replayResume = ReplayResume(time: replay.isPicking ? nil : replay.currentTime(barSeconds: market.interval.seconds),
                                        interval: interval)
        }
        viewport = .live
        market.select(interval: interval)
    }

    /// Waits for the new timeframe's bars, loads older ones until the replay moment is
    /// covered, then moves the replay onto them.
    private func resumeReplay(_ resume: ReplayResume) async {
        for _ in 0..<100 {
            if market.interval == resume.interval, market.status == .live, market.candles.count > 20 { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
        }
        guard market.interval == resume.interval, replay.isActive else { return }
        if let time = resume.time {
            // Enough bars before the moment to read the chart (50 bars), loading older ones if needed.
            for _ in 0..<10 {
                guard let first = market.candles.first,
                      first.time > time.addingTimeInterval(-50 * resume.interval.seconds) else { break }
                if await market.loadOlder().isEmpty { break }
            }
        }
        replay.switchTimeframe(candles: market.candles, until: resume.time, barSeconds: resume.interval.seconds)
        viewport = .live
        replayResume = nil
    }
    private var currentDecimals: Int { priceDecimals ?? CandleChart.decimals(for: currentPrice) }

    private var demoOrderTitle: String {
        guard let drawing = demoOrderDrawing, let levels = drawing.positionLevels else { return "" }
        let side = drawing.tool == .longPosition ? "MUA" : "BÁN"
        return "\(side) \(PaperTrader.lots(demoLots(for: drawing))) lot · SL \(CandleChart.format(levels.stop, currentDecimals)) · TP \(CandleChart.format(levels.target, currentDecimals))"
    }

    private func demoLots(for drawing: Drawing) -> Double {
        guard let levels = drawing.positionLevels,
              let lots = positionSizing?.lots(entry: levels.entry, stop: levels.stop) else { return defaultLots }
        return max(0.01, (lots * 100).rounded(.down) / 100)
    }

    private func placeDemoOrder(_ drawing: Drawing, market useMarket: Bool) {
        guard let levels = drawing.positionLevels, currentPrice > 0 else { return }
        let side: PaperAccount.Side = drawing.tool == .longPosition ? .long : .short
        let lots = demoLots(for: drawing)
        if tradesMT5 {
            let symbol = market.symbol
            if useMarket {
                sendMT5 { await mt5.market(symbol: symbol, side: side, lots: lots, stop: levels.stop, target: levels.target) }
            } else {
                sendMT5 { await mt5.pending(symbol: symbol, side: side, lots: lots, entry: levels.entry,
                                            stop: levels.stop, target: levels.target) }
            }
            demoOrderDrawing = nil
            return
        }
        if useMarket {
            if side == .long {
                trader.buy(symbol: market.symbolKey, lots: lots, price: currentPrice, stop: levels.stop, target: levels.target)
            } else {
                trader.sell(symbol: market.symbolKey, lots: lots, price: currentPrice, stop: levels.stop, target: levels.target)
            }
        } else {
            trader.placePending(symbol: market.symbolKey, side: side, lots: lots, entry: levels.entry, stop: levels.stop,
                                target: levels.target, currentPrice: currentPrice)
        }
        demoOrderDrawing = nil
    }

    /// Typical bar range, used to place a new limit order and its SL/TP.
    private var defaultDistance: Double {
        let recent = chartCandles.suffix(20)
        let average = recent.isEmpty ? 0 : recent.reduce(0) { $0 + ($1.high - $1.low) } / Double(recent.count)
        return average > 0 ? average : max(currentPrice * 0.001, 1e-6)
    }

    /// Bid/ask to show and trade at: the live quote, or the chart price for both.
    private var liveQuote: LiveMarket.Quote {
        if !replay.isActive, let q = market.quote, q.bid > 0, q.ask >= q.bid, q.ask - q.bid < currentPrice * 0.01 {
            return q
        }
        return LiveMarket.Quote(bid: currentPrice, ask: currentPrice)
    }

    /// Where orders go, shown in the order sheet.
    private var orderAccountLabel: String {
        if replay.isActive { return "Tài khoản replay" }
        if tradesMT5 {
            let login = mt5.state?.login.map { "#\($0)" } ?? ""
            return "MT5 \(login) · \(mt5.isReal ? "TIỀN THẬT" : "demo")"
        }
        return "Tài khoản demo trong app"
    }

    private func toggleTicket() {
        if orderTicket != nil {
            orderTicket = nil
        } else {
            openTicket(side: .long, kind: .limit)
        }
    }

    private func openTicket(side: PaperAccount.Side, kind: OrderTicket.Kind) {
        guard currentPrice > 0 else { return }
        let auto = AutoStops.enabled ? autoStopDistance : nil
        if orderTicket == nil { ticketDetent = Self.ticketCompact }
        var ticket = OrderTicket.make(side: side, kind: kind, bid: liveQuote.bid, ask: liveQuote.ask,
                                      distance: defaultDistance, stopDistance: auto,
                                      targetDistance: auto.map { $0 * AutoStops.riskReward })
        // A limit / stop line opens in the middle of the chart in view, SL / TP inside it.
        if let view = visiblePriceRange {
            let span = view.upperBound - view.lowerBound
            ticket.center(in: (view.lowerBound + span * 0.22)...(view.upperBound - span * 0.08),
                          bid: liveQuote.bid, ask: liveQuote.ask, distance: defaultDistance)
        }
        orderTicket = ticket
    }

    /// The chart's price range in view: the one set by dragging the price axis, or the candles in view.
    private var visiblePriceRange: ClosedRange<Double>? {
        if let manual = viewport.manualPriceRange { return manual }
        let candles = chartCandles
        guard candles.count > 1 else { return nil }
        let range = viewport.range(total: candles.count).clamped(to: 0..<candles.count)
        guard !range.isEmpty else { return nil }
        let shown = candles[range]
        guard let low = shown.map(\.low).min(), let high = shown.map(\.high).max(), high > low else { return nil }
        return low...high
    }

    private func submitTicket() {
        guard let t = orderTicket, currentPrice > 0, t.problem(bid: liveQuote.bid, ask: liveQuote.ask) == nil else { return }
        if t.kind == .market {
            marketOrder(t.side, stop: t.stop, target: t.target)
        } else if tradesMT5 {
            let symbol = market.symbol, lots = defaultLots
            sendMT5 { await mt5.pending(symbol: symbol, side: t.side, lots: lots, entry: t.entry, stop: t.stop, target: t.target) }
        } else {
            // The demo account decides limit or stop from where the entry is against the price.
            let reference = t.side == .long ? liveQuote.ask : liveQuote.bid
            trader.placePending(symbol: market.symbolKey, side: t.side, lots: defaultLots, entry: t.entry,
                                stop: t.stop, target: t.target, currentPrice: reference)
        }
        orderTicket = nil
    }

    /// SL distance from the automatic SL/TP settings (falls back to 3 bar ranges).
    private var autoStopDistance: Double {
        AutoStops.stopDistance(lots: defaultLots, contractSize: PaperAccount.contractSize(for: market.symbolKey),
                               typicalRange: defaultDistance) ?? defaultDistance * 3
    }

    /// On an MT5 chart orders go to the broker account on the VPS.
    /// Members trade only the demo account, never the owner's MT5 account.
    private var tradesMT5: Bool { market.source == .mt5 && !replay.isActive && !memberFeed.memberMode }

    /// Runs an MT5 order (no confirmation, also on a real account).
    private func sendMT5(_ order: @escaping () async -> Void) {
        Task { await order() }
    }

    /// SELL at the bid or BUY at the ask. One-click orders get the automatic
    /// SL/TP when that option is on; the order sheet passes its own.
    private func marketOrder(_ side: PaperAccount.Side, stop givenStop: Double?? = nil, target givenTarget: Double?? = nil) {
        guard currentPrice > 0 else { return }
        let fill = side == .long ? liveQuote.ask : liveQuote.bid
        var stop: Double?, target: Double?
        if let givenStop, let givenTarget {
            stop = givenStop
            target = givenTarget
        } else if AutoStops.enabled, AutoStops.applyToMarket {
            let distance = autoStopDistance
            stop = fill - side.sign * distance
            target = fill + side.sign * distance * AutoStops.riskReward
        }
        if tradesMT5 {
            let symbol = market.symbol, lots = defaultLots
            sendMT5 { await mt5.market(symbol: symbol, side: side, lots: lots, stop: stop, target: target) }
            return
        }
        if side == .long {
            trader.buy(symbol: market.symbolKey, lots: defaultLots, price: fill, stop: stop, target: target)
        } else {
            trader.sell(symbol: market.symbolKey, lots: defaultLots, price: fill, stop: stop, target: target)
        }
    }

    /// ✕ on a trade line: close the position, cancel the order or the draft.
    private func tradeLineClosed(id: String) {
        let parts = id.split(separator: "|").map(String.init)
        guard parts.count >= 2 else { return }
        switch parts[0] {
        case "mpos":
            if let ticket = Int(parts[1]) { sendMT5 { await mt5.close(ticket) } }
        case "mord":
            if let ticket = Int(parts[1]) { Task { await mt5.cancel(ticket) } }
        case "pos":
            if let p = trader.account.positions.first(where: { $0.id.uuidString == parts[1] }) { trader.close(p) }
        case "ord":
            if let o = trader.account.pending.first(where: { $0.id.uuidString == parts[1] }) { trader.cancel(o) }
        case "ticket":
            orderTicket = nil
        default:
            break
        }
    }

    /// Green when moving from `entry` to `price` makes money, red when it loses.
    private func moneyColor(side: PaperAccount.Side, entry: Double, price: Double) -> Color {
        (price - entry) * side.sign >= 0 ? theme.up : theme.down
    }

    /// Bar on which a position was opened, for its entry marker.
    private func openIndex(_ time: Date) -> Int? {
        chartCandles.lastIndex { $0.time <= time }
    }

    /// Money made or lost if price moves from `entry` to `price`.
    private func money(side: PaperAccount.Side, lots: Double, entry: Double, price: Double) -> String {
        let value = (price - entry) * side.sign * lots * PaperAccount.contractSize(for: market.symbolKey)
        return String(format: "%+.2f USD", value)
    }

    /// Draggable trade lines (MT5 style): positions with their SL/TP, pending
    /// orders and the limit order being placed.
    private var tradeLines: [ChartPriceLine] {
        let key = market.symbolKey
        let red = theme.down, green = theme.up, blue = Color(red: 0.161, green: 0.384, blue: 1.0)
        func value(_ id: String, _ price: Double) -> Double { lineOverrides[id] ?? levelPreview(id) ?? price }
        var lines: [ChartPriceLine] = []

        if tradesMT5 {
            lines += mt5Lines(value: value)
        }
        for p in trader.account.positions where p.symbol == key && !tradesMT5 {
            let id = "pos|\(p.id.uuidString)"
            let profit = trader.profit(p) ?? 0
            if let dragged = lineOverrides[id + "|entry"] {
                // Dragging away from the entry sets a new SL or TP.
                let isProfit = (dragged - p.entryPrice) * p.side.sign > 0
                lines.append(ChartPriceLine(id: id + "|entry", price: dragged, color: isProfit ? green : red,
                                            label: "\(isProfit ? "TP" : "SL") \(money(side: p.side, lots: p.lots, entry: p.entryPrice, price: dragged))",
                                            dash: [5, 3]))
            }
            lines.append(ChartPriceLine(id: id + "|entry", price: p.entryPrice, color: p.side == .long ? blue : red,
                                        label: "\(p.side == .long ? "BUY" : "SELL") \(QuickTradePanel.lotText(p.lots))",
                                        dash: [6, 4], handleFraction: 0.42,
                                        value: String(format: "%+.2f", profit), valueColor: profit >= 0 ? green : red,
                                        markerIndex: openIndex(p.openTime), closable: true, entryStyle: true))
            if let stop = p.stop ?? levelPreview(id + "|sl") {
                let price = value(id + "|sl", stop)
                lines.append(ChartPriceLine(id: id + "|sl", price: price, color: red, label: "SL", dash: [4, 4], handleFraction: 0.42,
                                            value: money(side: p.side, lots: p.lots, entry: p.entryPrice, price: price),
                                            valueColor: moneyColor(side: p.side, entry: p.entryPrice, price: price)))
            }
            if let target = p.target ?? levelPreview(id + "|tp") {
                let price = value(id + "|tp", target)
                lines.append(ChartPriceLine(id: id + "|tp", price: price, color: green, label: "TP", dash: [4, 4], handleFraction: 0.42,
                                            value: money(side: p.side, lots: p.lots, entry: p.entryPrice, price: price),
                                            valueColor: moneyColor(side: p.side, entry: p.entryPrice, price: price)))
            }
        }

        for o in trader.account.pending where o.symbol == key && !tradesMT5 {
            let id = "ord|\(o.id.uuidString)"
            let entry = value(id + "|entry", o.entry)
            let kind = (entry > currentPrice) == (o.side == .long) ? "STOP" : "LIMIT"
            lines.append(ChartPriceLine(id: id + "|entry", price: entry, color: o.side == .long ? blue : red,
                                        label: "\(o.side == .long ? "BUY" : "SELL") \(kind) \(QuickTradePanel.lotText(o.lots))",
                                        handleFraction: 0.55, closable: true))
            if let stop = o.stop {
                let price = value(id + "|sl", stop + (entry - o.entry))
                lines.append(ChartPriceLine(id: id + "|sl", price: price, color: red,
                                            label: "SL", dash: [4, 4], handleFraction: 0.55,
                                            value: money(side: o.side, lots: o.lots, entry: entry, price: price),
                                            valueColor: moneyColor(side: o.side, entry: entry, price: price)))
            }
            if let target = o.target {
                let price = value(id + "|tp", target + (entry - o.entry))
                lines.append(ChartPriceLine(id: id + "|tp", price: price, color: green,
                                            label: "TP", dash: [4, 4], handleFraction: 0.55,
                                            value: money(side: o.side, lots: o.lots, entry: entry, price: price),
                                            valueColor: moneyColor(side: o.side, entry: entry, price: price)))
            }
        }

        // Signals of the owner this phone follows: purple, not draggable.
        for signal in memberFeed.openSignals(matching: market.symbol) {
            let id = "sig|\(signal.id)"
            let purple = SignalRow.purple
            lines.append(ChartPriceLine(id: id + "|entry", price: signal.entry, color: purple,
                                        label: "📣 \(signal.isBuy ? "MUA" : "BÁN") tín hiệu", dash: [2, 3], draggable: false,
                                        value: signal.move.map { String(format: "%+.2f", $0) } ?? "",
                                        valueColor: (signal.move ?? 0) >= 0 ? green : red))
            if let stop = signal.stop {
                lines.append(ChartPriceLine(id: id + "|sl", price: stop, color: purple.opacity(0.8), label: "📣 SL",
                                            dash: [2, 3], draggable: false))
            }
            if let target = signal.target {
                lines.append(ChartPriceLine(id: id + "|tp", price: target, color: purple.opacity(0.8), label: "📣 TP",
                                            dash: [2, 3], draggable: false))
            }
        }

        if var t = orderTicket {
            // While the entry is dragged the order already shows the side it will take.
            if t.isPending, let dragged = lineOverrides["ticket|entry"] {
                t.move(to: dragged, bid: liveQuote.bid, ask: liveQuote.ask)
            }
            let open = t.openPrice(bid: liveQuote.bid, ask: liveQuote.ask)
            let entry = t.isPending ? t.entry : open
            if t.isPending {
                lines.append(ChartPriceLine(id: "ticket|entry", price: entry, color: t.side == .long ? blue : red,
                                            label: "\(t.name) \(QuickTradePanel.lotText(defaultLots))",
                                            handleFraction: 0.42, closable: true))
            }
            if let stop = t.stop {
                let price = value("ticket|sl", stop)
                lines.append(ChartPriceLine(id: "ticket|sl", price: price, color: red, label: "SL", dash: [4, 4],
                                            handleFraction: 0.42,
                                            value: money(side: t.side, lots: defaultLots, entry: entry, price: price),
                                            valueColor: moneyColor(side: t.side, entry: entry, price: price)))
            }
            if let target = t.target {
                let price = value("ticket|tp", target)
                lines.append(ChartPriceLine(id: "ticket|tp", price: price, color: green, label: "TP", dash: [4, 4],
                                            handleFraction: 0.42,
                                            value: money(side: t.side, lots: defaultLots, entry: entry, price: price),
                                            valueColor: moneyColor(side: t.side, entry: entry, price: price)))
            }
        }
        return lines
    }

    /// The MT5 account's positions and pending orders on this symbol, like the demo lines.
    private func mt5Lines(value: (String, Double) -> Double) -> [ChartPriceLine] {
        let red = theme.down, green = theme.up, blue = Color(red: 0.161, green: 0.384, blue: 1.0)
        let tag = mt5.isReal ? "" : " (demo)"
        var lines: [ChartPriceLine] = []
        for p in mt5.positions(market.symbol) {
            let id = "mpos|\(p.ticket)"
            let side = p.paperSide
            if let dragged = lineOverrides[id + "|entry"] {
                // Dragging away from the entry: the SL or TP it will set, live under the finger.
                let isProfit = (dragged - p.entry) * side.sign > 0
                lines.append(ChartPriceLine(id: id + "|entry", price: dragged, color: isProfit ? green : red,
                                            label: "\(isProfit ? "TP" : "SL") \(money(side: side, lots: p.lots, entry: p.entry, price: dragged))",
                                            dash: [5, 3]))
            }
            // Money moves with every tick, not only when the VPS reports (every 2 s).
            let profit = p.liveProfit(bid: liveQuote.bid, ask: liveQuote.ask)
            lines.append(ChartPriceLine(id: id + "|entry", price: p.entry, color: side == .long ? blue : red,
                                        label: "\(side == .long ? "BUY" : "SELL") \(QuickTradePanel.lotText(p.lots))\(tag)",
                                        dash: [6, 4], handleFraction: 0.42,
                                        value: String(format: "%+.2f", profit),
                                        valueColor: profit >= 0 ? green : red,
                                        markerIndex: openIndex(Date(timeIntervalSince1970: p.time)), closable: true, entryStyle: true))
            if let stop = p.stop ?? levelPreview(id + "|sl") {
                let price = value(id + "|sl", stop)
                lines.append(ChartPriceLine(id: id + "|sl", price: price, color: red, label: "SL", dash: [4, 4], handleFraction: 0.42,
                                            value: money(side: side, lots: p.lots, entry: p.entry, price: price),
                                            valueColor: moneyColor(side: side, entry: p.entry, price: price)))
            }
            if let target = p.target ?? levelPreview(id + "|tp") {
                let price = value(id + "|tp", target)
                lines.append(ChartPriceLine(id: id + "|tp", price: price, color: green, label: "TP", dash: [4, 4], handleFraction: 0.42,
                                            value: money(side: side, lots: p.lots, entry: p.entry, price: price),
                                            valueColor: moneyColor(side: side, entry: p.entry, price: price)))
            }
        }
        for o in mt5.orders(market.symbol) {
            let id = "mord|\(o.ticket)"
            let side = o.paperSide
            let entry = value(id + "|entry", o.entry)
            lines.append(ChartPriceLine(id: id + "|entry", price: entry, color: side == .long ? blue : red,
                                        label: "\(side == .long ? "BUY" : "SELL") \(o.kind.uppercased()) \(QuickTradePanel.lotText(o.lots))\(tag)",
                                        handleFraction: 0.55, closable: true))
            if let stop = o.stop.map({ $0 + (entry - o.entry) }) ?? levelPreview(id + "|sl") {
                let price = value(id + "|sl", stop)
                lines.append(ChartPriceLine(id: id + "|sl", price: price, color: red, label: "SL", dash: [4, 4],
                                            handleFraction: 0.55,
                                            value: money(side: side, lots: o.lots, entry: entry, price: price),
                                            valueColor: moneyColor(side: side, entry: entry, price: price)))
            }
            if let target = o.target.map({ $0 + (entry - o.entry) }) ?? levelPreview(id + "|tp") {
                let price = value(id + "|tp", target)
                lines.append(ChartPriceLine(id: id + "|tp", price: price, color: green, label: "TP", dash: [4, 4],
                                            handleFraction: 0.55,
                                            value: money(side: side, lots: o.lots, entry: entry, price: price),
                                            valueColor: moneyColor(side: side, entry: entry, price: price)))
            }
        }
        return lines
    }

    /// A dragged MT5 line: new SL/TP for a position, new entry/SL/TP for a pending order.
    private func mt5LineDragged(kind: String, ticket: Int, field: String, price: Double) {
        let rejected = { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        if kind == "mpos", let p = mt5.positions(market.symbol).first(where: { $0.ticket == ticket }) {
            let lossSide = (price - currentPrice) * p.paperSide.sign < 0
            var stop = p.stop, target = p.target
            let setsStop: Bool
            switch field {
            case "sl": guard lossSide else { return rejected() }; stop = price; setsStop = true
            case "tp": guard !lossSide else { return rejected() }; target = price; setsStop = false
            case "entry": if lossSide { stop = price } else { target = price }; setsStop = lossSide
            default: return
            }
            let old = setsStop ? p.stop : p.target
            confirmMove(lineID: "mpos|\(ticket)|\(field)", price: price,
                        message: "\(setsStop ? "SL" : "TP") \(Self.displayName(p.symbol)) #\(ticket): \(old.map(priceText) ?? "–") → \(priceText(price))"
                            + " (\(money(side: p.paperSide, lots: p.lots, entry: p.entry, price: price)))") {
                await mt5.modify(ticket, stop: stop, target: target)
            }
        } else if kind == "mord", let o = mt5.orders(market.symbol).first(where: { $0.ticket == ticket }) {
            var entry = o.entry, stop = o.stop, target = o.target
            switch field {
            case "entry":
                let shift = price - o.entry
                entry = price
                stop = stop.map { $0 + shift }
                target = target.map { $0 + shift }
            case "sl":
                guard (price - o.entry) * o.paperSide.sign < 0 else { return rejected() }
                stop = price
            case "tp":
                guard (price - o.entry) * o.paperSide.sign > 0 else { return rejected() }
                target = price
            default: return
            }
            let name = field == "sl" ? "SL" : field == "tp" ? "TP" : "Giá chờ"
            let old: Double? = field == "sl" ? o.stop : field == "tp" ? o.target : Optional(o.entry)
            confirmMove(lineID: "mord|\(ticket)|\(field)", price: price,
                        message: "\(name) \(Self.displayName(o.symbol)) #\(ticket): \(old.map(priceText) ?? "–") → \(priceText(price))") {
                await mt5.modify(ticket, entry: entry, stop: stop, target: target)
            }
        }
    }

    /// The SL / TP the bar is setting, for the line with this id ("mpos|123|sl").
    private func levelPreview(_ id: String) -> Double? {
        guard let group = selectedTradeGroup, let edit = levelEdit, id == "\(group)|\(edit.field)" else { return nil }
        return edit.price
    }

    /// The picked order for the SL / TP bar: MT5 positions and pending orders, demo positions.
    private func tradeInfo(_ group: String) -> TradeLevelBar.Info? {
        let parts = group.split(separator: "|").map(String.init)
        guard parts.count == 2 else { return nil }
        let pip = TradeLevelBar.pip(for: market.symbol)
        let decimals = priceDecimals ?? CandleChart.decimals(for: currentPrice > 0 ? currentPrice : 1)
        let side = { (s: PaperAccount.Side) in s == .long ? "BUY" : "SELL" }
        switch parts[0] {
        case "mpos":
            guard let t = Int(parts[1]), let p = mt5.positions(market.symbol).first(where: { $0.ticket == t }) else { return nil }
            return .init(title: "\(side(p.paperSide)) \(QuickTradePanel.lotText(p.lots)) · #\(t)", side: p.paperSide, entry: p.entry,
                         stop: p.stop, target: p.target, pip: pip, decimals: decimals)
        case "mord":
            guard let t = Int(parts[1]), let o = mt5.orders(market.symbol).first(where: { $0.ticket == t }) else { return nil }
            return .init(title: "\(side(o.paperSide)) \(o.kind.uppercased()) \(QuickTradePanel.lotText(o.lots)) · #\(t)", side: o.paperSide,
                         entry: o.entry, stop: o.stop, target: o.target, pip: pip, decimals: decimals)
        case "pos":
            guard let p = trader.account.positions.first(where: { $0.id.uuidString == parts[1] }) else { return nil }
            return .init(title: "\(side(p.side)) \(QuickTradePanel.lotText(p.lots)) · demo", side: p.side, entry: p.entryPrice,
                         stop: p.stop, target: p.target, pip: pip, decimals: decimals)
        default:
            return nil
        }
    }

    private func tradeMoney(_ group: String, _ price: Double) -> String {
        let parts = group.split(separator: "|").map(String.init)
        if parts.first == "mpos", let t = Int(parts[1]), let p = mt5.positions(market.symbol).first(where: { $0.ticket == t }) {
            return money(side: p.paperSide, lots: p.lots, entry: p.entry, price: price)
        }
        if parts.first == "mord", let t = Int(parts[1]), let o = mt5.orders(market.symbol).first(where: { $0.ticket == t }) {
            return money(side: o.paperSide, lots: o.lots, entry: o.entry, price: price)
        }
        if parts.first == "pos", let p = trader.account.positions.first(where: { $0.id.uuidString == parts[1] }) {
            return money(side: p.side, lots: p.lots, entry: p.entryPrice, price: price)
        }
        return ""
    }

    /// Why the level would be refused: on the wrong side of the entry, or (an open position) of the price now.
    private func levelProblem(_ info: TradeLevelBar.Info, isPosition: Bool, field: String, price: Double) -> String? {
        let isStop = field == "sl", name = isStop ? "SL" : "TP"
        if (price - info.entry) * info.side.sign * (isStop ? -1 : 1) <= 0 {
            return "\(name) phải ở phía \(isStop ? "lỗ" : "lời") của giá vào"
        }
        if isPosition, currentPrice > 0 {
            let lossSide = (price - currentPrice) * info.side.sign < 0
            if isStop, !lossSide { return "SL phải \(info.side == .long ? "thấp" : "cao") hơn giá hiện tại \(priceText(currentPrice))" }
            if !isStop, lossSide { return "TP phải \(info.side == .long ? "cao" : "thấp") hơn giá hiện tại \(priceText(currentPrice))" }
        }
        return nil
    }

    /// Xác nhận in the bar: the new SL / TP to MT5 (or the demo account).
    private func applyLevel(_ group: String, field: String, price: Double) {
        let parts = group.split(separator: "|").map(String.init)
        guard parts.count == 2 else { return }
        let isStop = field == "sl"
        switch parts[0] {
        case "mpos":
            guard let t = Int(parts[1]), let p = mt5.positions(market.symbol).first(where: { $0.ticket == t }) else { return }
            sendMT5 { await mt5.modify(t, stop: isStop ? price : p.stop, target: isStop ? p.target : price) }
        case "mord":
            guard let t = Int(parts[1]), let o = mt5.orders(market.symbol).first(where: { $0.ticket == t }) else { return }
            sendMT5 { await mt5.modify(t, entry: o.entry, stop: isStop ? price : o.stop, target: isStop ? o.target : price) }
        case "pos":
            guard let p = trader.account.positions.first(where: { $0.id.uuidString == parts[1] }) else { return }
            trader.modify(p, stop: isStop ? price : p.stop, target: isStop ? p.target : price)
        default:
            break
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Holds the line at its new price and asks before anything goes to MT5.
    private func confirmMove(lineID: String, price: Double, message: String, send: @escaping () async -> Void) {
        lineOverrides[lineID] = price
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingMove = PendingMove(lineID: lineID, message: message, send: send)
    }

    private func priceText(_ price: Double) -> String {
        CandleChart.format(price, priceDecimals ?? CandleChart.decimals(for: price))
    }

    /// Applies a dragged trade line: moves SL/TP, pending entries or the limit draft.
    private func tradeLineDragged(id: String, price: Double, ended: Bool) {
        guard ended else {
            lineOverrides[id] = price
            return
        }
        lineOverrides[id] = nil
        let parts = id.split(separator: "|").map(String.init)
        guard parts.count >= 2 else { return }
        let field = parts.last ?? ""
        let rejected = { UINotificationFeedbackGenerator().notificationOccurred(.error) }

        switch parts[0] {
        case "mpos", "mord":
            if let ticket = Int(parts[1]) { mt5LineDragged(kind: parts[0], ticket: ticket, field: field, price: price) }
        case "ticket":
            guard var t = orderTicket else { return }
            switch field {
            case "entry":
                // SL and TP move with the entry; under the price it is a Buy Limit, over it a Sell Limit.
                t.move(to: price, bid: liveQuote.bid, ask: liveQuote.ask)
            case "sl": t.stop = price
            case "tp": t.target = price
            default: break
            }
            orderTicket = t
        case "pos":
            guard let p = trader.account.positions.first(where: { $0.id.uuidString == parts[1] }) else { return }
            let now = trader.price(market.symbolKey) ?? currentPrice
            // SL must stay on the losing side of the current price, TP on the winning side.
            let lossSide = (price - now) * p.side.sign < 0
            switch field {
            case "sl":
                if lossSide { trader.modify(p, stop: price, target: p.target) } else { rejected() }
            case "tp":
                if !lossSide { trader.modify(p, stop: p.stop, target: price) } else { rejected() }
            case "entry":
                if lossSide { trader.modify(p, stop: price, target: p.target) } else { trader.modify(p, stop: p.stop, target: price) }
            default: break
            }
        case "ord":
            guard let o = trader.account.pending.first(where: { $0.id.uuidString == parts[1] }) else { return }
            var entry = o.entry, stop = o.stop, target = o.target
            switch field {
            case "entry":
                // SL and TP move with the entry.
                let shift = price - o.entry
                entry = price
                stop = stop.map { $0 + shift }
                target = target.map { $0 + shift }
            case "sl":
                guard (price - o.entry) * o.side.sign < 0 else { return rejected() }
                stop = price
            case "tp":
                guard (price - o.entry) * o.side.sign > 0 else { return rejected() }
                target = price
            default: break
            }
            trader.modifyPending(o, entry: entry, stop: stop, target: target, currentPrice: currentPrice)
        default:
            break
        }
    }

    private var positionSizing: PositionSizing? {
        accountBalance > 0 ? PositionSizing(balance: accountBalance, riskPercent: riskPercent, contractSize: contractSize) : nil
    }

    private var selectedDrawing: Drawing? {
        guard let id = selectedDrawingID else { return nil }
        return drawings.first { $0.id == id }
    }

    private func drawingCreated(_ new: Drawing) {
        // Starts with the look last used for this tool.
        var drawing = new
        if let style = DrawingStyles.defaultStyle(for: drawing.tool) { drawing.style = style }
        if let label = DrawingStyles.takeNextText(for: drawing.tool), !label.isEmpty { drawing.text = label }
        if drawing.tool == .text {
            drawingText = ""
            editingTextDrawing = drawing
        } else {
            store.addDrawing(drawing, key: drawingKey)
            selectedDrawingID = keepTool ? nil : drawing.id
        }
        if !keepTool || drawing.tool == .text { activeTool = nil }
        hideDrawings = false
    }

    /// Saves an edited drawing; a new look becomes the default for its tool.
    private func drawingChanged(_ changed: Drawing) {
        if let old = drawings.first(where: { $0.id == changed.id }), old.style != changed.style {
            DrawingStyles.setDefault(changed.style, for: changed.tool)
        }
        store.updateDrawing(changed, key: drawingKey)
    }

    /// "Dòng tiền cá mập" of the chart's bars (nil when off).
    private var sharkFlow: SharkFlow.Output? {
        guard showSharkFlow else { return nil }
        return frameCache.sharkFlow(chartCandles, multiple: sharkMultiple)
    }

    /// "CẦU 4012.50 – 4015.00 · 12%" under the price, "CUNG …" above it.
    private var sharkZones: [ChartZone] {
        guard sharkZonesOn, let flow = sharkFlow else { return [] }
        let decimals = priceDecimals ?? CandleChart.decimals(for: chartCandles.last?.close ?? 1)
        return flow.zones.map { z in
            ChartZone(start: z.start, top: z.top, bottom: z.bottom,
                      label: "\(z.demand ? "CẦU" : "CUNG") \(CandleChart.format(z.bottom, decimals)) – \(CandleChart.format(z.top, decimals)) · \(Int((z.strength * 100).rounded()))%",
                      color: z.demand ? theme.up : theme.down)
        }
    }

    private var sharkBubbles: [ChartBubble] {
        sharkFlow?.sharks.map { ChartBubble(index: $0.index, buying: $0.buying, ratio: $0.ratio) } ?? []
    }

    private var overlays: [ChartLine] {
        var lines: [ChartLine] = []
        if showEMA200 {
            lines.append(ChartLine(title: "EMA(200)", values: frameCache.ema200(chartCandles.map { $0.close }, candles: chartCandles),
                                   color: Color(red: 1.0, green: 0.596, blue: 0.0)))
        }
        return lines + customIndicators.overlays
    }

    private var selectedIndicators: [CustomIndicator] {
        let ids = LiveIndicators.ids(liveIndicatorIDs)
        return store.indicators.filter { ids.contains($0.id) }
    }

    /// The ticked custom indicators computed on the chart's bars.
    private var customIndicators: IndicatorRenderer {
        indicatorCache.render(selectedIndicators, candles: chartCandles, library: store.library,
                              timeZone: store.config.timeZone)
    }

    /// Indicators that draw in their own panel (RSI-like), under the chart.
    @ViewBuilder
    private var indicatorPanes: some View {
        let rendered = customIndicators
        if !rendered.panes.isEmpty, chartCandles.count > 2 {
            let times = chartCandles.map(\.time)
            let range = viewport.range(total: chartCandles.count)
            VStack(spacing: 0) {
                ForEach(rendered.panes.prefix(3)) { pane in
                    ZStack(alignment: .topLeading) {
                        PaneChartView(times: times, lines: pane.lines, range: range)
                            .padding(.leading, 4)
                            .padding(.top, 14)
                        Button { store.showIndicators = true } label: {
                            Text(pane.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.primaryText)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 6)
                        .padding(.top, 2)
                    }
                    .frame(height: 96)
                    .overlay(alignment: .top) { Rectangle().fill(theme.grid).frame(height: 1) }
                }
            }
            .background(theme.background)
        }
    }

    // MARK: - Mascots

    /// Loads the symbol's mascots, follows closed trades, and asks which one to add.
    private var mascotWatcher: some View {
        Color.clear
            .task(id: drawingKey) {
                mascots = MascotStore.load(drawingKey)
                selectedMascotID = nil
            }
            .onChange(of: trader.account.history.count) { old, new in
                if new > old, let trade = trader.account.history.last { mascotTrade = (trade.profit >= 0, Date()) }
            }
            .onChange(of: mt5.state?.deals.count ?? 0) { old, new in
                if new > old, let deal = mt5.state?.deals.max(by: { $0.time < $1.time }) { mascotTrade = (deal.profit >= 0, Date()) }
            }
            .confirmationDialog("Thêm nhân vật lên biểu đồ", isPresented: $askMascot, titleVisibility: .visible) {
                Button("👧 Cô gái phe MUA (vui khi giá lên)") { addMascot(.buyer) }
                Button("👦 Chàng trai phe BÁN (vui khi giá xuống)") { addMascot(.seller) }
                if !mascots.isEmpty {
                    Button("Xoá \(mascots.count) nhân vật trên mã này", role: .destructive) { saveMascots([]) }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Nhân vật đứng trên giá, kéo để dời chỗ. Vui khi giá đi đúng phe, khóc khi đi ngược, hồi hộp trước tin đỏ, ăn mừng hay tức điên khi lệnh đóng.")
            }
    }

    private func mascotMood(_ mascot: ChartMascot) -> MascotMood {
        let now = Date()
        let trade = mascotTrade.flatMap { now.timeIntervalSince($0.at) < 25 ? $0.win : nil }
        let newsSoon = !replay.isActive && todaysRedNews.contains { $0.time > now && $0.time.timeIntervalSince(now) < 900 }
        return MascotMood.of(chartCandles, wantsUp: mascot.kind.wantsUp, newsSoon: newsSoon, tradeResult: trade)
    }

    private func saveMascots(_ list: [ChartMascot]) {
        mascots = list
        if let id = selectedMascotID, !list.contains(where: { $0.id == id }) { selectedMascotID = nil }
        MascotStore.save(list, for: drawingKey)
    }

    private func editMascot(_ id: UUID, _ change: (inout ChartMascot) -> Void) {
        var list = mascots
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[i])
        saveMascots(list)
    }

    /// A new mascot right of the middle of the chart, standing on the last price.
    private func addMascot(_ kind: ChartMascot.Kind) {
        let candles = chartCandles
        guard let last = candles.last else { return }
        let range = viewport.range(total: candles.count)
        let share = 0.55 + Double(mascots.count % 3) * 0.13
        let index = min(candles.count - 1, max(0, range.lowerBound + Int(Double(range.count) * share)))
        let mascot = ChartMascot(kind: kind, time: candles[index].time, price: last.close)
        saveMascots(mascots + [mascot])
        selectedMascotID = mascot.id
    }

    /// The picked mascot: size, the other side, delete.
    private func mascotBar(_ mascot: ChartMascot) -> some View {
        HStack(spacing: 14) {
            Text(mascot.kind.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Button { editMascot(mascot.id) { $0.size = max(60, $0.size - 20) } } label: { Image(systemName: "minus.magnifyingglass") }
                .accessibilityLabel("Nhỏ lại")
            Button { editMascot(mascot.id) { $0.size = min(260, $0.size + 20) } } label: { Image(systemName: "plus.magnifyingglass") }
                .accessibilityLabel("To lên")
            Button { editMascot(mascot.id) { $0.kind = $0.kind == .buyer ? .seller : .buyer } } label: { Image(systemName: "arrow.left.arrow.right") }
                .accessibilityLabel("Đổi phe")
            Button(role: .destructive) { saveMascots(mascots.filter { $0.id != mascot.id }) } label: { Image(systemName: "trash") }
                .accessibilityLabel("Xoá")
            Button { selectedMascotID = nil } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Xong")
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundColor(theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.background, in: Capsule())
        .overlay(Capsule().stroke(theme.accent.opacity(0.6), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    // MARK: - Session and news info

    /// Red USD news of today (chart time zone), grouped by time, for the time axis.
    /// How long the news verdict replaces the money-flow lines.
    static let newsFlashSeconds: TimeInterval = 60

    /// A red USD news released less than a minute ago.
    private func releasedNews(at now: Date) -> (time: Date, events: [EconomicEvent])? {
        todaysRedNews.first { now >= $0.time && now < $0.time.addingTimeInterval(Self.newsFlashSeconds) }
    }

    /// The next red news still to come or just out: its price is noted at release.
    private var nextNewsTime: Date? {
        let now = Date()
        return todaysRedNews.first { $0.time.addingTimeInterval(Self.newsFlashSeconds) > now }?.time
    }

    /// Waits for the release and notes the price then, to measure the reaction.
    private func noteNewsPrice() async {
        guard let time = nextNewsTime, newsReference[time] == nil else { return }
        let wait = time.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        guard !Task.isCancelled, newsReference[time] == nil else { return }
        if Date().timeIntervalSince(time) < 5, currentPrice > 0 {
            newsReference[time] = currentPrice
        } else if market.interval.seconds <= 60,
                  let before = chartCandles.last(where: { $0.time < time }) {
            // Opened late: the close of the bar before the release.
            newsReference[time] = before.close
        }
    }

    /// "📰 CPI m/m vừa ra" and what gold did since: up = bad news for USD, good for gold.
    private func newsFlash(_ flash: (time: Date, events: [EconomicEvent]), now: Date) -> some View {
        let first = flash.events.first
        var title = Self.shortNewsTitle(first?.title ?? "Tin USD")
        if flash.events.count > 1 { title += " +\(flash.events.count - 1)" }
        let left = max(0, Int(flash.time.addingTimeInterval(Self.newsFlashSeconds).timeIntervalSince(now)))
        let details = [first?.forecast.isEmpty == false ? "dự báo \(first!.forecast)" : nil,
                       first?.previous.isEmpty == false ? "trước \(first!.previous)" : nil].compactMap { $0 }
        let verdict = newsVerdict(reference: newsReference[flash.time])
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text("📰 \(title) vừa ra").foregroundColor(theme.primaryText).fontWeight(.semibold)
                if !details.isEmpty { Text(details.joined(separator: " · ")).foregroundColor(theme.text) }
                Spacer(minLength: 4)
                Text("\(left)s").foregroundColor(theme.text).monospacedDigit()
            }
            Text(verdict.text).foregroundColor(verdict.color).fontWeight(.semibold)
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    /// Gold's move since the release: clearly up = the news was bad for USD (good for gold).
    private func newsVerdict(reference: Double?) -> (text: String, color: Color) {
        guard let reference, reference > 0, currentPrice > 0 else {
            return ("Đang đo phản ứng giá…", theme.text)
        }
        let move = currentPrice - reference
        let decimals = priceDecimals ?? CandleChart.decimals(for: currentPrice)
        let moveText = String(format: "%+.\(decimals)f", move)
        let isGold = ["XAU", "XAG", "PAXG", "GOLD", "SILVER"].contains { market.symbol.uppercased().hasPrefix($0) }
        // About 0.4 USD on gold at 4000: smaller moves say nothing yet.
        if abs(move) < currentPrice * 0.0001 {
            return ("Giá gần như đứng yên (\(moveText)) → chưa rõ tốt hay xấu", theme.text)
        }
        if !isGold {
            return ("Giá \(move > 0 ? "tăng" : "giảm") \(moveText) từ lúc ra tin", move > 0 ? theme.up : theme.down)
        }
        return move > 0
            ? ("Tin XẤU cho USD → TỐT cho vàng (vàng \(moveText))", theme.up)
            : ("Tin TỐT cho USD → XẤU cho vàng (vàng \(moveText))", theme.down)
    }

    private var todaysRedNews: [(time: Date, events: [EconomicEvent])] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ChartTimeZones.zone(timeZoneID)
        let today = MarketNews.goldEvents(news.events, minimum: .high).filter { calendar.isDateInToday($0.date) }
        let grouped = Dictionary(grouping: today, by: \.date)
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    private var newsTimeEvents: [ChartTimeEvent] {
        todaysRedNews.map { item in
            var label = Self.shortNewsTitle(item.events.first?.title ?? "")
            if item.events.count > 1 { label += " +\(item.events.count - 1)" }
            label += " " + clockText(item.time)
            let past = item.time < Date()
            return ChartTimeEvent(time: item.time, label: label, color: Self.newsRed.opacity(past ? 0.55 : 1))
        }
    }

    static let newsRed = Color(red: 0.91, green: 0.2, blue: 0.24)

    static func shortNewsTitle(_ title: String) -> String {
        title.count > 16 ? String(title.prefix(15)) + "…" : title
    }

    private func clockText(_ date: Date) -> String {
        frameCache.clock(date, zone: timeZoneID)
    }

    /// Bố cục: one chart, or two (this market and the correlated one, SMT on both)
    /// stacked (chia ngang).
    private var layoutButton: some View {
        Menu {
            Button { compareMode = false; viewport.rightOffset = 0 } label: {
                Label("1 biểu đồ", systemImage: compareMode ? "rectangle" : "checkmark")
            }
            Button {
                compareMode = true
                viewport.rightOffset = 0
            } label: {
                Label("Chia ngang 2 (trên / dưới)", systemImage: compareMode ? "checkmark" : "rectangle.split.1x2")
            }
        } label: {
            Image(systemName: compareMode ? "rectangle.split.1x2.fill" : "rectangle")
                .font(.system(size: 15))
                .foregroundColor(compareMode ? .white : theme.primaryText)
                .frame(width: 27, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(compareMode ? theme.accent : .clear))
        }
        .accessibilityLabel("Bố cục")
    }

    /// The next red news of the day; tap for the News tab.
    @ViewBuilder
    private var newsInfo: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let next = todaysRedNews.first(where: { $0.time > context.date }) {
                Button { store.selectedTab = .news } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Self.newsRed).frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Self.shortNewsTitle(next.events.first?.title ?? ""))
                                .foregroundColor(theme.primaryText)
                            Text("\(clockText(next.time)) · sau \(Self.duration(next.time.timeIntervalSince(context.date)))")
                                .foregroundColor(theme.text)
                        }
                    }
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return minutes >= 60 ? "\(minutes / 60)g\(String(format: "%02d", minutes % 60))" : "\(minutes)p"
    }

    private var symbolMenu: some View {
        Button { showSymbolPicker = true } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(LinearGradient(colors: [BinanceTheme.yellow, .orange], startPoint: .top, endPoint: .bottom))
                    .frame(width: 22, height: 22)
                    .overlay(Text(String(market.symbol.prefix(1))).font(.system(size: 11, weight: .bold)).foregroundColor(.white))
                Text(Self.displayName(market.symbol))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(theme.text)
            }
        }
    }

    private func runAfterSheet() {
        let action = afterSheet
        afterSheet = nil
        action?()
    }

    private func toolbarIcon(_ systemName: String, active: Bool) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .regular))
            .foregroundColor(active ? theme.accent : theme.primaryText)
            .frame(width: 27, height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(active ? theme.accent.opacity(0.14) : .clear))
    }

    private func toolbarButton(_ systemName: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolbarIcon(systemName, active: active) }
    }

    // MARK: - Helpers

    private func saveText() {
        guard var drawing = editingTextDrawing else { return }
        drawing.text = drawingText
        if store.drawings(for: drawingKey).contains(where: { $0.id == drawing.id }) {
            store.updateDrawing(drawing, key: drawingKey)
        } else {
            store.addDrawing(drawing, key: drawingKey)
        }
        selectedDrawingID = drawing.id
        editingTextDrawing = nil
    }

    private func open(symbol: String, source: LiveSource = .binance) {
        let cleaned = WatchItem.clean(symbol, source: source)
        guard !cleaned.isEmpty else { return }
        if replay.isActive { endReplay() }
        viewport = .live
        selectedDrawingID = nil
        // MT5 second bars come from Binance, which has gold, silver and crypto only: else 1m.
        let noSeconds = source == .mt5 && market.interval.isSeconds && LiveMarket.binanceFeed(for: cleaned) == nil
        market.select(source: source, symbol: cleaned, interval: noSeconds ? .m1 : nil)
    }

    private func open(oanda instrument: String) {
        guard OandaSettings.hasToken else {
            pendingOandaInstrument = instrument
            showOandaSettings = true
            return
        }
        if replay.isActive { endReplay() }
        viewport = .live
        selectedDrawingID = nil
        market.select(source: .oanda, symbol: instrument)
    }

    static func displayName(_ symbol: String) -> String {
        if symbol.contains("_") { return symbol.replacingOccurrences(of: "_", with: "") }
        for quote in ["USDT", "FDUSD", "USDC", "BTC"] where symbol.hasSuffix(quote) && symbol.count > quote.count {
            return "\(symbol.dropLast(quote.count))/\(quote)"
        }
        return symbol
    }

    static func label(_ interval: BinanceClient.Interval) -> String {
        switch interval {
        case .d1: return "1D"
        case .w1: return "1W"
        default: return interval.rawValue
        }
    }

    static func compact(_ value: Double) -> String {
        switch value {
        case 1e9...: return String(format: "%.2fB", value / 1e9)
        case 1e6...: return String(format: "%.2fM", value / 1e6)
        case 1e3...: return String(format: "%.2fK", value / 1e3)
        default: return String(format: "%.2f", value)
        }
    }
}
