import SwiftData
import SwiftUI

@main
struct QARotationApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var router = Router.shared
    @State private var importer = ImportController()
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer

    init() {
        AppSettings.registerDefaults()
        do {
            container = try Persistence.makeContainer()
        } catch {
            fatalError("저장소를 열 수 없습니다: \(error)")
        }
        ChecklistSeeder.seedIfNeeded(container.mainContext)
        ChecklistSeeder.fillMissingSteps(container.mainContext)
        BundledAppsSeeder.seedIfNeeded(container.mainContext)
        BundledAppsSeeder.archiveAppsWithoutChecklist(container.mainContext)
        BundledAppsSeeder.restoreAppsWithChecklist(container.mainContext)
        AppChecklistSeeder.seedNewItems(container.mainContext)
        ClaudeQASeeder.seedIfNeeded(container.mainContext)
        PickChangeCoordinator.pickDidChange(context: container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(importer)
                .onOpenURL { router.open($0, importer: importer, context: container.mainContext) }
                // 결제 · 유입 순 차례로 메인 · 서브를 맞춘다(몇 시간에 한 번).
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    Task { await QAFocusSync.syncIfDue(context: container.mainContext) }
                }
        }
        .modelContainer(container)
    }
}
