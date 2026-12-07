import SwiftUI

/// "Giới hạn quỹ": a prop firm account's loss limits as the server works them out (/mt5/prop, server 10.4+) — what
/// is left of today's and of the overall loss, and the P/L with commission and swap, today and since the start.
struct PropState: Decodable, Equatable {
    struct Preset: Decodable, Equatable { var name: String; var note: String? }

    var enabled: Bool
    var detected: String?
    var preset: String?
    var presets: [String: Preset]?
    var size: Double?
    var dailyPct: Double?
    var maxPct: Double?
    var basis: String?
    var equity: Double?
    var dailyBase: Double?
    var dailyLimit: Double?
    var dailyUsed: Double?
    var dailyRoom: Double?
    var dailyFloor: Double?
    var maxLimit: Double?
    var maxRoom: Double?
    var maxFloor: Double?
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
    var maxUsed: Double { max(0, (size ?? 0) - (equity ?? 0)) }
    var maxUsedPct: Double {
        guard let limit = maxLimit, limit > 0 else { return 0 }
        return min(100, maxUsed / limit * 100)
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
            bar("Lỗ tối đa (\(Self.pct(prop.maxPct)) vốn \(PropState.money(prop.size)))", used: prop.maxUsed, limit: prop.maxLimit,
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

    init(prop: PropState, onSave: @escaping ([String: Any]) -> Void) {
        self.prop = prop
        self.onSave = onSave
        _preset = State(initialValue: prop.preset ?? "custom")
        _size = State(initialValue: prop.size.map { String(format: "%g", $0) } ?? "")
        _daily = State(initialValue: prop.dailyPct.map { String(format: "%g", $0) } ?? "")
        _maxLoss = State(initialValue: prop.maxPct.map { String(format: "%g", $0) } ?? "")
        _basis = State(initialValue: prop.basis ?? "max")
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
                        var body: [String: Any] = ["basis": basis]
                        if let v = Double(size.replacingOccurrences(of: ",", with: ".")) { body["size"] = v }
                        if let v = Double(daily.replacingOccurrences(of: ",", with: ".")) { body["dailyPct"] = v }
                        if let v = Double(maxLoss.replacingOccurrences(of: ",", with: ".")) { body["maxPct"] = v }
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
