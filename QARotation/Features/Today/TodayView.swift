import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Environment(ImportController.self) private var importer
    @Query private var apps: [TrackedApp]
    @Query private var sessions: [QASession]
    @AppStorage(SettingsKey.weightHigh, store: .shared) private var weightHigh = TierWeights.standard.high
    @AppStorage(SettingsKey.weightNormal, store: .shared) private var weightNormal = TierWeights.standard.normal
    @AppStorage(SettingsKey.weightLow, store: .shared) private var weightLow = TierWeights.standard.low
    /// 건너뛰기는 UserDefaults 에만 남으므로, 화면을 다시 그리게 하는 신호.
    @State private var skipTick = 0
    @State private var showingAddApp = false
    /// 보관해 둔 진행 상태. 화면에 들어올 때와 세션을 닫고 돌아올 때 다시 읽는다.
    @State private var draft: SessionDraft?
    @State private var pickingVersionFor: TrackedApp?
    @ScaledMetric(relativeTo: .largeTitle) private var scaledIconSize: CGFloat = 112
    /// 큰 글자에서 아이콘까지 커지면 "QA 시작"이 화면 밖으로 밀려난다.
    private var iconSize: CGFloat { min(scaledIconSize, dynamicTypeSize.isAccessibilitySize ? 88 : 128) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var activeApps: [TrackedApp] { apps.filter { !$0.isArchived } }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("오늘")
                .onAppear { draft = SessionDraftStore.load() }
                .onChange(of: router.activeSession?.appID) { _, _ in draft = SessionDraftStore.load() }
                .sheet(isPresented: $showingAddApp) { AppEditView(app: nil) }
                .sheet(item: $pickingVersionFor) { app in
                    VersionPicker(app: app, version: Binding(
                        get: { app.testingVersion.isEmpty ? app.currentVersion : app.testingVersion },
                        set: { app.testingVersion = $0; try? context.save() }
                    ))
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        let now = Date.now
        let _ = skipTick
        let weights = TierWeights(high: weightHigh, normal: weightNormal, low: weightLow)
        let candidates = activeApps.map(\.rotationCandidate)
        let skipped = SkipStore().skipped(on: now)

        if apps.isEmpty {
            emptyState
        } else if let chosen = Rotation.pick(from: candidates, now: now, weights: weights, skipped: skipped),
                  let app = activeApps.first(where: { $0.id == chosen.id }) {
            ScrollView {
                VStack(spacing: 24) {
                    resumeCard
                    ForEach(activeApps.filter { $0.pendingClaudeSession != nil }) { claudeApp in
                        claudeCard(claudeApp)
                    }
                    pickCard(app, now: now, allIDs: Set(candidates.map(\.id)))
                    progressCard(candidates: candidates, now: now)
                }
                .padding()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
        } else {
            ContentUnavailableView(
                "로테이션에 앱이 없어요",
                systemImage: "archivebox",
                description: Text("앱 탭에서 보관을 풀면 다시 추천해요.")
            )
        }
    }

    /// 하다 만 QA가 있으면 추천보다 위에 둔다. 무엇을 할지 다시 고르지 않아도 되게.
    @ViewBuilder
    private var resumeCard: some View {
        if let draft, let app = apps.first(where: { $0.id == draft.appID }) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    AppIconView(app: app, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("하던 QA가 있어요").font(.subheadline).foregroundStyle(.secondary)
                        Text(app.name).font(.headline)
                        Text("\(draft.totalCount)개 중 \(draft.answeredCount)개 · \(draft.savedAt, format: .relative(presentation: .named))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                HStack(spacing: 12) {
                    Button {
                        router.startSession(app.id)
                    } label: {
                        WideButtonLabel(title: "이어서 하기", systemImage: "arrow.uturn.forward", minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("버리기", role: .destructive) {
                        SessionDraftStore.clear()
                        self.draft = nil
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func pickCard(_ app: TrackedApp, now: Date, allIDs: Set<UUID>) -> some View {
        VStack(spacing: 16) {
            AppIconView(app: app, size: iconSize)

            Text(app.name)
                .font(.title.bold())
                .multilineTextAlignment(.center)

            // 글자가 아주 크면 시작 버튼을 이름 바로 아래로 올려 스크롤 없이 누를 수 있게 한다.
            if dynamicTypeSize.isAccessibilitySize { startButton(app) }

            VStack(spacing: 6) {
                Text(LastQAText.sentence(app.lastQADate, now: now))
                    .font(.headline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button {
                        pickingVersionFor = app
                    } label: {
                        Label(
                            app.versionUnderTest.isEmpty ? "버전 고르기" : "v\(app.versionUnderTest)",
                            systemImage: "chevron.down"
                        )
                        .labelStyle(TrailingIconLabelStyle())
                    }
                    .buttonStyle(.plain)
                    Text("·")
                    Text(app.tier == .high && app.focusRank > 0 ? "메인 \(app.focusRank)위" : app.tier.label)
                    if !app.openIssues.isEmpty {
                        Text("·")
                        Label("이슈 \(app.openIssues.count)개", systemImage: "ladybug")
                            .foregroundStyle(.red)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            if app.hasNoOwnChecklist {
                Label("이 앱만의 체크 항목이 없어요. 기본 항목만 나와요.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            if !dynamicTypeSize.isAccessibilitySize { startButton(app) }

            Button {
                SkipStore().skip(app.id, now: now, allCandidateIDs: allIDs)
                skipTick += 1
                PickChangeCoordinator.pickDidChange(context: context)
            } label: {
                WideButtonLabel(title: "다른 앱 추천", systemImage: "forward.fill", minHeight: 36)
            }
            .buttonStyle(.bordered)
            .disabled(allIDs.count < 2)
            .accessibilityHint("오늘은 이 앱을 건너뜁니다. QA 기록으로 남지 않아요.")
        }
        .padding(20)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func progressCard(candidates: [RotationCandidate], now: Date) -> some View {
        let active = Set(candidates.map(\.id))
        let stamps = sessions.filter { !$0.byClaude }.compactMap { s in s.app.map { SessionStamp(appID: $0.id, date: s.date) } }
        let cycle = Rotation.cycleProgress(sessions: stamps, activeAppIDs: active)
        let overdue = Rotation.overdueCount(candidates, now: now)
        let never = Rotation.neverQACount(candidates)

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("이번 사이클")
                        .font(.headline)
                    Spacer()
                    Text("\(cycle.done) / \(cycle.total)")
                        .font(.title3.bold())
                        .monospacedDigit()
                }
                ProgressView(value: Double(cycle.done), total: Double(max(cycle.total, 1)))
                if cycle.completedCycles > 0 {
                    Text("지금까지 \(cycle.completedCycles)바퀴를 돌았어요")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("이번 사이클 \(cycle.total)개 중 \(cycle.done)개 완료")

            Divider()

            Button {
                router.selectedTab = .apps
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label("21일 넘은 앱 \(overdue)개", systemImage: "exclamationmark.clock")
                        .foregroundStyle(overdue > 0 ? .red : .secondary)
                    if never > 0 {
                        Label("아직 QA 안 한 앱 \(never)개", systemImage: "sparkles")
                            .foregroundStyle(.blue)
                    }
                }
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("앱 목록을 엽니다")
        }
        .padding(20)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("아직 등록한 앱이 없어요", systemImage: "square.grid.2x2")
        } description: {
            Text("내 App Store 앱을 한 번에 가져오거나 직접 추가하세요.")
        } actions: {
            Button {
                Task { await importer.run(context: context) }
            } label: {
                if importer.isRunning {
                    ProgressView()
                } else {
                    Text("App Store에서 가져오기")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(importer.isRunning)

            Button("직접 추가") { showingAddApp = true }
        }
    }
}

extension View {
    func importAlert(_ importer: ImportController) -> some View {
        modifier(ImportAlertModifier(importer: importer))
    }
}

private struct ImportAlertModifier: ViewModifier {
    @Bindable var importer: ImportController

    func body(content: Content) -> some View {
        content.alert(
            importer.message?.title ?? "",
            isPresented: Binding(get: { importer.message != nil }, set: { if !$0 { importer.message = nil } }),
            presenting: importer.message
        ) { _ in
            Button("확인") {}
        } message: { message in
            Text(message.body)
        }
    }
}

private extension TodayView {
    /// Claude 가 먼저 본 앱. 사람이 이어서 보면(완료하면) 사라진다.
    func claudeCard(_ app: TrackedApp) -> some View {
        let session = app.pendingClaudeSession
        let pass = session?.count(of: .pass) ?? 0
        let fail = session?.count(of: .fail) ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AppIconView(app: app, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Label("Claude가 먼저 봤어요", systemImage: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.claude)
                    Text(app.name).font(.title3.bold())
                }
            }
            Text("통과 \(pass) · 실패 \(fail) · 나머지는 이어서 봐요")
                .font(.body)
                .foregroundStyle(.secondary)
            Button {
                router.startSession(app.id)
            } label: {
                Label("이어서 QA", systemImage: "arrow.forward.circle.fill")
                    .font(.body.bold())
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.claude)
            .accessibilityHint("Claude가 채운 결과를 이어받아 \(app.name)의 QA를 엽니다")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.claude.opacity(0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.claude.opacity(0.4), lineWidth: 1.5))
    }


    func startButton(_ app: TrackedApp) -> some View {
        Button {
            router.startSession(app.id)
        } label: {
            WideButtonLabel(title: "QA 시작", systemImage: "play.fill")
                .font(.title3.bold())
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .accessibilityHint("\(app.name)의 QA 체크리스트를 엽니다")
    }
}
