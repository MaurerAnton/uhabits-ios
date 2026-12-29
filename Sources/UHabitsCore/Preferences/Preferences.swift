// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Mapping of Loop Habit Tracker themes.
public enum AppTheme: Int, CaseIterable, Codable, Sendable {
    case automatic = 0
    case light = 1
    case dark = 2
    case pureBlack = 3

    public var displayName: String {
        switch self {
        case .automatic: return "System Default"
        case .light: return "Light"
        case .dark: return "Dark"
        case .pureBlack: return "Pure Black (AMOLED)"
        }
    }
}

/// Storage abstraction mirroring `org.isoron.uhabits.core.preferences.Preferences.Storage`.
public protocol PreferencesStorage: AnyObject {
    func clear()
    func getBoolean(_ key: String, defValue: Bool) -> Bool
    func putBoolean(_ key: String, value: Bool)
    func getInt(_ key: String, defValue: Int) -> Int
    func putInt(_ key: String, value: Int)
    func getLong(_ key: String, defValue: Int64) -> Int64
    func putLong(_ key: String, value: Int64)
    func getString(_ key: String, defValue: String) -> String
    func putString(_ key: String, value: String)
    func remove(_ key: String)
}

public extension PreferencesStorage {
    func putLongArray(_ key: String, values: [Int64]) {
        putString(key, value: values.map { String($0) }.joined(separator: ","))
    }

    func getLongArray(_ key: String, defValue: [Int64]) -> [Int64] {
        let s = getString(key, defValue: "")
        if s.isEmpty { return defValue }
        return s.split(separator: ",").compactMap { Int64($0) }
    }
}

/// In-memory storage for tests matching `MemoryStorage`.
public final class MemoryPreferencesStorage: PreferencesStorage {
    private var dict: [String: Any] = [:]
    private let lock = NSLock()

    public init() {}

    public func clear() {
        lock.lock()
        dict.removeAll()
        lock.unlock()
    }

    public func getBoolean(_ key: String, defValue: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return (dict[key] as? Bool) ?? defValue
    }

    public func putBoolean(_ key: String, value: Bool) {
        lock.lock()
        dict[key] = value
        lock.unlock()
    }

    public func getInt(_ key: String, defValue: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return (dict[key] as? Int) ?? defValue
    }

    public func putInt(_ key: String, value: Int) {
        lock.lock()
        dict[key] = value
        lock.unlock()
    }

    public func getLong(_ key: String, defValue: Int64) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return (dict[key] as? Int64) ?? defValue
    }

    public func putLong(_ key: String, value: Int64) {
        lock.lock()
        dict[key] = value
        lock.unlock()
    }

    public func getString(_ key: String, defValue: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        return (dict[key] as? String) ?? defValue
    }

    public func putString(_ key: String, value: String) {
        lock.lock()
        dict[key] = value
        lock.unlock()
    }

    public func remove(_ key: String) {
        lock.lock()
        dict.removeValue(forKey: key)
        lock.unlock()
    }
}

/// UserDefaults-backed storage for production iOS app.
public final class UserDefaultsPreferencesStorage: PreferencesStorage {
    private let defaults: UserDefaults
    private let suiteName: String?

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
        if let suite = suiteName, let d = UserDefaults(suiteName: suite) {
            self.defaults = d
        } else {
            self.defaults = UserDefaults.standard
        }
    }

    public func clear() {
        if let suite = suiteName {
            defaults.removePersistentDomain(forName: suite)
        } else {
            let domain = Bundle.main.bundleIdentifier ?? "com.maureranton.uhabits"
            defaults.removePersistentDomain(forName: domain)
        }
    }

    public func getBoolean(_ key: String, defValue: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return defValue }
        return defaults.bool(forKey: key)
    }

    public func putBoolean(_ key: String, value: Bool) {
        defaults.set(value, forKey: key)
    }

    public func getInt(_ key: String, defValue: Int) -> Int {
        guard defaults.object(forKey: key) != nil else { return defValue }
        return defaults.integer(forKey: key)
    }

    public func putInt(_ key: String, value: Int) {
        defaults.set(value, forKey: key)
    }

    public func getLong(_ key: String, defValue: Int64) -> Int64 {
        guard defaults.object(forKey: key) != nil else { return defValue }
        return defaults.object(forKey: key) as? Int64 ?? Int64(defaults.integer(forKey: key))
    }

    public func putLong(_ key: String, value: Int64) {
        defaults.set(NSNumber(value: value), forKey: key)
    }

    public func getString(_ key: String, defValue: String) -> String {
        defaults.string(forKey: key) ?? defValue
    }

    public func putString(_ key: String, value: String) {
        defaults.set(value, forKey: key)
    }

    public func remove(_ key: String) {
        defaults.removeObject(forKey: key)
    }
}

/// Exact port of `org.isoron.uhabits.core.preferences.Preferences`.
public final class Preferences {
    public static let midnightDelayHours = 3

    public enum ListenerEvent {
        case checkmarkSequenceChanged
        case notificationsChanged
        case questionMarksChanged
    }

    private let storage: PreferencesStorage
    private var listeners: [(ListenerEvent) -> Void] = []
    private var cachedReverseCheckmarks: Bool?

    public init(storage: PreferencesStorage) {
        self.storage = storage
    }

    public func addListener(_ listener: @escaping (ListenerEvent) -> Void) {
        listeners.append(listener)
    }

    public func clearListeners() {
        listeners.removeAll()
    }

    private func notify(_ event: ListenerEvent) {
        for l in listeners { l(event) }
    }

    public func getDefaultHabitColor(fallback: Int) -> Int {
        storage.getInt("pref_default_habit_palette_color", defValue: fallback)
    }

    public func setDefaultHabitColor(_ color: Int) {
        storage.putInt("pref_default_habit_palette_color", value: color)
    }

    public var defaultPrimaryOrder: HabitOrder {
        get {
            let name = storage.getString("pref_default_order", defValue: "BY_POSITION")
            return HabitOrder(rawValue: name) ?? .byPosition
        }
        set {
            storage.putString("pref_default_order", value: newValue.rawValue)
        }
    }

    public var defaultSecondaryOrder: HabitOrder {
        get {
            let name = storage.getString("pref_default_secondary_order", defValue: "BY_NAME_ASC")
            return HabitOrder(rawValue: name) ?? .byPosition
        }
        set {
            storage.putString("pref_default_secondary_order", value: newValue.rawValue)
        }
    }

    public var scoreCardSpinnerPosition: Int {
        get { min(4, max(0, storage.getInt("pref_score_view_interval", defValue: 1))) }
        set { storage.putInt("pref_score_view_interval", value: newValue) }
    }

    public var barCardBoolSpinnerPosition: Int {
        get { min(3, max(0, storage.getInt("pref_bar_card_bool_spinner", defValue: 0))) }
        set { storage.putInt("pref_bar_card_bool_spinner", value: newValue) }
    }

    public var barCardNumericalSpinnerPosition: Int {
        get { min(4, max(0, storage.getInt("pref_bar_card_numerical_spinner", defValue: 0))) }
        set { storage.putInt("pref_bar_card_numerical_spinner", value: newValue) }
    }

    public var lastHintNumber: Int {
        storage.getInt("last_hint_number", defValue: -1)
    }

    public var lastHintDate: LocalDate? {
        let unixTime = storage.getLong("last_hint_timestamp", defValue: -1)
        return unixTime < 0 ? nil : LocalDate.fromUnixTime(unixTime)
    }

    public func updateLastHint(number: Int, date: LocalDate) {
        storage.putInt("last_hint_number", value: number)
        storage.putLong("last_hint_timestamp", value: date.unixTime)
    }

    public var showArchived: Bool {
        get { storage.getBoolean("pref_show_archived", defValue: false) }
        set { storage.putBoolean("pref_show_archived", value: newValue) }
    }

    public var showCompleted: Bool {
        get { storage.getBoolean("pref_show_completed", defValue: true) }
        set { storage.putBoolean("pref_show_completed", value: newValue) }
    }

    public var theme: Int {
        get { storage.getInt("pref_theme", defValue: AppTheme.automatic.rawValue) }
        set { storage.putInt("pref_theme", value: newValue) }
    }

    public var appTheme: AppTheme {
        get { AppTheme(rawValue: theme) ?? .automatic }
        set { theme = newValue.rawValue }
    }

    public var launchCount: Int {
        storage.getInt("launch_count", defValue: 0)
    }

    public func incrementLaunchCount() {
        storage.putInt("launch_count", value: launchCount + 1)
    }

    public var isDeveloper: Bool {
        get { storage.getBoolean("pref_developer", defValue: false) }
        set { storage.putBoolean("pref_developer", value: newValue) }
    }

    public var isFirstRun: Bool {
        get { storage.getBoolean("pref_first_run", defValue: true) }
        set { storage.putBoolean("pref_first_run", value: newValue) }
    }

    public var isPureBlackEnabled: Bool {
        get { storage.getBoolean("pref_pure_black", defValue: false) }
        set { storage.putBoolean("pref_pure_black", value: newValue) }
    }

    public var isShortToggleEnabled: Bool {
        get { storage.getBoolean("pref_short_toggle", defValue: false) }
        set { storage.putBoolean("pref_short_toggle", value: newValue) }
    }

    public var isConfettiAnimationDisabled: Bool {
        get { storage.getBoolean("pref_disable_animation", defValue: false) }
        set { storage.putBoolean("pref_disable_animation", value: newValue) }
    }

    public var isNotificationsSticky: Bool {
        get { storage.getBoolean("pref_sticky_notifications", defValue: false) }
        set {
            storage.putBoolean("pref_sticky_notifications", value: newValue)
            notify(.notificationsChanged)
        }
    }

    public var isCheckmarkSequenceReversed: Bool {
        get {
            if let cached = cachedReverseCheckmarks { return cached }
            let val = storage.getBoolean("pref_checkmark_reverse_order", defValue: false)
            cachedReverseCheckmarks = val
            return val
        }
        set {
            cachedReverseCheckmarks = newValue
            storage.putBoolean("pref_checkmark_reverse_order", value: newValue)
            notify(.checkmarkSequenceChanged)
        }
    }

    public var isMidnightDelayEnabled: Bool {
        get { storage.getBoolean("pref_midnight_delay", defValue: false) }
        set {
            storage.putBoolean("pref_midnight_delay", value: newValue)
            notify(.checkmarkSequenceChanged)
        }
    }

    public var midnightDelayHours: Int {
        isMidnightDelayEnabled ? Preferences.midnightDelayHours : 0
    }

    public var lastAppVersion: Int {
        get { storage.getInt("last_version", defValue: 0) }
        set { storage.putInt("last_version", value: newValue) }
    }

    public var widgetOpacity: Int {
        get { Int(storage.getString("pref_widget_opacity", defValue: "255")) ?? 255 }
        set { storage.putString("pref_widget_opacity", value: String(newValue)) }
    }

    public var isSkipEnabled: Bool {
        get { storage.getBoolean("pref_skip_enabled", defValue: false) }
        set { storage.putBoolean("pref_skip_enabled", value: newValue) }
    }

    public var areQuestionMarksEnabled: Bool {
        get { storage.getBoolean("pref_unknown_enabled", defValue: false) }
        set {
            storage.putBoolean("pref_unknown_enabled", value: newValue)
            notify(.questionMarksChanged)
        }
    }

    /// First weekday as 1..7 (Sunday=1..Saturday=7), respecting locale if unset.
    public var firstWeekdayInt: Int {
        let raw = storage.getString("pref_first_weekday", defValue: "")
        if raw.isEmpty { return DateContext.getFirstWeekdayNumberAccordingToLocale() }
        return Int(raw) ?? DateContext.getFirstWeekdayNumberAccordingToLocale()
    }

    public var firstWeekday: DayOfWeek {
        let raw = storage.getString("pref_first_weekday", defValue: "-1")
        let num = Int(raw) ?? -1
        let weekdayNum = num < 0 ? DateContext.getFirstWeekdayNumberAccordingToLocale() : num
        return DayOfWeek(oneBased: weekdayNum)
    }

    public func setFirstWeekday(_ weekday: DayOfWeek) {
        storage.putString("pref_first_weekday", value: String(weekday.oneBasedIndex))
    }

    public func clear() {
        storage.clear()
        cachedReverseCheckmarks = nil
    }
}
