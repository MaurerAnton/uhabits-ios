// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.io.HabitsCSVExporter`.
public final class HabitsCSVExporter {
    private let allHabits: HabitList
    private let selectedHabits: [Habit]
    private let delimiter = ","

    public init(allHabits: HabitList, selectedHabits: [Habit]) {
        self.allHabits = allHabits
        self.selectedHabits = selectedHabits
    }

    public func writeArchive() -> Data {
        let zip = ZipWriter()
        zip.addEntry("Habits.csv", allHabits.writeCSV())
        for h in selectedHabits {
            let dirName = habitDirName(h)
            zip.addEntry("\(dirName)Scores.csv", writeScores(h))
            zip.addEntry("\(dirName)Checkmarks.csv", writeEntries(h.computedEntries))
        }
        zip.addEntry("Scores.csv", writeMultipleHabitsScores())
        zip.addEntry("Checkmarks.csv", writeMultipleHabitsCheckmarks())
        return zip.toBytes()
    }

    private func habitDirName(_ h: Habit) -> String {
        let sane = sanitizeFilename(h.name)
        let pos = allHabits.indexOf(h) + 1
        return String(format: "%03d", pos) + " " + sane.trimmingCharacters(in: .whitespacesAndNewlines) + "/"
    }

    private func sanitizeFilename(_ name: String) -> String {
        let filtered = name.unicodeScalars.filter { scalar in
            let v = scalar.value
            // Keep a-z, A-Z, 0-9, space, '.', '_', '-'
            return (v >= 48 && v <= 57) ||
                   (v >= 65 && v <= 90) ||
                   (v >= 97 && v <= 122) ||
                   v == 32 || v == 46 || v == 95 || v == 45
        }
        let s = String(String.UnicodeScalarView(filtered))
        return String(s.prefix(100))
    }

    private func writeScores(_ habit: Habit) -> String {
        var sb = ""
        let today = DateContext.getToday()
        var oldest = today
        let known = habit.computedEntries.getKnown()
        if let last = known.last {
            oldest = last.date
        }
        sb += CSVCodec.formatLine(["Date", "Score"])
        for s in habit.scores.getByInterval(from: oldest, to: today) {
            sb += CSVCodec.formatLine([s.date.toCSVString(), String(format: "%.4f", s.value)])
        }
        return sb
    }

    private func writeEntries(_ entries: EntryList) -> String {
        var sb = ""
        sb += CSVCodec.formatLine(["Date", "Value", "Notes"])
        for entry in entries.getKnown() {
            sb += CSVCodec.formatLine([entry.date.toCSVString(), entry.formattedValue, entry.notes])
        }
        return sb
    }

    private func writeMultipleHabitsScores() -> String {
        var sb = ""
        writeMultipleHabitsHeader(&sb)
        let timeframe = getTimeframe()
        let oldest = timeframe.0
        let newest = DateContext.getToday()
        let scores = selectedHabits.map { habit in
            habit.scores.getByInterval(from: oldest, to: newest)
        }
        let days = oldest.daysUntil(newest)
        if days >= 0 {
            for i in 0...days {
                let date = newest.minus(i).toCSVString()
                sb += date + delimiter
                for j in selectedHabits.indices {
                    let list = scores[j]
                    let val = i < list.count ? list[i].value : 0.0
                    sb += String(format: "%.4f", val) + delimiter
                }
                sb += "\n"
            }
        }
        return sb
    }

    private func writeMultipleHabitsCheckmarks() -> String {
        var sb = ""
        writeMultipleHabitsHeader(&sb)
        let timeframe = getTimeframe()
        let oldest = timeframe.0
        let newest = DateContext.getToday()
        let checkmarks = selectedHabits.map { habit in
            habit.computedEntries.getByInterval(from: oldest, to: newest)
        }
        let days = oldest.daysUntil(newest)
        if days >= 0 {
            for i in 0...days {
                let date = newest.minus(i).toCSVString()
                sb += date + delimiter
                for j in selectedHabits.indices {
                    let list = checkmarks[j]
                    let formatted = i < list.count ? list[i].formattedValue : Entry(date: newest, value: Entry.unknown).formattedValue
                    sb += formatted + delimiter
                }
                sb += "\n"
            }
        }
        return sb
    }

    private func writeMultipleHabitsHeader(_ sb: inout String) {
        let fields = ["Date"] + selectedHabits.map { $0.name } + [""]
        sb += CSVCodec.formatLine(fields)
    }

    private func getTimeframe() -> (LocalDate, LocalDate) {
        var oldest = LocalDate(daysSince2000: 1_000_000)
        var newest = LocalDate(daysSince2000: 0)
        for habit in selectedHabits {
            let entries = habit.computedEntries.getKnown()
            guard let first = entries.first, let last = entries.last else { continue }
            if last.date.isOlderThan(oldest) { oldest = last.date }
            if first.date.isNewerThan(newest) { newest = first.date }
        }
        return (oldest, newest)
    }
}
