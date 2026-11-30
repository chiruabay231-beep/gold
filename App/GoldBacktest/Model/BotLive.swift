import Foundation
import Observation
import SwiftUI

/// The grid bot's numbers kept current the whole time the app runs, not only while its tab is open: its account's
/// balance, equity and each open position's P/L every 3 s, the bot's state, positions and trades every 15 s.
/// The Bot tab reads it (so it opens already up to date) and the tab's badge shows the open P/L.
@MainActor
@Observable
final class BotLive {
    static let shared = BotLive()

    var ledger: BotLedger?
    var account: BotAccount?
    var error: String?
    /// Which account's bot is shown: the demo one (the second MT5) or the real one (the third MT5, a real account
    /// logged in for the bot). The chart's own account is never the bot's.
    var showReal = UserDefaults.standard.bool(forKey: "bot.showReal") {
        didSet { UserDefaults.standard.set(showReal, forKey: "bot.showReal") }
    }

    /// The picked account's bots, as the main server relays them.
    var slot: OwnLedger? { showReal ? ledger?.real : ledger?.own }
    /// Requests to the bot's account go through the main server.
    var prefix: String { showReal ? "/acct3" : "/acct2" }

    @ObservationIgnored private var running = false
    @ObservationIgnored private var ledgerAt = Date.distantPast

    /// The bot's market price now on its account (every second while the Bot tab shows, else with each account
    /// read): the open P/L and the chart's last candle move with it, not only when the account is read again.
    struct Quote: Decodable { var symbol: String?; var bid: Double; var ask: Double; var contractSize: Double?; var time: Double? }
    var quote: Quote?
    /// Each position's P/L as the account last gave it, and the bid / ask then: the live P/L is that plus the
    /// price's move since (swap and commission stay in it).
    @ObservationIgnored private var readAt: [Int: (profit: Double, bid: Double, ask: Double)] = [:]

    /// The grid bot as last read, its positions' P/L from the account read every 2 s.
    var book: BotBook? {
        guard var b = (slot?.books ?? []).first else { return nil }
        b.positions = withLiveProfits(b.positions)
        return b
    }

    /// The open P/L on the tab's badge while the bot holds positions.
    var badge: Text? {
        guard let book, !book.positions.isEmpty else { return nil }
        let pl = book.positions.reduce(0) { $0 + $1.profit }
        return Text(String(format: "%+.2f", pl))
    }

    /// Runs until the app's tabs go away; a second call while it runs returns at once.
    /// `delay`: on opening the app the Live chart's bars go to the server first, the bot's numbers a moment after.
    func run(delay: Double = 0) async {
        guard !running else { return }
        running = true
        defer { running = false }
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func refresh(force: Bool = false) async {
        guard let client = RemoteBotSettings.client() else {
            error = "Chưa nối máy chủ: bấm \"Kết nối máy chủ\" bên dưới"
            return
        }
        if force || ledger == nil || Date().timeIntervalSince(ledgerAt) >= 15 {
            do {
                ledger = try JSONDecoder().decode(BotLedger.self, from: try await client.send("/bots", timeout: 30))
                ledgerAt = Date()
                error = nil
            } catch let failure as RemoteBotClient.ServerError {
                error = failure.message
                return
            } catch let failure {
                error = failure.localizedDescription
                return
            }
        }
        await readQuote(client)
        if let data = try? await client.send(prefix + "/mt5/trading", timeout: 15),
           let fresh = try? JSONDecoder().decode(BotAccount.self, from: data) {
            account = fresh
            if let q = quote {
                var anchors: [Int: (profit: Double, bid: Double, ask: Double)] = [:]
                for p in fresh.positions ?? [] { if let t = p.ticket, let profit = p.profit { anchors[t] = (profit, q.bid, q.ask) } }
                readAt = anchors
            } else {
                readAt = [:]
            }
        }
    }

    /// The bot's symbol's bid / ask now (server 8.8+).
    func readQuote(_ client: RemoteBotClient? = RemoteBotSettings.client()) async {
        guard let client, let symbol = (slot?.books ?? []).first?.symbol, !symbol.isEmpty,
              let data = try? await client.send(prefix + "/mt5/quote?symbol=" + RemoteBotClient.queryValue(symbol), timeout: 5),
              let q = try? JSONDecoder().decode(Quote.self, from: data), q.bid > 0, q.ask > 0 else { return }
        quote = q
    }

    /// Every second while the Bot tab shows: the price, so the P/L and the last candle move live.
    func followQuotes() async {
        while !Task.isCancelled {
            await readQuote()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    /// The account's equity moved by the open P/L's change since it was read.
    var liveEquity: Double? {
        guard let equity = account?.equity, let book else { return account?.equity }
        let read = (account?.positions ?? []).reduce(0) { $0 + ($1.profit ?? 0) }
        return equity - read + book.positions.reduce(0) { $0 + $1.profit }
    }

    /// Each MT5 position's P/L from the account read last (every 2 s) instead of the bot's (every 8 s).
    func withLiveProfits(_ positions: [BotBook.Open]) -> [BotBook.Open] {
        guard let live = account?.positions, !live.isEmpty else { return positions }
        var byTicket: [Int: Double] = [:]
        for p in live { if let t = p.ticket, let profit = p.profit { byTicket[t] = profit } }
        return positions.map { p in
            var q = p
            if let t = p.ticket, let profit = byTicket[t] { q.profit = profit }
            // Moved on by the price since the account was read: a BUY closes at the bid, a SELL at the ask.
            if let t = p.ticket, let a = readAt[t], let now = quote, let lots = p.lots {
                let size = now.contractSize ?? 100
                let move = p.side == "long" ? now.bid - a.bid : a.ask - now.ask
                q.profit = a.profit + move * lots * size
            }
            return q
        }
    }
}
