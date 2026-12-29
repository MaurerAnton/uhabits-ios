// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Base task protocol mirroring `org.isoron.uhabits.core.tasks.Task`.
public protocol BackgroundTask: AnyObject {
    func doInBackground()
    func onPostExecute()
}

/// Synchronous task runner mirroring `TaskRunner`.
public final class TaskRunner {
    private var queue: [() -> Void] = []
    private let lock = NSLock()

    public init() {}

    public func execute(_ task: BackgroundTask) {
        task.doInBackground()
        task.onPostExecute()
    }

    public func enqueue(_ block: @escaping () -> Void) {
        lock.lock()
        queue.append(block)
        lock.unlock()
    }

    public func drain() {
        while true {
            lock.lock()
            let next = queue.isEmpty ? nil : queue.removeFirst()
            lock.unlock()
            guard let work = next else { break }
            work()
        }
    }

    public var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return queue.count
    }
}

/// Listener protocol for CSV export task matching `ExportCSVListener`.
public protocol ExportCSVListener {
    func onExportCSVFinished(_ archiveFilename: String?)
}

public final class ClosureExportCSVListener: ExportCSVListener {
    private let handler: (String?) -> Void

    public init(_ handler: @escaping (String?) -> Void) {
        self.handler = handler
    }

    public func onExportCSVFinished(_ archiveFilename: String?) {
        handler(archiveFilename)
    }
}

/// Exact port of `org.isoron.uhabits.core.tasks.ExportCSVTask`.
public final class ExportCSVTask: BackgroundTask {
    private let habitList: HabitList
    private let selectedHabits: [Habit]
    private let outputDirectory: String
    private let listener: ExportCSVListener
    public private(set) var archiveFilename: String?
    public private(set) var lastError: Error?

    public init(
        habitList: HabitList,
        selectedHabits: [Habit],
        outputDirectory: String,
        listener: ExportCSVListener
    ) {
        self.habitList = habitList
        self.selectedHabits = selectedHabits
        self.outputDirectory = outputDirectory
        self.listener = listener
    }

    public func doInBackground() {
        do {
            let exporter = HabitsCSVExporter(allHabits: habitList, selectedHabits: selectedHabits)
            let bytes = exporter.writeArchive()
            let dateStr = DateContext.getToday().toCSVString()
            let zipPath = (outputDirectory as NSString).appendingPathComponent("Loop Habits CSV \(dateStr).zip")
            let url = URL(fileURLWithPath: zipPath)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try bytes.write(to: url, options: .atomic)
            archiveFilename = zipPath
        } catch {
            lastError = error
            archiveFilename = nil
        }
    }

    public func onPostExecute() {
        listener.onExportCSVFinished(archiveFilename)
    }
}

/// Port of `org.isoron.uhabits.core.utils.MidnightTimer`:
/// Tracks day boundaries with optional Midnight Delay (default 3:00 AM) and notifies listener when day changes.
public final class MidnightTimer {
    public enum Timeframe: Equatable, Sendable {
        case today
        case yesterday
        case midday
    }

    public enum TriggerResult: Equatable, Sendable {
        case noDayChange(previous: LocalDate, current: LocalDate)
        case dayChanged(previous: LocalDate, current: LocalDate)
    }

    private var lastObservedDay: LocalDate
    private let hourOffset: Int
    private let minuteOffset: Int

    public init(hourOffset: Int = 0, minuteOffset: Int = 0, initialDay: LocalDate? = nil) {
        self.hourOffset = hourOffset
        self.minuteOffset = minuteOffset
        self.lastObservedDay = initialDay ?? Self.computeEffectiveToday(hourOffset: hourOffset, minuteOffset: minuteOffset)
    }

    public static func computeEffectiveToday(
        hourOffset: Int = 0,
        minuteOffset: Int = 0,
        now: Date = Date()
    ) -> LocalDate {
        // Midnight delay shifts clock backwards by hourOffset/minutesOffset before taking UTC day.
        let adjusted = now.addingTimeInterval(TimeInterval(-(hourOffset * 3600 + minuteOffset * 60)))
        let millis = Int64(adjusted.timeIntervalSince1970 * 1000.0)
        return LocalDate.fromUnixTime(millis)
    }

    public func getTimeframe(now: Date = Date()) -> Timeframe {
        let effective = Self.computeEffectiveToday(hourOffset: hourOffset, minuteOffset: minuteOffset, now: now)
        if effective > lastObservedDay {
            return .today
        } else if effective < lastObservedDay {
            return .yesterday
        } else {
            return .midday
        }
    }

    /// Evaluates whether the day transitioned since last check, updating internal tracking state.
    public func evaluate(currentDay: LocalDate) -> TriggerResult {
        let prev = lastObservedDay
        lastObservedDay = currentDay
        if prev != currentDay {
            return .dayChanged(previous: prev, current: currentDay)
        }
        return .noDayChange(previous: prev, current: currentDay)
    }

    /// Computes seconds from `date` until the next local day boundary plus optional delay.
    public static func secondsUntilNextMidnight(
        from now: Date,
        hourOffset: Int = 0,
        minuteOffset: Int = 0,
        calendar: Calendar = Calendar.current
    ) -> TimeInterval {
        let startOfToday = calendar.startOfDay(for: now)
        guard let nextMidnight = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return 3600
        }
        let target = nextMidnight.addingTimeInterval(TimeInterval(hourOffset * 3600 + minuteOffset * 60))
        return max(1.0, target.timeIntervalSince(now))
    }

    public var currentTrackedDay: LocalDate {
        lastObservedDay
    }
}
