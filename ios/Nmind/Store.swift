import StoreKit
import SwiftUI

// Paying for Nmind. The first game on each of the 7 levels is free and opens by playing, in order.
// Each level can be bought once and kept ($1.99), and Nmind Plus opens every game on every level,
// new ones included ($0.99 a month or $9.99 a year). Prices on screen are always the ones the App
// Store returns, never written here.

/// The free-only 1.0, for a release before purchases are set up in App Store Connect: it shows
/// only the 7 free games, with nothing locked or for sale anywhere on screen. Off by default. Turn
/// it on at archive time with SWIFT_ACTIVE_COMPILATION_CONDITIONS=NMIND_FREE_ONLY, or here.
enum Release {
    static let freeOnly: Bool = {
        #if NMIND_FREE_ONLY
        return true
        #else
        return false
        #endif
    }()
}

/// Every product identifier, in one place. They don't name the seller or the Bundle ID, so they
/// stay the same whoever publishes the app. Create the same identifiers in App Store Connect.
enum StoreIDs {
    /// one level, bought once: "nmind.level.1" (First Light) to "nmind.level.7" (The Void)
    static func level(_ chapter: Int) -> String { "nmind.level.\(chapter + 1)" }
    static let monthly = "nmind.plus.monthly"
    static let yearly = "nmind.plus.yearly"
    static var plus: [String] { [monthly, yearly] }
    static var all: [String] { (0..<Levels.chapters.count).map(level) + plus }

    /// the level a product opens, if it's a level
    static func chapter(of id: String) -> Int? {
        guard id.hasPrefix("nmind.level."), let k = Int(id.dropFirst("nmind.level.".count)),
              k >= 1, k <= Levels.chapters.count else { return nil }
        return k - 1
    }
}

final class Store: ObservableObject {
    static let shared = Store()
    private static let cacheKey = "nmind.owned.v1"

    @Published private(set) var products: [String: Product] = [:]
    /// levels bought for good
    @Published private(set) var ownedLevels: Set<Int> = []
    /// Nmind Plus is on
    @Published private(set) var hasPlus = false
    /// the level whose offer is on screen, or nil
    @Published var offering: Int?
    @Published private(set) var busy = false
    /// a line under the offer: waiting for approval, restored, couldn't connect
    @Published var note = ""
    @Published private(set) var loadFailed = false

    private var updates: Task<Void, Never>?

    private struct Cache: Codable { var levels: [Int] = []; var plusUntil: Date? }

    private init() {
        // what was owned last time, so a launch with no network opens it straight away; the App
        // Store's own record replaces it a moment later
        if let d = UserDefaults.standard.data(forKey: Store.cacheKey),
           let c = try? JSONDecoder().decode(Cache.self, from: d) {
            ownedLevels = Set(c.levels)
            hasPlus = (c.plusUntil ?? .distantPast) > Date()
        }
        // purchases made elsewhere, approvals that come later (Ask to Buy), renewals and refunds
        updates = Task.detached(priority: .background) { [weak self] in
            for await r in Transaction.updates {
                if case .verified(let t) = r { await t.finish() }
                await self?.refresh()
            }
        }
        if !Release.freeOnly { Task { await self.loadProducts(); await self.refresh() } }
    }

    func owns(_ chapter: Int) -> Bool { !Release.freeOnly && (hasPlus || ownedLevels.contains(chapter)) }
    var ownsEverything: Bool { hasPlus || ownedLevels.count >= Levels.chapters.count }

    /// Shows the offer for a level.
    func offer(_ chapter: Int) {
        guard !Release.freeOnly else { return }
        note = ""
        offering = chapter
        if products.isEmpty { Task { await loadProducts() } }
    }

    @MainActor
    func loadProducts() async {
        do {
            let list = try await Product.products(for: StoreIDs.all)
            var map: [String: Product] = [:]
            for p in list { map[p.id] = p }
            products = map
            loadFailed = map.isEmpty
        } catch {
            loadFailed = true
        }
    }

    /// Reads what this Apple Account owns now: levels kept for good, and Plus while it's paid up.
    /// The App Store's current entitlements already hold only subscriptions that are subscribed or
    /// in a billing grace period, so Plus is on whenever one is there: its own end date has passed
    /// during a grace period, so it isn't checked here. Refunded or revoked purchases aren't there.
    @MainActor
    func refresh() async {
        var levels = Set<Int>()
        var plusUntil: Date?
        for await r in Transaction.currentEntitlements {
            guard case .verified(let t) = r, t.revocationDate == nil else { continue }
            if let c = StoreIDs.chapter(of: t.productID) {
                levels.insert(c)
            } else if StoreIDs.plus.contains(t.productID), !t.isUpgraded {
                // kept for a launch with no network: until its end date, or a day on in a grace period
                let until = max(t.expirationDate ?? .distantFuture, Date().addingTimeInterval(86_400))
                plusUntil = max(plusUntil ?? until, until)
            }
        }
        ownedLevels = levels
        hasPlus = plusUntil != nil
        if let d = try? JSONEncoder().encode(Cache(levels: levels.sorted(), plusUntil: plusUntil)) {
            UserDefaults.standard.set(d, forKey: Store.cacheKey)
        }
        LevelStore.shared.storeChanged()
    }

    @MainActor
    func buy(_ id: String) async {
        guard let p = products[id], !busy else { return }
        busy = true
        note = ""
        defer { busy = false }
        do {
            switch try await p.purchase() {
            case .success(let v):
                if case .verified(let t) = v {
                    await t.finish()
                    await refresh()
                    if let c = offering, owns(c) { offering = nil }
                } else {
                    note = "The App Store couldn't confirm that purchase. Nothing was opened."
                }
            case .pending:
                note = "Waiting for approval. It opens as soon as it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            note = "The purchase didn't go through. Check your connection and try again."
        }
    }

    @MainActor
    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { try await AppStore.sync() } catch {
            note = "Couldn't reach the App Store. Check your connection and try again."
            return
        }
        await refresh()
        note = (hasPlus || !ownedLevels.isEmpty) ? "Your purchases are restored." : "This Apple Account has no Nmind purchases to restore."
    }
}

/// The offer for a locked game: its level to keep, beside Nmind Plus, with the App Store's prices.
struct StoreSheet: View {
    @ObservedObject var store = Store.shared
    let chapter: Int

    private var name: String { Levels.chapters[chapter] }
    private var games: Int { Levels.all.filter { $0.chapter == chapter }.count }

    var body: some View {
        ZStack {
            Palette.bg.opacity(0.94).ignoresSafeArea()
                .onTapGesture { store.offering = nil }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("MORE GAMES").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.teal)
                        Spacer()
                        Button(action: { store.offering = nil }) {
                            Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Palette.mist)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Palette.current.opacity(0.5)))
                        }
                        .accessibilityLabel("Close")
                    }
                    Text("Open \(name)")
                        .font(.system(size: 26, weight: .medium)).foregroundStyle(Palette.foam)
                    Text("The first game on each level is free. Keep this level, or open every level with Nmind Plus.")
                        .font(.subheadline).foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)

                    if store.products.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.loadFailed ? "Prices aren't available right now. Check your connection and try again." : "Getting prices from the App Store…")
                                .font(.footnote).foregroundStyle(Palette.mist)
                                .fixedSize(horizontal: false, vertical: true)
                            if store.loadFailed {
                                secondary("Try again") { Task { await store.loadProducts() } }
                            }
                        }
                    } else {
                        card(title: name, line: "All \(games) games on this level, yours to keep.") {
                            if store.ownedLevels.contains(chapter) {
                                Text("You own this level").font(.footnote.weight(.semibold)).foregroundStyle(Palette.teal)
                            } else if let p = store.products[StoreIDs.level(chapter)] {
                                primary("Keep it for \(p.displayPrice)") { Task { await store.buy(p.id) } }
                            }
                        }
                        card(title: "Nmind Plus", line: "Every game on all \(Levels.chapters.count) levels, and new places and games as they come.") {
                            if store.hasPlus {
                                Text("Nmind Plus is on").font(.footnote.weight(.semibold)).foregroundStyle(Palette.teal)
                            } else {
                                VStack(spacing: 8) {
                                    if let m = store.products[StoreIDs.monthly] {
                                        primary("\(m.displayPrice) a month") { Task { await store.buy(m.id) } }
                                    }
                                    if let y = store.products[StoreIDs.yearly] {
                                        secondary("\(y.displayPrice) a year") { Task { await store.buy(y.id) } }
                                    }
                                }
                            }
                        }
                        Text("Nmind Plus renews automatically at the price shown, each month or each year, until you cancel. Cancel anytime in Settings at least 24 hours before it renews. Payment is charged to your Apple Account.")
                            .font(.caption).foregroundStyle(Palette.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !store.note.isEmpty {
                        Text(store.note).font(.footnote).foregroundStyle(Palette.foam)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.busy { ProgressView().tint(Palette.teal).frame(maxWidth: .infinity) }

                    HStack(spacing: 16) {
                        Button("Restore purchases") { Task { await store.restore() } }
                        if let u = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                            Link("Terms of Use", destination: u)
                        }
                        if let u = AppLinks.privacyURL { Link("Privacy policy", destination: u) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.teal)
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 22).fill(Palette.glass))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.current, lineWidth: 1))
                .padding(.horizontal, 18)
                .padding(.vertical, 40)
            }
        }
        .disabled(store.busy)
    }

    private func card<C: View>(title: String, line: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(Palette.foam)
            Text(line).font(.footnote).foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.current.opacity(0.35)))
    }

    private func primary(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.headline).foregroundStyle(Palette.bg)
                .frame(maxWidth: .infinity).padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.teal))
        }
    }

    private func secondary(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.teal, lineWidth: 1))
        }
    }
}

/// Restore and Manage subscription, on the start screen.
struct PurchasesRow: View {
    @ObservedObject var store = Store.shared
    @State private var manage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !store.note.isEmpty && store.offering == nil {
                Text(store.note).font(.caption).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !Release.freeOnly { links }
        }
        .manageSubscriptionsSheet(isPresented: $manage)
    }

    private var links: some View {
            HStack(spacing: 18) {
                if !store.ownsEverything {
                    Button("Nmind Plus") { store.offer(LevelStore.shared.firstLockedChapter ?? 0) }
                }
                Button("Restore purchases") { Task { await store.restore() } }
                if store.hasPlus { Button("Manage subscription") { manage = true } }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.teal)
    }
}
