// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of Loop Habit Tracker's XML backup format (`HabitsXMLExporter` / `XMLImporter`).
/// Produces and consumes a structured XML archive containing `<habits>` and `<repetitions>`.
public enum LoopXMLCodec {
    public struct ArchiveHabit: Equatable, Sendable {
        public let uuid: String
        public let name: String
        public let question: String
        public let description: String
        public let category: String
        public let colorIndex: Int
        public let freqNum: Int
        public let freqDen: Int
        public let type: HabitType
        public let unit: String
        public let targetType: NumericalHabitType
        public let targetValue: Double
        public let isArchived: Bool
        public let position: Int
        public let reminderHour: Int?
        public let reminderMinute: Int?
        public let reminderDays: Int
        public let repetitions: [RepetitionRecord]
    }

    public struct RepetitionRecord: Equatable, Sendable {
        public let timestampMillis: Int64
        public let value: Int
        public let notes: String

        public init(timestampMillis: Int64, value: Int, notes: String) {
            self.timestampMillis = timestampMillis
            self.value = value
            self.notes = notes
        }
    }

    public struct Archive: Equatable, Sendable {
        public let databaseVersion: Int
        public let exportDay: LocalDate
        public let habits: [ArchiveHabit]
    }

    public static func escapeXML(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }

    public static func unescapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Serializes the entire habit list to Loop-compatible XML text.
    public static func exportXML(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> String {
        var sb = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        sb += "<loop-habits version=\"\(DATABASE_VERSION)\" exportDate=\"\(escapeXML(today.toCSVString()))\">\n"
        let habits = habitList.allHabits()
        for habit in habits {
            sb += "  <habit>\n"
            sb += "    <uuid>\(escapeXML(habit.uuid))</uuid>\n"
            sb += "    <name>\(escapeXML(habit.name))</name>\n"
            sb += "    <question>\(escapeXML(habit.question))</question>\n"
            sb += "    <description>\(escapeXML(habit.description))</description>\n"
            sb += "    <category>\(escapeXML(habit.category))</category>\n"
            sb += "    <color>\(habit.color.paletteIndex)</color>\n"
            sb += "    <freqNum>\(habit.frequency.numerator)</freqNum>\n"
            sb += "    <freqDen>\(habit.frequency.denominator)</freqDen>\n"
            sb += "    <type>\(habit.type.rawValue)</type>\n"
            sb += "    <unit>\(escapeXML(habit.unit))</unit>\n"
            sb += "    <targetType>\(habit.targetType.rawValue)</targetType>\n"
            sb += "    <targetValue>\(habit.targetValue)</targetValue>\n"
            sb += "    <archived>\(habit.isArchived ? 1 : 0)</archived>\n"
            sb += "    <position>\(habit.position)</position>\n"
            if let rem = habit.reminder {
                sb += "    <reminder hour=\"\(rem.hour)\" minute=\"\(rem.minute)\" days=\"\(rem.days.toInteger())\"/>\n"
            }
            sb += "    <repetitions>\n"
            for entry in habit.originalEntries.getKnown() {
                let ts = entry.date.unixTime
                sb += "      <repetition timestamp=\"\(ts)\" value=\"\(entry.value)\">\(escapeXML(entry.notes))</repetition>\n"
            }
            sb += "    </repetitions>\n"
            sb += "  </habit>\n"
        }
        sb += "</loop-habits>\n"
        return sb
    }

    /// Parses Loop XML export text back into an `Archive`.
    public static func importXML(_ xml: String) -> Archive? {
        guard let versionAttr = extractAttribute(xml, tag: "loop-habits", attr: "version"),
              let version = Int(versionAttr) else {
            return nil
        }
        let dateStr = extractAttribute(xml, tag: "loop-habits", attr: "exportDate") ?? ""
        let exportDay = parseDate(dateStr) ?? DateContext.getToday()

        var habits: [ArchiveHabit] = []
        let habitBlocks = extractAllBlocks(xml, tag: "habit")
        for block in habitBlocks {
            let uuid = extractTagText(block, tag: "uuid") ?? ""
            let name = extractTagText(block, tag: "name") ?? ""
            if name.isEmpty { continue }
            let question = extractTagText(block, tag: "question") ?? ""
            let desc = extractTagText(block, tag: "description") ?? ""
            let category = extractTagText(block, tag: "category") ?? ""
            let colorIndex = Int(extractTagText(block, tag: "color") ?? "") ?? 8
            let freqNum = Int(extractTagText(block, tag: "freqNum") ?? "") ?? 1
            let freqDen = Int(extractTagText(block, tag: "freqDen") ?? "") ?? 1
            let type = HabitType.fromInt(Int(extractTagText(block, tag: "type") ?? "") ?? 0)
            let unit = extractTagText(block, tag: "unit") ?? ""
            let targetType = NumericalHabitType.fromInt(Int(extractTagText(block, tag: "targetType") ?? "") ?? 0)
            let targetValue = Double(extractTagText(block, tag: "targetValue") ?? "") ?? 0.0
            let archived = (Int(extractTagText(block, tag: "archived") ?? "") ?? 0) != 0
            let position = Int(extractTagText(block, tag: "position") ?? "") ?? 0

            var remHour: Int? = nil
            var remMin: Int? = nil
            var remDays = 0
            if let remLine = extractSelfClosingTag(block, tag: "reminder") {
                remHour = extractAttribute(remLine, tag: "reminder", attr: "hour").flatMap { Int($0) }
                remMin = extractAttribute(remLine, tag: "reminder", attr: "minute").flatMap { Int($0) }
                remDays = extractAttribute(remLine, tag: "reminder", attr: "days").flatMap { Int($0) } ?? 0
            }

            var reps: [RepetitionRecord] = []
            for repLine in extractAllSelfClosingOrPaired(block, tag: "repetition") {
                let tsStr = extractAttribute(repLine, tag: "repetition", attr: "timestamp") ?? ""
                let valStr = extractAttribute(repLine, tag: "repetition", attr: "value") ?? ""
                if let ts = Int64(tsStr), let val = Int(valStr) {
                    let notes = extractPairedInnerText(repLine, tag: "repetition") ?? ""
                    reps.append(RepetitionRecord(
                        timestampMillis: ts,
                        value: val,
                        notes: unescapeXML(notes)
                    ))
                }
            }

            habits.append(ArchiveHabit(
                uuid: unescapeXML(uuid),
                name: unescapeXML(name),
                question: unescapeXML(question),
                description: unescapeXML(desc),
                category: unescapeXML(category),
                colorIndex: colorIndex,
                freqNum: freqNum,
                freqDen: freqDen,
                type: type,
                unit: unescapeXML(unit),
                targetType: targetType,
                targetValue: targetValue,
                isArchived: archived,
                position: position,
                reminderHour: remHour,
                reminderMinute: remMin,
                reminderDays: remDays,
                repetitions: reps
            ))
        }

        return Archive(databaseVersion: version, exportDay: exportDay, habits: habits)
    }

    /// Imports a parsed XML archive into the given `HabitList` and `ModelFactory`.
    @discardableResult
    public static func applyArchive(
        _ archive: Archive,
        to habitList: HabitList,
        modelFactory: ModelFactory
    ) -> Int {
        var imported = 0
        for item in archive.habits {
            let habit: Habit
            if let existing = habitList.getByUUID(item.uuid) {
                habit = existing
            } else {
                let h = modelFactory.buildHabit()
                if !item.uuid.isEmpty { h.uuid = item.uuid }
                habitList.add(h)
                habit = h
                imported += 1
            }
            habit.name = item.name
            habit.question = item.question
            habit.description = item.description
            habit.category = item.category
            habit.color = PaletteColor(item.colorIndex)
            habit.frequency = Frequency(item.freqNum, item.freqDen)
            habit.type = item.type
            habit.unit = item.unit
            habit.targetType = item.targetType
            habit.targetValue = item.targetValue
            habit.isArchived = item.isArchived
            habit.position = item.position
            if let h = item.reminderHour, let m = item.reminderMinute {
                habit.reminder = Reminder(hour: h, minute: m, days: WeekdayList(packedList: item.reminderDays))
            }
            for rep in item.repetitions {
                let date = LocalDate.fromUnixTime(rep.timestampMillis)
                habit.originalEntries.add(Entry(date: date, value: rep.value, notes: rep.notes))
            }
            habit.recompute()
            habitList.update(habit)
        }
        habitList.resort()
        return imported
    }

    // MARK: - Lightweight XML Extractors

    private static func extractAttribute(_ xml: String, tag: String, attr: String) -> String? {
        let pattern = "<\(tag)[^>]*\(attr)=\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(xml.startIndex..., in: xml)
        guard let match = regex.firstMatch(in: xml, range: range),
              match.numberOfRanges >= 2,
              let r = Range(match.range(at: 1), in: xml) else {
            return nil
        }
        return String(xml[r])
    }

    private static func extractTagText(_ xml: String, tag: String) -> String? {
        let open = "<\(tag)>"
        let close = "</\(tag)>"
        guard let s = xml.range(of: open), let e = xml.range(of: close, range: s.upperBound..<xml.endIndex) else {
            return nil
        }
        return String(xml[s.upperBound..<e.lowerBound])
    }

    private static func extractAllBlocks(_ xml: String, tag: String) -> [String] {
        let open = "<\(tag)>"
        let close = "</\(tag)>"
        var result: [String] = []
        var cursor = xml.startIndex
        while cursor < xml.endIndex,
              let s = xml.range(of: open, range: cursor..<xml.endIndex),
              let e = xml.range(of: close, range: s.upperBound..<xml.endIndex) {
            result.append(String(xml[s.lowerBound..<e.upperBound]))
            cursor = e.upperBound
        }
        return result
    }

    private static func extractSelfClosingTag(_ xml: String, tag: String) -> String? {
        let open = "<\(tag)"
        guard let s = xml.range(of: open) else { return nil }
        if let end = xml.range(of: "/>", range: s.upperBound..<xml.endIndex) {
            return String(xml[s.lowerBound..<end.upperBound])
        }
        return nil
    }

    private static func extractAllSelfClosingOrPaired(_ xml: String, tag: String) -> [String] {
        let open = "<\(tag)"
        var result: [String] = []
        var cursor = xml.startIndex
        while cursor < xml.endIndex,
              let s = xml.range(of: open, range: cursor..<xml.endIndex) {
            if let sc = xml.range(of: "/>", range: s.upperBound..<xml.endIndex) {
                result.append(String(xml[s.lowerBound..<sc.upperBound]))
                cursor = sc.upperBound
            } else if let close = xml.range(of: "</\(tag)>", range: s.upperBound..<xml.endIndex) {
                result.append(String(xml[s.lowerBound..<close.upperBound]))
                cursor = close.upperBound
            } else {
                break
            }
        }
        return result
    }

    private static func extractPairedInnerText(_ block: String, tag: String) -> String? {
        guard let openEnd = block.range(of: ">"),
              let close = block.range(of: "</\(tag)>", range: openEnd.upperBound..<block.endIndex) else {
            return nil
        }
        return String(block[openEnd.upperBound..<close.lowerBound])
    }

    private static func parseDate(_ raw: String) -> LocalDate? {
        let parts = raw.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return nil
        }
        return LocalDate(year: y, month: m, day: d)
    }
}
