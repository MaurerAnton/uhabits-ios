// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.models.ScoreList`.
public class ScoreList {
    private var map: [LocalDate: Score] = [:]
    private let lock = NSRecursiveLock()

    public init() {}

    public subscript(date: LocalDate) -> Score {
        lock.lock()
        defer { lock.unlock() }
        return map[date] ?? Score(date: date, value: 0.0)
    }

    /// Returns one score per day in `[from, to]`, newest first.
    public func getByInterval(from: LocalDate, to: LocalDate) -> [Score] {
        lock.lock()
        defer { lock.unlock() }
        var result: [Score] = []
        if from.isNewerThan(to) { return result }
        var current = to
        while !current.isOlderThan(from) {
            result.append(self[current])
            current = current.minus(1)
        }
        return result
    }

    /// Recomputes scores across `[from, to]` using Loop's exact rolling-window EMA algorithm.
    public func recompute(
        frequency: Frequency,
        isNumerical: Bool,
        numericalHabitType: NumericalHabitType,
        targetValue: Double,
        computedEntries: EntryList,
        from: LocalDate,
        to: LocalDate
    ) {
        lock.lock()
        defer { lock.unlock() }
        map.removeAll()
        var rollingSum = 0.0
        var numerator = frequency.numerator
        var denominator = frequency.denominator
        let freq = frequency.toDouble
        let intervalEntries = computedEntries.getByInterval(from: from, to: to)
        let values = intervalEntries.map { $0.value }
        let isAtMost = numericalHabitType == .atMost

        // For non-daily boolean habits, double numerator and denominator to smooth
        // irregular repetition schedules across weeks.
        if !isNumerical && freq < 1.0 {
            numerator *= 2
            denominator *= 2
        }

        var window: [Int] = []
        window.reserveCapacity(denominator + 1)
        var previousValue = (isNumerical && isAtMost) ? 1.0 : 0.0

        for i in 0..<values.count {
            let offset = values.count - i - 1
            let value = values[offset]
            if value != Entry.skip {
                window.append(value)
                if window.count > denominator {
                    let oldest = window.removeFirst()
                    if isNumerical {
                        rollingSum -= Double(max(0, oldest))
                    } else if oldest == Entry.yesManual {
                        rollingSum -= 1.0
                    }
                }

                if isNumerical {
                    rollingSum += Double(max(0, value))
                    let normalizedRollingSum = rollingSum / 1000.0
                    let percentageCompleted: Double
                    if !isAtMost {
                        if targetValue > 0 {
                            percentageCompleted = min(1.0, normalizedRollingSum / targetValue)
                        } else {
                            percentageCompleted = 1.0
                        }
                    } else {
                        if targetValue > 0 {
                            let raw = 1.0 - ((normalizedRollingSum - targetValue) / targetValue)
                            percentageCompleted = min(1.0, max(0.0, raw))
                        } else {
                            percentageCompleted = normalizedRollingSum > 0 ? 0.0 : 1.0
                        }
                    }
                    previousValue = Score.compute(
                        frequency: freq,
                        previousScore: previousValue,
                        checkmarkValue: percentageCompleted
                    )
                } else {
                    if value == Entry.yesManual {
                        rollingSum += 1.0
                    }
                    let percentageCompleted = min(1.0, rollingSum / Double(numerator))
                    previousValue = Score.compute(
                        frequency: freq,
                        previousScore: previousValue,
                        checkmarkValue: percentageCompleted
                    )
                }
            }
            let date = from.plus(i)
            map[date] = Score(date: date, value: previousValue)
        }
    }
}
