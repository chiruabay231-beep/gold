import Foundation
import Observation
import Security
import CryptoKit
import BacktestKit

/// Address (UserDefaults) and password (Keychain, this device only) of the VPS bot server.
enum RemoteBotSettings {
    private static let urlKey = "vps.url"
    private static let service = "GoldBacktest.vps"
    private static let account = "password"

    static var url: String {
        get { UserDefaults.standard.string(forKey: urlKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: urlKey) }
    }

    static var password: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let text = String(data: data, encoding: .utf8), !text.isEmpty
        else { return nil }
        return text
    }

    static func savePassword(_ password: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var item = base
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecValueData as String] = Data(trimmed.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }

    static func client() -> RemoteBotClient? {
        guard let password, let url = RemoteBotClient.normalizedURL(url) else { return nil }
        return RemoteBotClient(baseURL: url, password: password)
    }
}

/// What the server reports on /status.
struct RemoteStatus: Decodable {
    struct Settings: Decodable {
        var source = "binance_futures"
        var symbol = "XAUUSDT"
        var interval = "1m"
        var broker = "paper"
        var strategyName = ""
        var lots = 0.01
        var riskPercent = 0.0
        var allowLong = true
        var allowShort = true
        var reverse = true

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Settings()
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? d.source
            symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? d.symbol
            interval = try c.decodeIfPresent(String.self, forKey: .interval) ?? d.interval
            broker = try c.decodeIfPresent(String.self, forKey: .broker) ?? d.broker
            strategyName = try c.decodeIfPresent(String.self, forKey: .strategyName) ?? d.strategyName
            lots = try c.decodeIfPresent(Double.self, forKey: .lots) ?? d.lots
            riskPercent = try c.decodeIfPresent(Double.self, forKey: .riskPercent) ?? d.riskPercent
            allowLong = try c.decodeIfPresent(Bool.self, forKey: .allowLong) ?? d.allowLong
            allowShort = try c.decodeIfPresent(Bool.self, forKey: .allowShort) ?? d.allowShort
            reverse = try c.decodeIfPresent(Bool.self, forKey: .reverse) ?? d.reverse
        }

        private enum CodingKeys: String, CodingKey {
            case source, symbol, interval, broker, strategyName, lots, riskPercent, allowLong, allowShort, reverse
        }
    }

    struct Account: Decodable {
        var mode: String?
        var balance: Double?
        var equity: Double?
        var openProfit: Double?
        var currency: String?
        var login: Int?
        var server: String?
        var error: String?
    }

    struct Position: Decodable, Identifiable {
        var id: String
        var symbol: String
        var side: String
        var lots: Double
        var entryPrice: Double
        var stop: Double?
        var target: Double?
        var openTime: Double?
        var profit: Double?

        var isLong: Bool { side == "long" }
    }

    struct Telegram: Decodable {
        var configured: Bool?
        var linked: Bool?
    }

    struct MT5: Decodable {
        var error: String?
        var connected: Bool?
        var tradingEnabled: Bool?
        var maxLots: Double?
    }

    var version: String?
    var running: Bool
    var settings: Settings?
    var price: Double?
    var bars: Int?
    var lastBarTime: Double?
    var error: String?
    var tunnelURL: String?
    var account: Account?
    var positions: [Position]?
    var telegram: Telegram?
    var mt5: MT5?
}

struct RemoteLogEntry: Decodable, Identifiable {
    var time: Double
    var text: String
    var id: String { "\(time)-\(text)" }
}

struct RemoteTrade: Decodable, Identifiable {
    var id: String
    var symbol: String
    var side: String
    var lots: Double?
    var exitPrice: Double?
    var exitTime: Double?
    var profit: Double?
    var reason: String?

    var uniqueID: String { "\(id)-\(exitTime ?? 0)" }
}

/// Settings sent with /start.
struct RemoteStartRequest: Encodable {
    var source: String
    var symbol: String
    var interval: String
    var broker: String
    var strategy: StrategyDefinition
    var strategyName: String
    var indicators: [CustomIndicator]
    var config: BacktestConfig
    var lots: Double
    var riskPercent: Double
    var allowLong: Bool
    var allowShort: Bool
    var reverse: Bool
    var rules: TradeManagement
}

/// HTTP client for bot-server/bot_server.py.
struct RemoteBotClient {
    var baseURL: URL
    var password: String

    struct ServerError: LocalizedError {
        var message: String
        /// HTTP status (403 = refused: a member locked or expired).
        var code = 0
        var errorDescription: String? { message }
    }

    /// Accepts "abc.trycloudflare.com" or a full URL.
    static func normalizedURL(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.lowercased().hasPrefix("http") { t = "https://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        guard let url = URL(string: t), url.host != nil else { return nil }
        return url
    }

    func send(_ path: String, method: String = "GET", body: Data? = nil,
                          timeout: TimeInterval = 25) async throws -> Data {
        try await request(path, method: method, body: body, timeout: timeout)
    }

    /// A member's client (the invite code): its messages never mention the server.
    private var isMember: Bool { MemberSettings.code == password }

    /// The server could not be reached at this address (VPS off, or a new address).
    private struct Unreachable: Error { var code: Int }

    /// One request; when the address no longer answers, the server's new address is
    /// looked up (the VPS posts it to ntfy.sh) and the request sent again there.
    private func request(_ path: String, method: String = "GET", body: Data? = nil,
                         timeout: TimeInterval = 25) async throws -> Data {
        do {
            return try await attempt(path, method: method, body: body, timeout: timeout)
        } catch let failure as Unreachable {
            if let moved = await URLRelay.shared.newAddress(password: password, current: baseURL) {
                var retry = self
                retry.baseURL = moved
                if let data = try? await retry.attempt(path, method: method, body: body, timeout: timeout) {
                    return data
                }
            }
            if isMember {
                throw ServerError(message: "Chưa nhận được tín hiệu, đang thử kết nối lại…")
            }
            throw ServerError(message: failure.code == 0
                ? "Không kết nối được máy chủ VPS. Nếu VPS vừa khởi động lại, app sẽ tự tìm địa chỉ mới sau ít phút."
                : "Bot trên VPS không chạy (lỗi \(failure.code)). Đợi 1–2 phút nếu vừa cập nhật; nếu vẫn lỗi, khởi động lại VPS (bot tự chạy lại và app tự tìm địa chỉ mới).")
        }
    }

    private func attempt(_ path: String, method: String, body: Data?, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: baseURL.absoluteString + path) else { throw ServerError(message: "Địa chỉ không hợp lệ") }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
        // A server reached through ngrok's free address: the API, not ngrok's warning page.
        request.setValue("1", forHTTPHeaderField: "ngrok-skip-browser-warning")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw Unreachable(code: 0)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 { return data }
        struct Failure: Decodable { var error: String? }
        if let failure = try? JSONDecoder().decode(Failure.self, from: data), let message = failure.error {
            throw ServerError(message: message, code: code)
        }
        switch code {
        case 401: throw ServerError(message: isMember ? "Mã mời không đúng" : "Sai mật khẩu máy chủ", code: 401)
        // Not the bot server answering but the tunnel's own error page (Cloudflare 502 / 530, ngrok's ERR_NGROK_…:
        // endpoint offline, monthly data used up…): the server has moved, look its new address up.
        default: throw Unreachable(code: code)
        }
    }

    func status() async throws -> RemoteStatus {
        try JSONDecoder().decode(RemoteStatus.self, from: await request("/status"))
    }

    func start(_ settings: RemoteStartRequest) async throws -> RemoteStatus {
        let body = try JSONEncoder().encode(settings)
        return try JSONDecoder().decode(RemoteStatus.self, from: await request("/start", method: "POST", body: body))
    }

    /// Starts again with the settings the VPS bot last ran with.
    func resume() async throws -> RemoteStatus {
        try JSONDecoder().decode(RemoteStatus.self, from: await request("/start", method: "POST", body: Data("{}".utf8)))
    }

    func stop() async throws -> RemoteStatus {
        try JSONDecoder().decode(RemoteStatus.self, from: await request("/stop", method: "POST", body: Data("{}".utf8)))
    }

    func close(positionID: String?) async throws -> RemoteStatus {
        let object: [String: Any] = positionID.map { ["id": $0] } ?? ["all": true]
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(RemoteStatus.self, from: await request("/close", method: "POST", body: body))
    }

    func log(limit: Int = 60) async throws -> [RemoteLogEntry] {
        struct Response: Decodable { var log: [RemoteLogEntry] }
        return try JSONDecoder().decode(Response.self, from: await request("/log?limit=\(limit)")).log
    }

    func history(limit: Int = 30) async throws -> [RemoteTrade] {
        struct Response: Decodable { var history: [RemoteTrade] }
        return try JSONDecoder().decode(Response.self, from: await request("/history?limit=\(limit)")).history
    }

    func testTelegram() async throws {
        _ = try await request("/telegram-test", method: "POST", body: Data("{}".utf8))
    }

    // MARK: - MT5 account and market data (Exness or any MT5 broker on the VPS)

    /// Encodes a query value; symbols can contain "#", "&" or "+".
    static func queryValue(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? text
    }

    func mt5Status() async throws -> MT5AccountStatus {
        // Starting the MT5 terminal can take a while the first time.
        try JSONDecoder().decode(MT5AccountStatus.self, from: await request("/mt5/status", timeout: 60))
    }

    func mt5Login(login: String, password: String, server: String, remember: Bool) async throws -> MT5AccountStatus {
        let object: [String: Any] = ["login": login, "password": password, "server": server, "remember": remember]
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(MT5AccountStatus.self, from: await request("/mt5/login", method: "POST", body: body, timeout: 90))
    }

    func mt5Logout() async throws {
        _ = try await request("/mt5/logout", method: "POST", body: Data("{}".utf8))
    }

    // Saved accounts kept on the VPS, shared with the web (passwords stay on the VPS).

    func mt5Accounts() async throws -> [MT5SavedAccount] {
        struct Response: Decodable { var accounts: [MT5SavedAccount] }
        return try JSONDecoder().decode(Response.self, from: await request("/mt5/accounts")).accounts
    }

    /// Logs into a saved account with the password kept on the VPS (or `password` when given).
    func mt5Switch(login: String, server: String, password: String? = nil) async throws -> MT5AccountStatus {
        var object: [String: Any] = ["login": login, "server": server]
        if let password { object["password"] = password }
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(MT5AccountStatus.self, from: await request("/mt5/switch", method: "POST", body: body, timeout: 90))
    }

    /// Keeps an account (and its password) on the VPS without logging into it.
    func mt5Remember(login: String, server: String, password: String, broker: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["login": login, "server": server, "password": password, "broker": broker])
        _ = try await request("/mt5/remember", method: "POST", body: body)
    }

    func mt5Forget(login: String, server: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["login": login, "server": server])
        _ = try await request("/mt5/forget", method: "POST", body: body)
    }

    func mt5Symbols(query: String) async throws -> [MT5Symbol] {
        struct Response: Decodable { var symbols: [MT5Symbol] }
        let q = Self.queryValue(query)
        return try JSONDecoder().decode(Response.self, from: await request("/mt5/symbols?q=\(q)&limit=150")).symbols
    }

    /// Bars of `symbol`; the newest is still forming unless `before` is given.
    func mt5Candles(symbol: String, interval: BinanceClient.Interval, count: Int, before: Date? = nil) async throws -> [Candle] {
        try await mt5Bars(symbol: symbol, interval: interval, count: count, before: before).candles
    }

    /// Bars plus the current bid and ask.
    func mt5Bars(symbol: String, interval: BinanceClient.Interval, count: Int,
                 before: Date? = nil) async throws -> (candles: [Candle], bid: Double?, ask: Double?) {
        let r = try await mt5History(symbol: symbol, interval: interval, count: count, before: before)
        return (r.candles, r.bid, r.ask)
    }

    /// The SMT pair the VPS finds among the MT5 account's own symbols (server 11.2+): silver for gold, S&P 500
    /// for Nasdaq… under this broker's names (UZO: NACUSD → SPCUSD). nil = the market has none there.
    func mt5SmtPair(symbol: String) async throws -> String? {
        struct Response: Decodable { var pair: String? }
        let data = try await request("/mt5/smtpair?symbol=\(Self.queryValue(symbol))", timeout: 15)
        let pair = try JSONDecoder().decode(Response.self, from: data).pair?.trimmingCharacters(in: .whitespaces)
        return (pair?.isEmpty ?? true) ? nil : pair
    }

    /// Bars, quote and the account's own name for the symbol: the server answers for the same market under
    /// the broker's name when the one asked for does not exist (XAUUSD → XAUUSDm at Exness, GOLD…).
    func mt5History(symbol: String, interval: BinanceClient.Interval, count: Int,
                    before: Date? = nil) async throws -> (candles: [Candle], bid: Double?, ask: Double?, symbol: String) {
        struct Response: Decodable {
            var candles: [[Double]]
            var bid: Double?
            var ask: Double?
            var symbol: String?
        }
        let s = Self.queryValue(symbol)
        // Second bars (15s, 30s…): built by the server from MT5's own ticks (server 8.7+).
        var path = interval.isSeconds
            ? "/mt5/secbars?symbol=\(s)&sec=\(Int(interval.seconds))&count=\(min(count, 6000))"
            : "/mt5/candles?symbol=\(s)&interval=\(interval.rawValue)&count=\(count)"
        if let before { path += "&before=\(Int(before.timeIntervalSince1970))" }
        let response = try JSONDecoder().decode(Response.self, from: await request(path, timeout: 15))
        let candles = response.candles.compactMap { r -> Candle? in
            guard r.count >= 5 else { return nil }
            return Candle(time: Date(timeIntervalSince1970: r[0]), open: r[1], high: r[2], low: r[3], close: r[4],
                          volume: r.count > 5 ? r[5] : 0)
        }
        return (candles, response.bid, response.ask, response.symbol ?? symbol)
    }
}

extension RemoteBotClient {
    // MARK: - Drawings shared with the web

    /// A market's drawings kept on the VPS for the web and the app (in the web's format), and when they were saved.
    func sharedDrawings(symbol: String) async throws -> (updated: Double, items: [[String: Any]]) {
        let data = try await request("/drawings?symbol=\(Self.queryValue(symbol))", timeout: 15)
        let object = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return ((object["updated"] as? NSNumber)?.doubleValue ?? 0, (object["drawings"] as? [[String: Any]]) ?? [])
    }

    /// Saves a market's drawings on the VPS (kept when newer than the stored ones); the time stored.
    @discardableResult
    func saveSharedDrawings(symbol: String, updated: Double, items: [[String: Any]]) async throws -> Double {
        let body = try JSONSerialization.data(withJSONObject: ["symbol": symbol, "updated": updated, "drawings": items])
        let data = try await request("/drawings", method: "POST", body: body, timeout: 15)
        let object = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (object["updated"] as? NSNumber)?.doubleValue ?? updated
    }
}

extension RemoteBotClient {
    // MARK: - Trading the MT5 account by hand

    private func post<T: Decodable>(_ path: String, _ object: [String: Any], as type: T.Type,
                                    timeout: TimeInterval = 25) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(T.self, from: await send(path, method: "POST", body: body, timeout: timeout))
    }

    /// One MT5 tick pushed by the VPS: bid, ask and its time (UTC seconds).
    struct MT5Tick: Decodable, Sendable {
        var bid: Double
        var ask: Double
        var time: Double
    }

    /// Every MT5 tick of `symbol` as the VPS reads it (server 3.4+, server-sent events): the price moves on
    /// the chart and the demo account's SL / TP fire at each tick instead of every 2 seconds. Ends (throws
    /// with code 404) on an older server.
    func mt5Ticks(symbol: String) -> AsyncThrowingStream<MT5Tick, Error> {
        let url = URL(string: baseURL.absoluteString + "/mt5/ticks?symbol=\(Self.queryValue(symbol))")
        let password = self.password
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let url else { throw ServerError(message: "Địa chỉ không hợp lệ") }
                    // A ping comes every 10 s: 30 s without anything means the stream is gone.
                    var request = URLRequest(url: url, timeoutInterval: 30)
                    request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.setValue("1", forHTTPHeaderField: "ngrok-skip-browser-warning")
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else { throw ServerError(message: "Không mở được luồng giá (lỗi \(code))", code: code) }
                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        if let tick = try? decoder.decode(MT5Tick.self, from: Data(line.dropFirst(5).utf8)) {
                            continuation.yield(tick)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func mt5Trading(symbol: String? = nil) async throws -> MT5TradingState {
        let path = symbol.map { "/mt5/trading?symbol=\(Self.queryValue($0))" } ?? "/mt5/trading"
        return try JSONDecoder().decode(MT5TradingState.self, from: await send(path, timeout: 15))
    }

    /// Market order, or a pending one at `price` (limit/stop chosen by the server from the side and price).
    func mt5Order(symbol: String, side: PaperAccount.Side, lots: Double, price: Double? = nil,
                  stop: Double?, target: Double?) async throws -> MT5TradingState {
        var object: [String: Any] = ["symbol": symbol, "side": side.rawValue, "lots": lots,
                                     "type": price == nil ? "market" : "pending"]
        if let price { object["price"] = price }
        if let stop { object["stop"] = stop }
        if let target { object["target"] = target }
        return try await post("/mt5/order", object, as: MT5TradingState.self)
    }

    /// Closes a position, or `lots` of it.
    func mt5Close(ticket: Int, lots: Double? = nil) async throws -> MT5TradingState {
        var object: [String: Any] = ["ticket": ticket]
        if let lots { object["lots"] = lots }
        return try await post("/mt5/close", object, as: MT5TradingState.self)
    }

    /// Closes every open position (of `symbol`, or only `tickets`) on the server, which tries again those the
    /// broker turns down (server 3.3+; an older one answers 404).
    func mt5CloseAll(symbol: String? = nil, tickets: [Int]) async throws -> MT5TradingState {
        var object: [String: Any] = ["tickets": tickets]
        if let symbol { object["symbol"] = symbol }
        return try await post("/mt5/close_all", object, as: MT5TradingState.self, timeout: 60)
    }

    /// New SL/TP of a position, or new entry/SL/TP of a pending order. nil removes SL or TP.
    func mt5Modify(ticket: Int, price: Double? = nil, stop: Double?, target: Double?) async throws -> MT5TradingState {
        var object: [String: Any] = ["ticket": ticket]
        if let price { object["price"] = price }
        if let stop { object["stop"] = stop }
        if let target { object["target"] = target }
        return try await post("/mt5/modify", object, as: MT5TradingState.self)
    }

    func mt5Cancel(ticket: Int) async throws -> MT5TradingState {
        try await post("/mt5/cancel", ["ticket": ticket], as: MT5TradingState.self)
    }

    func mt5Settings(tradingEnabled: Bool, allowReal: Bool, maxLots: Double) async throws -> MT5TradingState {
        try await post("/mt5/settings", ["trading_enabled": tradingEnabled, "allow_real_account": allowReal,
                                         "max_lots": maxLots], as: MT5TradingState.self)
    }
}

/// Positions, pending orders and today's closed deals of the MT5 account.
struct MT5TradingState: Decodable {
    struct Position: Decodable, Identifiable {
        var ticket: Int
        var symbol: String
        var side: String
        var lots: Double
        var entry: Double
        var price: Double?
        var stop: Double?
        var target: Double?
        var profit: Double
        var time: Double
        var bot: Bool?
        var id: Int { ticket }
        var paperSide: PaperAccount.Side { side == "long" ? .long : .short }
    }

    struct Order: Decodable, Identifiable {
        var ticket: Int
        var symbol: String
        var side: String
        var kind: String
        var lots: Double
        var entry: Double
        var stop: Double?
        var target: Double?
        var id: Int { ticket }
        var paperSide: PaperAccount.Side { side == "long" ? .long : .short }
    }

    struct Deal: Decodable, Identifiable {
        var ticket: Int
        var position: Int
        var symbol: String
        var side: String
        var lots: Double
        var price: Double
        var profit: Double
        var time: Double
        var reason: String
        var id: Int { ticket }
    }

    var positions: [Position]
    var orders: [Order]
    var deals: [Deal]
    var balance: Double?
    var equity: Double?
    var margin: Double?
    var marginFree: Double?
    var marginLevel: Double?
    var profit: Double?
    var leverage: Int?
    var server: String?
    var currency: String?
    var login: Int?
    var mode: String?
    var tradingEnabled: Bool
    var allowReal: Bool
    var maxLots: Double
    /// The order just sent (answer to /mt5/order).
    var ticket: Int?
    /// Answer to /mt5/close_all: how many closed, how many are still open, and why.
    var closed: Int?
    var left: Int?
    var error: String?
}

/// The MT5 account logged in on the VPS.
struct MT5AccountStatus: Decodable {
    var connected: Bool
    var error: String?
    var login: Int?
    var server: String?
    var name: String?
    var company: String?
    var currency: String?
    var balance: Double?
    var equity: Double?
    var leverage: Int?
    var mode: String?
    var tradeAllowed: Bool?
    var terminal: String?
    var remembered: Bool?
}

/// An account saved on the VPS (no password in it).
struct MT5SavedAccount: Decodable, Hashable {
    var login: Int
    var server: String
    var broker: String?
    var name: String?
    var mode: String?
    var hasPassword: Bool
    var current: Bool
}

struct MT5Symbol: Decodable, Identifiable, Hashable {
    var name: String
    var description: String
    var path: String
    var digits: Int?
    var id: String { name }
}

/// The server's "Stop theo nến" bot (server 2.8+): started from the website or the app,
/// it places a buy stop / sell stop around each closed candle on the MT5 account.
/// The website and the app read and change this same bot.
struct RemoteStopBot: Decodable {
    struct Config: Decodable {
        var running: Bool?
        var symbol: String?
        var interval: String?
        var direction: String?
        var lots: Double?
        var rr: Double?
        var offset: Double?
        var stopMode: String?
        var stopDistance: Double?
        var minRange: Double?
        var maxRange: Double?
        var oco: Bool?
        var onePosition: Bool?

        /// The same settings as the app's bot uses.
        var botConfig: CandleStopBot.Config {
            var c = CandleStopBot.Config()
            if let v = direction.flatMap(CandleStopBot.Direction.init(rawValue:)) { c.direction = v }
            if let v = stopMode.flatMap(CandleStopBot.StopMode.init(rawValue:)) { c.stopMode = v }
            if let lots { c.lots = lots }
            if let rr { c.rr = rr }
            if let offset { c.offset = offset }
            if let stopDistance { c.stopDistance = stopDistance }
            if let minRange { c.minRange = minRange }
            if let maxRange { c.maxRange = maxRange }
            if let oco { c.oco = oco }
            if let onePosition { c.onePosition = onePosition }
            return c
        }
    }
    struct Stats: Decodable {
        var trades: Int?
        var wins: Int?
        var profit: Double?
    }
    struct Order: Decodable {
        var ticket: Int?
    }
    struct Event: Decodable, Identifiable {
        var time: Double
        var text: String
        var id: String { "\(time)\(text)" }
    }
    var config: Config?
    var stats: Stats?
    var orders: [Order]?
    var positions: [Order]?
    var events: [Event]?
    var error: String?

    var isRunning: Bool { config?.running == true }
    /// Set up once (a symbol chosen), so it can be started again from the chart.
    var isConfigured: Bool { !(config?.symbol ?? "").isEmpty }

    /// The body the server takes: the app's settings, the symbol and timeframe, and on/off.
    static func body(_ c: CandleStopBot.Config, symbol: String, interval: String, running: Bool?) -> [String: Any] {
        var body: [String: Any] = [
            "symbol": symbol, "interval": interval, "direction": c.direction.rawValue, "lots": c.lots, "rr": c.rr,
            "offset": c.offset, "stopMode": c.stopMode.rawValue, "stopDistance": c.stopDistance,
            "minRange": c.minRange, "maxRange": c.maxRange, "oco": c.oco, "onePosition": c.onePosition,
        ]
        if let running { body["running"] = running }
        return body
    }
}

extension RemoteBotClient {
    func stopBot() async throws -> RemoteStopBot {
        try JSONDecoder().decode(RemoteStopBot.self, from: await send("/stopbot", timeout: 15))
    }

    func setStopBot(_ body: [String: Any]) async throws -> RemoteStopBot {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try JSONDecoder().decode(RemoteStopBot.self, from: await send("/stopbot", method: "POST", body: data))
    }
}

/// The VPS bot as seen from the app, refreshed while its screen is open.
@MainActor
@Observable
final class RemoteBot {
    private(set) var status: RemoteStatus?
    /// The server's Stop bot; nil on a server older than 2.8.
    private(set) var stopBot: RemoteStopBot?
    private(set) var log: [RemoteLogEntry] = []
    private(set) var history: [RemoteTrade] = []
    private(set) var error: String?
    private(set) var isBusy = false
    private(set) var lastUpdate: Date?

    var isConfigured: Bool { RemoteBotSettings.client() != nil }

    func refresh() async {
        guard let client = RemoteBotSettings.client() else {
            status = nil
            error = nil
            return
        }
        do {
            let status = try await client.status()
            self.status = status
            log = try await client.log()
            history = try await client.history()
            error = nil
            lastUpdate = Date()
        } catch {
            status = nil
            self.error = error.localizedDescription
        }
    }

    /// Refreshes every few seconds until the calling task is cancelled.
    func refreshLoop() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
    }

    private func perform(_ action: (RemoteBotClient) async throws -> RemoteStatus) async {
        guard let client = RemoteBotSettings.client() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            status = try await action(client)
            error = nil
            log = (try? await client.log()) ?? log
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start(_ settings: RemoteStartRequest) async { await perform { try await $0.start(settings) } }
    func resume() async { await perform { try await $0.resume() } }
    func stop() async { await perform { try await $0.stop() } }

    /// Only the status, for the bot button on the chart.
    func refreshStatus() async {
        guard let client = RemoteBotSettings.client() else {
            status = nil
            return
        }
        do {
            status = try await client.status()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        stopBot = try? await client.stopBot()
    }

    /// Sends settings (and on/off) to the server's Stop bot.
    func saveStopBot(_ body: [String: Any]) async {
        guard let client = RemoteBotSettings.client() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            stopBot = try await client.setStopBot(body)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Turns the server's Stop bot on or off (off also cancels its pending orders).
    func setStopBot(running: Bool) async {
        guard let client = RemoteBotSettings.client() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            stopBot = try await client.setStopBot(["running": running])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
    func close(_ position: RemoteStatus.Position?) async { await perform { try await $0.close(positionID: position?.id) } }

    func testTelegram() async {
        guard let client = RemoteBotSettings.client() else { return }
        do { try await client.testTelegram() } catch { self.error = error.localizedDescription }
    }
}

/// Finds the VPS again when its trycloudflare address changes: the server posts
/// the address to an ntfy.sh topic only the owner's password (or a member's code)
/// can work out, and the app reads it there and saves it.
actor URLRelay {
    static let shared = URLRelay()
    static let base = "https://ntfy.sh"

    private var lastLookup: [String: Date] = [:]
    /// The lookup under way (requests failing together wait for that one) and the address it found.
    private var inflight: [String: Task<URL?, Never>] = [:]
    private var found: [String: URL] = [:]

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Same as the server's relay_topic().
    static func topic(password: String) -> (topic: String, member: Bool) {
        if let code = MemberSettings.code, code == password {
            let codeHash = sha256(code.trimmingCharacters(in: .whitespaces).uppercased())
            return ("aurum-" + String(sha256("murl:" + codeHash).prefix(24)), true)
        }
        return ("aurum-" + String(sha256("url:" + password).prefix(24)), false)
    }

    /// Where the server of an invite code is now (nil: wrong code or not posted).
    func address(forMemberCode code: String) async -> URL? {
        let codeHash = Self.sha256(code.trimmingCharacters(in: .whitespaces).uppercased())
        return await latest(topic: "aurum-" + String(Self.sha256("murl:" + codeHash).prefix(24)))
    }

    private func latest(topic: String) async -> URL? {
        guard let url = URL(string: "\(Self.base)/\(topic)/json?poll=1&since=all"),
              let fetched = try? await URLSession.shared.data(from: url) else { return nil }
        struct Message: Decodable { var event: String?; var message: String? }
        let posted = String(decoding: fetched.0, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .compactMap { try? JSONDecoder().decode(Message.self, from: Data($0.utf8)) }
            .filter { $0.event == "message" }
            .compactMap { $0.message?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .last
        guard let posted, posted.hasPrefix("https://") else { return nil }
        return RemoteBotClient.normalizedURL(posted)
    }

    /// The newest address posted for this server, if it differs from `current`
    /// (also saved, so later requests go there). At most one lookup every 20 s.
    func newAddress(password: String, current: URL) async -> URL? {
        let (topic, member) = Self.topic(password: password)
        let other = { (url: URL?) -> URL? in url.flatMap { $0.absoluteString != current.absoluteString ? $0 : nil } }
        // Several requests failing at once (the app opening on an old address): one lookup, all use its answer.
        if let task = inflight[topic] { return other(await task.value) }
        if let last = lastLookup[topic], Date().timeIntervalSince(last) < 20 { return other(found[topic]) }
        lastLookup[topic] = Date()
        let task = Task { await self.latest(topic: topic) }
        inflight[topic] = task
        let looked = await task.value
        inflight[topic] = nil
        if let looked { found[topic] = looked }
        guard let address = other(looked) else { return nil }
        await MainActor.run {
            if member { MemberSettings.url = address.absoluteString } else { RemoteBotSettings.url = address.absoluteString }
        }
        return address
    }
}
