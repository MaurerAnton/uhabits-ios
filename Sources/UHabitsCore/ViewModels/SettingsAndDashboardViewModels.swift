// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// ViewModel for the Settings screen, centralizing preference changes, reminder resync,
/// export/import actions, and database maintenance operations.
public final class SettingsViewModel {
    public struct ExportItem: Equatable, Sendable {
        public let title: String
        public let filename: String
        public let url: URL
        public let byteSize: Int
    }

    public struct StatusNotice: Equatable, Sendable {
        public let message: String
        public let isError: Bool

        public init(message: String, isError: Bool = false) {
            self.message = message
            self.isError = isError
        }
    }

    public let preferences: Preferences
    public let habitList: HabitList
    public let reminderScheduler: ReminderScheduler
    public let widgetPreferences: WidgetPreferences
    public private(set) var exportedItems: [ExportItem] = []
    public private(set) var lastNotice: StatusNotice?
    public private(set) var databaseAudit: DatabaseMaintenance.AuditReport?

    private let db: SQLiteDatabase?
    private let dbPath: String
    private let portability: DataPortabilityService

    public init(
        preferences: Preferences,
        habitList: HabitList,
        db: SQLiteDatabase?,
        dbPath: String,
        modelFactory: ModelFactory,
        commandRunner: CommandRunner,
        reminderScheduler: ReminderScheduler,
        widgetPreferences: WidgetPreferences? = nil
    ) {
        self.preferences = preferences
        self.habitList = habitList
        self.db = db
        self.dbPath = dbPath
        self.reminderScheduler = reminderScheduler
        self.widgetPreferences = widgetPreferences ?? WidgetPreferences(storage: MemoryPreferencesStorage())
        self.portability = DataPortabilityService(
            dbPath: dbPath,
            habitList: habitList,
            modelFactory: modelFactory,
            commandRunner: commandRunner
        )
    }

    // MARK: - Preference Bindings

    public var theme: AppTheme {
        get { preferences.appTheme }
        set { preferences.appTheme = newValue }
    }

    public var pureBlackEnabled: Bool {
        get { preferences.isPureBlackEnabled }
        set { preferences.isPureBlackEnabled = newValue }
    }

    public var primaryOrder: HabitOrder {
        get { preferences.defaultPrimaryOrder }
        set {
            preferences.defaultPrimaryOrder = newValue
            habitList.primaryOrder = newValue
        }
    }

    public var secondaryOrder: HabitOrder {
        get { preferences.defaultSecondaryOrder }
        set {
            preferences.defaultSecondaryOrder = newValue
            habitList.secondaryOrder = newValue
        }
    }

    public var firstWeekday: DayOfWeek {
        get { preferences.firstWeekday }
        set {
            preferences.setFirstWeekday(newValue)
            DateContext.setFirstWeekday(newValue)
            for h in habitList.getFiltered(.all).allHabits() {
                h.recompute()
            }
        }
    }

    public var showArchived: Bool {
        get { preferences.showArchived }
        set { preferences.showArchived = newValue }
    }

    public var showCompleted: Bool {
        get { preferences.showCompleted }
        set { preferences.showCompleted = newValue }
    }

    public var shortToggleEnabled: Bool {
        get { preferences.isShortToggleEnabled }
        set { preferences.isShortToggleEnabled = newValue }
    }

    public var reverseCheckmarks: Bool {
        get { preferences.isCheckmarkSequenceReversed }
        set { preferences.isCheckmarkSequenceReversed = newValue }
    }

    public var skipEnabled: Bool {
        get { preferences.isSkipEnabled }
        set { preferences.isSkipEnabled = newValue }
    }

    public var questionMarksEnabled: Bool {
        get { preferences.areQuestionMarksEnabled }
        set { preferences.areQuestionMarksEnabled = newValue }
    }

    public var midnightDelayEnabled: Bool {
        get { preferences.isMidnightDelayEnabled }
        set { preferences.isMidnightDelayEnabled = newValue }
    }

    // MARK: - Data Export & Import

    @discardableResult
    public func export(format: DataPortabilityService.ExportFormat, outputDirectory: URL? = nil) -> ExportItem? {
        do {
            let out = try portability.exportData(format: format, outputDirectory: outputDirectory)
            let item = ExportItem(
                title: format.displayTitle,
                filename: out.filename,
                url: out.url ?? URL(fileURLWithPath: out.filename),
                byteSize: out.byteCount
            )
            exportedItems.insert(item, at: 0)
            if exportedItems.count > 8 {
                exportedItems.removeLast()
            }
            lastNotice = StatusNotice(message: "Exported \(out.filename) (\(out.byteCount) bytes)")
            return item
        } catch {
            lastNotice = StatusNotice(message: "Export failed: \(error.localizedDescription)", isError: true)
            return nil
        }
    }

    @discardableResult
    public func importFile(at url: URL) -> Bool {
        let outcome = portability.importData(from: url)
        if outcome.success {
            reminderScheduler.rescheduleAllReminders(habitList)
            lastNotice = StatusNotice(message: outcome.message)
        } else {
            lastNotice = StatusNotice(message: outcome.message, isError: true)
        }
        return outcome.success
    }

    // MARK: - Maintenance

    public func resyncAllReminders() -> Int {
        reminderScheduler.rescheduleAllReminders(habitList)
        let count = reminderScheduler.scheduledRequests().count
        lastNotice = StatusNotice(message: "Scheduled \(count) reminder triggers")
        return count
    }

    @discardableResult
    public func runDatabaseAudit() -> DatabaseMaintenance.AuditReport? {
        guard let db = db else {
            lastNotice = StatusNotice(message: "Database handle unavailable", isError: true)
            return nil
        }
        let report = DatabaseMaintenance.audit(database: db)
        databaseAudit = report
        if report.isClean {
            lastNotice = StatusNotice(message: "Database healthy (\(report.habitsCount) habits, \(report.repetitionsCount) entries)")
        } else {
            lastNotice = StatusNotice(message: "Found \(report.orphanRepetitions) orphan entries", isError: true)
        }
        return report
    }

    public func repairAndVacuum() {
        guard let db = db else { return }
        DatabaseMaintenance.repairAnomalies(database: db)
        DatabaseMaintenance.vacuumAndAnalyze(database: db)
        lastNotice = StatusNotice(message: "Database repaired and compacted")
    }

    /// Builds a live widget snapshot from current habits and preferences.
    public func buildWidgetSnapshot(today: LocalDate = DateContext.getToday()) -> WidgetSnapshot {
        WidgetSnapshotEngine.buildSnapshots(
            habitList: habitList,
            widgetPrefs: widgetPreferences,
            today: today
        )
    }
}

/// ViewModel for the Analytics & Coaching Dashboard summarizing all habits,
/// momentum trends, risk alerts, milestones, and upcoming reminders.
public final class AnalyticsDashboardViewModel {
    public struct DashboardState: Equatable, Sendable {
        public let globalSummary: GlobalDashboardSummary
        public let rankings: [HabitReportEngine.HabitRankingRow]
        public let recommendations: [HabitInsightsEngine.CoachRecommendation]
        public let riskAssessments: [HabitInsightsEngine.BreakRiskAssessment]
        public let weeklyAgenda: [ReminderRecurrenceEngine.Occurrence]
        public let topCorrelation: CrossHabitAnalytics.CorrelationPair?
    }

    private let habitList: HabitList
    private let preferences: Preferences

    public init(habitList: HabitList, preferences: Preferences) {
        self.habitList = habitList
        self.preferences = preferences
    }

    public func buildState(today: LocalDate = DateContext.getToday()) -> DashboardState {
        let active = habitList.allHabits().filter { !$0.isArchived }
        let summary = GlobalDashboardSummary.compute(habitList: habitList, today: today)
        let rankings = HabitReportEngine.rankHabits(active, today: today)
        let recommendations = HabitInsightsEngine.recommendations(habitList: habitList, today: today)
        let risks = active.map { HabitInsightsEngine.assessBreakRisk(for: $0, today: today) }
            .sorted { $0.riskScore > $1.riskScore }
        let agenda = ReminderRecurrenceEngine.upcomingAgenda(habitList: habitList, daysAhead: 7, today: today)
        let correlations = CrossHabitAnalytics.allCorrelations(habits: active, windowDays: 60, today: today)
        return DashboardState(
            globalSummary: summary,
            rankings: rankings,
            recommendations: recommendations,
            riskAssessments: risks,
            weeklyAgenda: agenda,
            topCorrelation: correlations.first
        )
    }

    public func generateReport(today: LocalDate = DateContext.getToday()) -> String {
        HabitReportEngine.generateTextReport(habitList: habitList, today: today)
    }

    public func exportICS(today: LocalDate = DateContext.getToday()) -> String {
        ICSCalendarExporter.exportICS(habits: habitList.allHabits(), today: today)
    }

    public func consistencyForHabit(_ habit: Habit, windowDays: Int = 30, today: LocalDate = DateContext.getToday()) -> HabitInsightsEngine.ConsistencyMetrics {
        HabitInsightsEngine.consistencyMetrics(for: habit, windowDays: windowDays, today: today)
    }
}
