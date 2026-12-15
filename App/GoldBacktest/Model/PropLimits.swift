import SwiftUI

/// "Giới hạn quỹ": a prop firm account's loss limits as the server works them out (/mt5/prop, server 10.4+) — what
/// is left of today's and of the overall loss, and the P/L with commission and swap, today and since the start.
struct PropState: Decodable, Equatable {
    struct Preset: Decodable, Equatable { var name: String; var note: String? }
    /// The day's start: its equity read at the server's midnight, or typed in by hand (server 11.4+).
    struct DayStart: Decodable, Equatable { var balance: Double?; var equity: Double?; var approx: Bool?; var manual: Bool? }

    var enabled: Bool
    var detected: String?
    var preset: String?
    var presets: [String: Preset]?
    var size: Double?
    var dailyPct: Double?
    var maxPct: Double?
    var basis: String?
    var dayStart: DayStart?
    var equity: Double?
    var dailyBase: Double?
    var dailyLimit: Double?
    var dailyUsed: Double?
    var dailyRoom: Double?
    var dailyFloor: Double?
    var maxLimit: Double?
    var maxRoom: Double?
    var maxFloor: Double?
    /// "static" (from the starting balance) or "trailing" (from the account's highest point, server 10.9+).
    var maxMode: String?
    var peak: Double?
    var maxDrawn: Double?
    var todayPL: Double?
    var todayClosed: Double?
    var todayComm: Double?
    var todaySwap: Double?
    var totalPL: Double?
    var totalClosed: Double?
    var totalComm: Double?
    var totalSwap: Double?
    var resetIn: Double?

    var presetName: String { presets?[preset ?? ""]?.name ?? "Tự đặt" }
    var dailyUsedPct: Double {
        guard let limit = dailyLimit, limit > 0 else { return 0 }
        return min(100, max(0, (dailyUsed ?? 0) / limit * 100))
    }
    var maxUsed: Double { maxDrawn ?? max(0, (size ?? 0) - (equity ?? 0)) }
    var maxLocked: Bool?
    /// Trailing from the highest point: "trailing" locks at the starting balance (UZO's "locking trail"),
    /// "trailing-open" never locks (server 11.1+).
    var trailing: Bool { maxMode == "trailing" || maxMode == "trailing-open" }
    var maxTitle: String {
        let pct = PropLimitsCard.pct(maxPct)
        switch maxMode {
        case "trailing":
            return maxLocked == true ? "Lỗ tối đa (\(pct), trailing đã khoá ở vốn ban đầu \(PropState.money(size)))"
                : "Lỗ tối đa (\(pct) từ đỉnh \(PropState.money(peak)), trailing khoá ở vốn \(PropState.money(size)))"
        case "trailing-open": return "Lỗ tối đa (\(pct) từ đỉnh \(PropState.money(peak)), trailing không khoá)"
        default: return "Lỗ tối đa (\(pct) vốn \(PropState.money(size)))"
        }
    }
    var maxUsedPct: Double {
        guard let limit = maxLimit, limit > 0 else { return 0 }
        return min(100, maxUsed / limit * 100)
    }

    /// The limits at the live equity (the account read every 2 s, moved by the live price), between the
    /// server's reads of the limits every 10 s: what follows the equity is worked out here.
    func live(equity eq: Double?) -> PropState {
        guard let eq, let was = equity else { return self }
        var p = self
        p.equity = eq
        if let f = dailyFloor { p.dailyRoom = eq - f }
        if let b = dailyBase { p.dailyUsed = max(0, b - eq) }
        if trailing, let top = peak ?? size, let limit = maxLimit {
            // The floor is max % under the highest point (UZO: HWM × 94 % for 6 %).
            let high = max(top, eq)
            var floor = maxPct.map { high * (1 - $0 / 100) } ?? high - limit
            if maxMode == "trailing", let start = size {
                p.maxLocked = floor >= start - 0.005
                floor = min(floor, start)
            }
            p.peak = high
            p.maxFloor = floor
            p.maxLimit = high - floor
        }
        if let f = p.maxFloor { p.maxRoom = eq - f }
        if maxDrawn != nil, let limit = p.maxLimit, let room = p.maxRoom { p.maxDrawn = max(0, limit - room) }
        if let t = todayPL { p.todayPL = t + eq - was }
        if let s = size { p.totalPL = eq - s }
        return p
    }

    static func level(_ pct: Double) -> Color { pct >= 80 ? .red : pct >= 50 ? .orange : .green }
    static func money(_ v: Double?) -> String {
        guard let v else { return "–" }
        return (v < 0 ? "−" : "") + String(format: "%.2f$", abs(v))
    }
    static func signed(_ v: Double?) -> String {
        guard let v else { return "–" }
        return (v >= 0 ? "+" : "−") + String(format: "%.2f$", abs(v))
    }
}

extension RemoteBotClient {
    func mt5Prop() async throws -> PropState {
        try JSONDecoder().decode(PropState.self, from: await send("/mt5/prop", timeout: 15))
    }

    func mt5PropSave(_ object: [String: Any]) async throws -> PropState {
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(PropState.self, from: await send("/mt5/prop", method: "POST", body: body, timeout: 15))
    }
}

/// The limits card: a bar for today's loss and one for the overall loss (green → orange → red), the P/L with
/// commission and swap, and its settings.
struct PropLimitsCard: View {
    let prop: PropState
    var onSave: ([String: Any]) -> Void
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🏦 Giới hạn quỹ · \(prop.presetName)").font(.headline)
                Spacer()
                Button { editing = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
            }
            bar("Lỗ trong ngày (\(Self.pct(prop.dailyPct)))", used: prop.dailyUsed ?? 0, limit: prop.dailyLimit,
                pct: prop.dailyUsedPct, room: prop.dailyRoom, floor: prop.dailyFloor)
            bar(prop.maxTitle, used: prop.maxUsed, limit: prop.maxLimit,
                pct: prop.maxUsedPct, room: prop.maxRoom, floor: prop.maxFloor)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                row("Hôm nay (cả lệnh đang mở)", PropState.signed(prop.todayPL), prop.todayPL)
                row("Hôm nay đã chốt", PropState.signed(prop.todayClosed), prop.todayClosed)
                row("Hoa hồng / swap hôm nay", "\(PropState.money(prop.todayComm)) / \(PropState.money(prop.todaySwap))", nil)
                row("Từ đầu (equity − vốn)", PropState.signed(prop.totalPL), prop.totalPL)
                row("Đã chốt từ đầu (gồm phí)", PropState.signed(prop.totalClosed), prop.totalClosed)
                row("Tổng hoa hồng / swap", "\(PropState.money(prop.totalComm)) / \(PropState.money(prop.totalSwap))", nil)
            }
            .font(.footnote)
            if let reset = prop.resetIn {
                Text("Ngày mới (giờ máy chủ MT5) sau \(Int(reset) / 3600)h\(String(format: "%02d", Int(reset) % 3600 / 60)). Số liệu để tham khảo: quy định chính thức của quỹ là chuẩn.")
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $editing) { PropSettingsSheet(prop: prop, onSave: onSave) }
    }

    static func pct(_ v: Double?) -> String { v.map { String(format: "%g%%", $0) } ?? "–" }

    private func bar(_ title: String, used: Double, limit: Double?, pct: Double, room: Double?, floor: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("còn \(PropState.money(room))").font(.subheadline.weight(.bold)).foregroundColor(PropState.level(pct))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule().fill(PropState.level(pct)).frame(width: geo.size.width * pct / 100)
                }
            }
            .frame(height: 8)
            Text("đã dùng \(PropState.money(used)) / \(PropState.money(limit)) (\(Int(pct))%) · equity không dưới \(PropState.money(floor))")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private func row(_ title: String, _ value: String, _ sign: Double?) -> some View {
        GridRow {
            Text(title).foregroundColor(.secondary)
            Text(value).bold().foregroundColor(sign.map { $0 >= 0 ? .green : .red } ?? .primary)
        }
    }
}

/// The limits' settings: the firm / program (its preset), the starting balance, both percentages and what the
/// daily limit is measured from; or "not a prop account".
struct PropSettingsSheet: View {
    let prop: PropState
    var onSave: ([String: Any]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preset: String
    @State private var size: String
    @State private var daily: String
    @State private var maxLoss: String
    @State private var basis: String
    @State private var maxMode: String
    @State private var dayStart: String
    @State private var hwm: String

    init(prop: PropState, onSave: @escaping ([String: Any]) -> Void) {
        self.prop = prop
        self.onSave = onSave
        _preset = State(initialValue: prop.preset ?? "custom")
        _size = State(initialValue: prop.size.map { String(format: "%g", $0) } ?? "")
        _daily = State(initialValue: prop.dailyPct.map { String(format: "%g", $0) } ?? "")
        _maxLoss = State(initialValue: prop.maxPct.map { String(format: "%g", $0) } ?? "")
        _basis = State(initialValue: prop.basis ?? "max")
        _maxMode = State(initialValue: prop.maxMode ?? "static")
        _dayStart = State(initialValue: prop.dayStart?.equity.map { String(format: "%g", $0) } ?? "")
        _hwm = State(initialValue: prop.peak.map { String(format: "%.2f", $0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Quỹ / chương trình", selection: $preset) {
                        ForEach((prop.presets ?? [:]).keys.sorted(), id: \.self) { key in
                            Text(prop.presets?[key]?.name ?? key).tag(key)
                        }
                    }
                    .onChange(of: preset) { _, value in
                        onSave(["preset": value])
                        dismiss()
                    }
                    if let note = prop.presets?[preset]?.note { Text(note).font(.caption).foregroundColor(.secondary) }
                }
                Section("Giới hạn") {
                    TextField("Vốn ban đầu ($)", text: $size).keyboardType(.decimalPad)
                    TextField("Lỗ ngày tối đa (%)", text: $daily).keyboardType(.decimalPad)
                    TextField("Lỗ tối đa (%)", text: $maxLoss).keyboardType(.decimalPad)
                    Picker("Mốc lỗ ngày", selection: $basis) {
                        Text("Lớn hơn của balance / equity đầu ngày").tag("max")
                        Text("Balance đầu ngày").tag("balance")
                        Text("Vốn ban đầu").tag("initial")
                    }
                    Picker("Lỗ tối đa tính từ", selection: $maxMode) {
                        Text("Vốn ban đầu (cố định)").tag("static")
                        Text("Đỉnh cao nhất, khoá ở vốn ban đầu (locking trail)").tag("trailing")
                        Text("Đỉnh cao nhất, không khoá").tag("trailing-open")
                    }
                    TextField("Equity đầu ngày hôm nay ($) — trống: server tự ghi", text: $dayStart).keyboardType(.decimalPad)
                    if prop.trailing {
                        TextField("Đỉnh equity (HWM, $)", text: $hwm).keyboardType(.decimalPad)
                        Button("Tính lại đỉnh") {
                            onSave(["resetPeak": true])
                            dismiss()
                        }
                    }
                }
                Section {
                    Button("Không phải tài khoản quỹ (ẩn)", role: .destructive) {
                        onSave(["enabled": false])
                        dismiss()
                    }
                }
            }
            .navigationTitle("Giới hạn quỹ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        var body: [String: Any] = ["basis": basis, "maxMode": maxMode]
                        if let v = Double(size.replacingOccurrences(of: ",", with: ".")) { body["size"] = v }
                        if let v = Double(daily.replacingOccurrences(of: ",", with: ".")) { body["dailyPct"] = v }
                        if let v = Double(maxLoss.replacingOccurrences(of: ",", with: ".")) { body["maxPct"] = v }
                        if prop.trailing, let v = Double(hwm.replacingOccurrences(of: ",", with: ".")), abs(v - (prop.peak ?? 0)) >= 0.005 {
                            body["peak"] = v
                        }
                        let was = prop.dayStart?.equity.map { String(format: "%g", $0) } ?? ""
                        let typed = dayStart.trimmingCharacters(in: .whitespaces)
                        if typed != was {
                            if typed.isEmpty { body["dayStart"] = NSNull() }
                            else if let v = Double(typed.replacingOccurrences(of: ",", with: ".")) { body["dayStart"] = v }
                        }
                        onSave(body)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// One line over the order buttons on an MT5 chart of a prop account: what is left before each limit.
struct PropChip: View {
    let prop: PropState

    var body: some View {
        let worst = max(prop.dailyUsedPct, prop.maxUsedPct)
        Text("🏦 Lỗ ngày còn \(PropState.money(prop.dailyRoom)) · tối đa còn \(PropState.money(prop.maxRoom))")
            .font(.caption.weight(.semibold))
            .foregroundColor(PropState.level(worst))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Color(.secondarySystemBackground)))
            .frame(maxWidth: .infinity)
    }
}

/// "Mục tiêu ngày" (/mt5/daylock, server 10.5+): the day's profit target (closed P/L, commission and swap counted)
/// and the lock on new orders until the next day — by itself once the target is reached, or by hand.
struct DayLockState: Decodable, Equatable {
    var target: Double?
    var auto: Bool?
    var locked: Bool?
    var untilText: String?
    var why: String?
    var closed: Double?
    var withOpen: Double?
    var resetIn: Double?

    var isLocked: Bool { locked == true }
    var progress: Double {
        guard let target, target > 0 else { return 0 }
        return min(100, max(0, (closed ?? 0) / target * 100))
    }
}

extension RemoteBotClient {
    func mt5DayLock() async throws -> DayLockState {
        try JSONDecoder().decode(DayLockState.self, from: await send("/mt5/daylock", timeout: 15))
    }

    func mt5DayLockSave(_ object: [String: Any]) async throws -> DayLockState {
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(DayLockState.self, from: await send("/mt5/daylock", method: "POST", body: body, timeout: 15))
    }
}

/// The day's target card: the closed P/L against it, the target and "lock by itself", and the lock / unlock button.
struct DayLockCard: View {
    let state: DayLockState
    var onSave: ([String: Any]) -> Void
    @State private var target = ""
    @State private var confirmLock = false
    @State private var confirmUnlock = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🎯 Mục tiêu ngày").font(.headline)
                Spacer()
                if state.isLocked {
                    Text("🔒 ĐÃ KHOÁ").font(.caption.bold()).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.red))
                }
            }
            if state.isLocked {
                Text("Không đặt được lệnh mới tới \(state.untilText ?? "") (giờ VN) — \(state.why ?? ""). Lệnh đang mở vẫn đóng / dời SL TP được.")
                    .font(.footnote).foregroundColor(.red)
            }
            HStack {
                Text("Đã chốt hôm nay").foregroundColor(.secondary)
                Spacer()
                Text(PropState.signed(state.closed) + ((state.target ?? 0) > 0 ? String(format: " / %.2f$", state.target ?? 0) : ""))
                    .bold().foregroundColor((state.closed ?? 0) >= 0 ? .green : .red)
            }
            .font(.subheadline)
            if (state.target ?? 0) > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.18))
                        Capsule().fill(Color.green).frame(width: geo.size.width * state.progress / 100)
                    }
                }
                .frame(height: 8)
            }
            Text("Cả lệnh đang mở: \(PropState.signed(state.withOpen))").font(.caption).foregroundColor(.secondary)
            HStack {
                TextField("Mục tiêu ngày ($, đã chốt)", text: $target).keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                Button("Lưu") {
                    onSave(["target": Double(target.replacingOccurrences(of: ",", with: ".")) ?? 0])
                }
                .buttonStyle(.bordered)
            }
            Toggle("Đủ mục tiêu thì tự khoá", isOn: Binding(get: { state.auto ?? true }, set: { onSave(["auto": $0]) }))
                .font(.subheadline)
            if state.isLocked {
                Button("🔓 Mở khoá (trade tiếp hôm nay)") { confirmUnlock = true }
                    .buttonStyle(.bordered)
            } else {
                Button("🔒 Khoá ngay tới hết ngày") { confirmLock = true }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
            Text("Khoá chỉ chặn lệnh MỚI đặt từ app / web; lệnh đặt tay trong MT5 trên máy Windows không bị chặn.")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
        .onAppear { target = (state.target ?? 0) > 0 ? String(format: "%g", state.target ?? 0) : "" }
        .confirmationDialog("Khoá đặt lệnh mới tới hết ngày?", isPresented: $confirmLock, titleVisibility: .visible) {
            Button("Khoá", role: .destructive) { onSave(["lock": true]) }
        } message: { Text("Lệnh đang mở vẫn đóng / dời SL TP được.") }
        .confirmationDialog("Mở khoá để trade tiếp hôm nay?", isPresented: $confirmUnlock, titleVisibility: .visible) {
            Button("Mở khoá", role: .destructive) { onSave(["lock": false]) }
        } message: { Text("Bạn đã khoá để giữ kỷ luật — chắc chắn chứ?") }
    }
}

/// Over the order buttons: locked until when, or the day's P/L against the target.
struct DayLockChip: View {
    let state: DayLockState

    var body: some View {
        Text(state.isLocked ? "🔒 Đã khoá tới \(state.untilText ?? "")"
             : "🎯 Hôm nay \(PropState.signed(state.closed)) / \(String(format: "%.2f$", state.target ?? 0))")
            .font(.caption.weight(.semibold))
            .foregroundColor(state.isLocked ? .red : (state.progress >= 100 ? .green : .orange))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Color(.secondarySystemBackground)))
            .frame(maxWidth: .infinity)
    }
}
