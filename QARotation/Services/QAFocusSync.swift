import Foundation
import SwiftData

/// 결제도 유입도 잘 일어나는 앱을 먼저 QA 하게 — 맥의 허브가 매일 매기는 차례(`qa-focus.json`)를 받아
/// 앱마다 메인 · 서브를 맞춘다. 메인은 계속 보고(가중치 높음), 서브는 정기적으로 돈다(가중치 낮음).
/// 차례는 이 레포 맨 위 파일이다 — 금액 · 수 없이 번들과 차례만 있다.
@MainActor
enum QAFocusSync {
    static let url = URL(string: "https://raw.githubusercontent.com/M1zz/QARotation/main/qa-focus.json")!
    private static let lastSyncKey = "qaFocus.lastSync"
    /// 하루 한 번 바뀌는 파일이라 몇 시간에 한 번이면 충분하다.
    private static let interval: TimeInterval = 3 * 3600

    struct Feed: Decodable {
        struct Row: Decodable {
            let bundleID: String
            let rank: Int
            let group: String
        }
        let apps: [Row]
    }

    static func syncIfDue(context: ModelContext, defaults: UserDefaults = .shared, now: Date = .now) async {
        if let last = defaults.object(forKey: lastSyncKey) as? Date, now.timeIntervalSince(last) < interval { return }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: request)
            let feed = try JSONDecoder().decode(Feed.self, from: data)
            let apps = try context.fetch(FetchDescriptor<TrackedApp>())
            if apply(feed, to: apps) {
                try context.save()
                PickChangeCoordinator.pickDidChange(context: context)
            }
            defaults.set(now, forKey: lastSyncKey)
        } catch {
            print("⚠️ [QAFocusSync] 차례를 받지 못했습니다: \(error)")
        }
    }

    /// 차례를 앱에 맞춘다. 바뀐 게 있으면 true. 차례에 없는 앱(스토어에 아직 없는 앱)은 그대로 둔다.
    @discardableResult
    static func apply(_ feed: Feed, to apps: [TrackedApp]) -> Bool {
        let rows = Dictionary(feed.apps.map { ($0.bundleID.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for app in apps {
            guard let row = rows[app.bundleID.lowercased()] else { continue }
            let tier: Tier = row.group == "main" ? .high : .low
            if app.tier != tier { app.tier = tier; changed = true }
            if app.focusRank != row.rank { app.focusRank = row.rank; changed = true }
        }
        return changed
    }
}
