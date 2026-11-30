import Foundation
import SwiftData
import Testing
@testable import QARotation

@Suite("결제 · 유입 순 메인 · 서브")
@MainActor
struct QAFocusSyncTests {
    func feed(_ json: String) throws -> QAFocusSync.Feed {
        try JSONDecoder().decode(QAFocusSync.Feed.self, from: Data(json.utf8))
    }

    @Test func mainBecomesHighAndOthersSub() throws {
        let slides = TrackedApp(name: "장표스냅", bundleID: "com.leeo.slidesnap")
        let clip = TrackedApp(name: "클립키보드", bundleID: "com.Ysoup.TokenMemo", tier: .high)
        let draft = TrackedApp(name: "아직 스토어에 없는 앱", bundleID: "com.leeo.draft", tier: .normal)
        let f = try feed("""
        {"apps":[{"bundleID":"com.leeo.slidesnap","rank":1,"group":"main"},
                 {"bundleID":"com.ysoup.tokenmemo","rank":9,"group":"sub"}]}
        """)
        #expect(QAFocusSync.apply(f, to: [slides, clip, draft]))
        #expect(slides.tier == .high && slides.focusRank == 1)
        // 번들은 대소문자를 가리지 않는다. 메인에서 밀려나면 서브.
        #expect(clip.tier == .low && clip.focusRank == 9)
        // 차례에 없는 앱은 손대지 않는다.
        #expect(draft.tier == .normal && draft.focusRank == 0)
        // 같은 차례를 다시 받으면 바뀐 게 없다.
        #expect(!QAFocusSync.apply(f, to: [slides, clip, draft]))
    }
}
