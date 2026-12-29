// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Sort orders matching `HabitList.Order`.
public enum HabitOrder: String, CaseIterable, Codable, Sendable {
    case byNameAsc = "BY_NAME_ASC"
    case byNameDesc = "BY_NAME_DESC"
    case byColorAsc = "BY_COLOR_ASC"
    case byColorDesc = "BY_COLOR_DESC"
    case byScoreAsc = "BY_SCORE_ASC"
    case byScoreDesc = "BY_SCORE_DESC"
    case byStatusAsc = "BY_STATUS_ASC"
    case byStatusDesc = "BY_STATUS_DESC"
    case byPosition = "BY_POSITION"

    public var displayName: String {
        switch self {
        case .byPosition: return "Manual"
        case .byNameAsc: return "Name (A-Z)"
        case .byNameDesc: return "Name (Z-A)"
        case .byColorAsc: return "Color (Ascending)"
        case .byColorDesc: return "Color (Descending)"
        case .byScoreAsc: return "Score (Low to High)"
        case .byScoreDesc: return "Score (High to Low)"
        case .byStatusAsc: return "Status (Ascending)"
        case .byStatusDesc: return "Status (Descending)"
        }
    }

    public var shortDisplayName: String {
        switch self {
        case .byPosition: return "Manual"
        case .byNameAsc: return "Name A-Z"
        case .byNameDesc: return "Name Z-A"
        case .byColorAsc: return "Color Asc"
        case .byColorDesc: return "Color Desc"
        case .byScoreAsc: return "Score Low"
        case .byScoreDesc: return "Score High"
        case .byStatusAsc: return "Status Asc"
        case .byStatusDesc: return "Status Desc"
        }
    }
}

/// Abstract ordered collection of habits, ported from `org.isoron.uhabits.core.models.HabitList`.
public protocol HabitList: AnyObject {
    var observable: ModelObservable { get }
    var filter: HabitMatcher { get set }
    var primaryOrder: HabitOrder { get set }
    var secondaryOrder: HabitOrder { get set }

    func add(_ habit: Habit)
    func getById(_ id: Int64) -> Habit?
    func getByUUID(_ uuid: String?) -> Habit?
    func getByPosition(_ position: Int) -> Habit?
    func getFiltered(_ matcher: HabitMatcher?) -> HabitList
    func indexOf(_ habit: Habit) -> Int
    func remove(_ habit: Habit)
    func removeAll()
    func reorder(from: Habit, to: Habit)
    func moveBefore(_ habit: Habit, ref: Habit)
    func moveAfter(_ habit: Habit, ref: Habit)
    func repair()
    func size() -> Int
    func update(_ habits: [Habit])
    func update(_ habit: Habit)
    func resort()
    func writeCSV() -> String
}

public extension HabitList {
    var isEmpty: Bool { size() == 0 }

    func allHabits() -> [Habit] {
        var arr: [Habit] = []
        for i in 0..<size() {
            if let h = getByPosition(i) {
                arr.append(h)
            }
        }
        return arr
    }

    func update(_ habit: Habit) {
        update([habit])
    }

    func removeAll() {
        let copy = allHabits()
        for h in copy { remove(h) }
        observable.notifyListeners()
    }

    func writeCSV() -> String {
        var output = CSVCodec.formatLine([
            "Position", "Name", "Type", "Question", "Description",
            "FrequencyNumerator", "FrequencyDenominator", "Color",
            "Unit", "Target Type", "Target Value", "Archived?", "Category"
        ])
        for i in 0..<size() {
            guard let habit = getByPosition(i) else { continue }
            let cols: [String] = [
                String(format: "%03d", i + 1),
                habit.name,
                habit.type.name,
                habit.question,
                habit.description,
                String(habit.frequency.numerator),
                String(habit.frequency.denominator),
                habit.color.toCsvColor(),
                habit.isNumerical ? habit.unit : "",
                habit.isNumerical ? habit.targetType.name : "",
                habit.isNumerical ? String(format: "%.1f", habit.targetValue) : "",
                habit.isArchived ? "true" : "false",
                habit.category
            ]
            output += CSVCodec.formatLine(cols)
        }
        return output
    }
}

/// In-memory implementation of `HabitList`, matching `MemoryHabitList`.
public class MemoryHabitList: HabitList {
    private var list: [Habit] = []
    private let lock = NSRecursiveLock()
    private var parent: MemoryHabitList?
    private var parentFilter: HabitMatcher?

    public let observable = ModelObservable()

    public var filter: HabitMatcher {
        get {
            lock.lock()
            defer { lock.unlock() }
            return secondaryFilter
        }
        set {
            lock.lock()
            secondaryFilter = newValue
            lock.unlock()
        }
    }
    private var secondaryFilter: HabitMatcher = HabitMatcher(isArchivedAllowed: true)

    public var primaryOrder: HabitOrder {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedPrimaryOrder
        }
        set {
            lock.lock()
            storedPrimaryOrder = newValue
            var all = allHabitsLocked()
            let sec = storedSecondaryOrder
            lock.unlock()
            MemoryHabitList.resortArray(&all, primary: newValue, secondary: sec)
            lock.lock()
            list = all
            lock.unlock()
        }
    }
    private var storedPrimaryOrder: HabitOrder = .byPosition

    public var secondaryOrder: HabitOrder {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedSecondaryOrder
        }
        set {
            lock.lock()
            storedSecondaryOrder = newValue
            let all = allHabitsLocked()
            let prim = storedPrimaryOrder
            lock.unlock()
            var sorted = all
            MemoryHabitList.resortArray(&sorted, primary: prim, secondary: newValue)
            lock.lock()
            list = sorted
            lock.unlock()
        }
    }
    private var storedSecondaryOrder: HabitOrder = .byNameAsc

    public init() {}

    public init(matcher: HabitMatcher, parent: MemoryHabitList) {
        self.parent = parent
        self.parentFilter = matcher
        self.secondaryFilter = matcher
        self.storedPrimaryOrder = parent.primaryOrder
        self.storedSecondaryOrder = parent.secondaryOrder
        loadFromParent()
    }

    private func throwIfHasParent() {
        precondition(parent == nil, "Filtered lists cannot be modified directly. Modify the parent list instead.")
    }

    public func add(_ habit: Habit) {
        lock.lock()
        defer { lock.unlock() }
        throwIfHasParent()
        if list.contains(where: { $0 === habit }) {
            return
        }
        if let id = habit.id {
            if list.contains(where: { $0.id == id }) {
                fatalError("Duplicate habit id \(id)")
            }
        } else {
            var maxId: Int64 = -1
            for h in list {
                if let hid = h.id, hid > maxId { maxId = hid }
            }
            habit.id = maxId + 1
        }
        list.append(habit)
        resortLocked()
    }

    public func getById(_ id: Int64) -> Habit? {
        lock.lock()
        defer { lock.unlock() }
        return list.first { $0.id == id }
    }

    public func getByUUID(_ uuid: String?) -> Habit? {
        guard let uuid = uuid else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return list.first { $0.uuid == uuid }
    }

    public func getByPosition(_ position: Int) -> Habit? {
        lock.lock()
        defer { lock.unlock() }
        guard position >= 0 && position < list.count else { return nil }
        return list[position]
    }

    public func getFiltered(_ matcher: HabitMatcher?) -> HabitList {
        let m = matcher ?? HabitMatcher(isArchivedAllowed: true)
        return MemoryHabitList(matcher: m, parent: self)
    }

    public func indexOf(_ habit: Habit) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return list.firstIndex { $0 === habit } ?? -1
    }

    public func remove(_ habit: Habit) {
        lock.lock()
        defer { lock.unlock() }
        throwIfHasParent()
        list.removeAll { $0 === habit }
        observable.notifyListeners()
    }

    public func reorder(from: Habit, to: Habit) {
        lock.lock()
        defer { lock.unlock() }
        throwIfHasParent()
        guard let fromIdx = list.firstIndex(where: { $0 === from }),
              let toIdx = list.firstIndex(where: { $0 === to }) else {
            return
        }
        let item = list.remove(at: fromIdx)
        list.insert(item, at: toIdx)
        for (idx, h) in list.enumerated() {
            h.position = idx
        }
        observable.notifyListeners()
    }

    public func moveBefore(_ habit: Habit, ref: Habit) {
        move(habit, ref: ref, before: true)
    }

    public func moveAfter(_ habit: Habit, ref: Habit) {
        move(habit, ref: ref, before: false)
    }

    private func move(_ habit: Habit, ref: Habit, before: Bool) {
        lock.lock()
        defer { lock.unlock() }
        throwIfHasParent()
        guard habit !== ref,
              let idx = list.firstIndex(where: { $0 === habit }) else { return }
        list.remove(at: idx)
        guard let refIdx = list.firstIndex(where: { $0 === ref }) else { return }
        list.insert(habit, at: before ? refIdx : refIdx + 1)
        for (i, h) in list.enumerated() {
            h.position = i
        }
        observable.notifyListeners()
    }

    public func repair() {
        lock.lock()
        defer { lock.unlock() }
        for (i, h) in list.enumerated() {
            h.position = i
        }
        observable.notifyListeners()
    }

    public func size() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return list.count
    }

    public func update(_ habits: [Habit]) {
        resort()
    }

    public func resort() {
        lock.lock()
        defer { lock.unlock() }
        resortLocked()
    }

    private func resortLocked() {
        let p = storedPrimaryOrder
        let s = storedSecondaryOrder
        MemoryHabitList.resortArray(&list, primary: p, secondary: s)
        observable.notifyListeners()
    }

    private func allHabitsLocked() -> [Habit] {
        list
    }

    private func loadFromParent() {
        lock.lock()
        defer { lock.unlock() }
        guard let parent = parent, let matcher = parentFilter else { return }
        list = parent.allHabits().filter { matcher.matches($0) }
        resortLocked()
    }

    private static func resortArray(_ arr: inout [Habit], primary: HabitOrder, secondary: HabitOrder) {
        arr.sort { h1, h2 in
            let catCmp = MemoryHabitList.categoryCompare(h1, h2)
            if catCmp != 0 { return catCmp < 0 }
            let firstCmp = MemoryHabitList.compare(h1, h2, order: primary)
            if firstCmp != 0 { return firstCmp < 0 }
            return MemoryHabitList.compare(h1, h2, order: secondary) < 0
        }
    }

    private static func categoryCompare(_ h1: Habit, _ h2: Habit) -> Int {
        let c1 = h1.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let c2 = h2.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if c1.isEmpty && c2.isEmpty { return 0 }
        if c1.isEmpty { return -1 }
        if c2.isEmpty { return 1 }
        return c1.lowercased().compare(c2.lowercased()).rawValue
    }

    private static func compare(_ h1: Habit, _ h2: Habit, order: HabitOrder) -> Int {
        let today = DateContext.getToday()
        switch order {
        case .byPosition:
            return h1.position == h2.position ? 0 : (h1.position < h2.position ? -1 : 1)
        case .byNameAsc:
            return cmpStr(h1.name, h2.name)
        case .byNameDesc:
            return cmpStr(h2.name, h1.name)
        case .byColorAsc:
            return cmpInt(h1.color.paletteIndex, h2.color.paletteIndex)
        case .byColorDesc:
            return cmpInt(h2.color.paletteIndex, h1.color.paletteIndex)
        case .byScoreDesc:
            return cmpDouble(h1.scores[today].value, h2.scores[today].value)
        case .byScoreAsc:
            return cmpDouble(h2.scores[today].value, h1.scores[today].value)
        case .byStatusDesc:
            let c1 = h1.isCompletedToday()
            let c2 = h2.isCompletedToday()
            if c1 != c2 { return c1 ? -1 : 1 }
            if h1.isNumerical != h2.isNumerical { return h1.isNumerical ? -1 : 1 }
            let v1 = h1.computedEntries.get(today).value
            let v2 = h2.computedEntries.get(today).value
            return cmpInt(v2, v1)
        case .byStatusAsc:
            let c1 = h1.isCompletedToday()
            let c2 = h2.isCompletedToday()
            if c1 != c2 { return c1 ? 1 : -1 }
            if h1.isNumerical != h2.isNumerical { return h1.isNumerical ? 1 : -1 }
            let v1 = h1.computedEntries.get(today).value
            let v2 = h2.computedEntries.get(today).value
            return cmpInt(v1, v2)
        }
    }

    private static func cmpStr(_ a: String, _ b: String) -> Int {
        if a < b { return -1 }
        if a > b { return 1 }
        return 0
    }

    private static func cmpInt(_ a: Int, _ b: Int) -> Int {
        if a < b { return -1 }
        if a > b { return 1 }
        return 0
    }

    private static func cmpDouble(_ a: Double, _ b: Double) -> Int {
        if a < b { return -1 }
        if a > b { return 1 }
        return 0
    }
}
