// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UserNotifications
import UHabitsCore

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    weak var viewModel: AppViewModel?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let uuid = userInfo["habitUUID"] as? String {
            Task { @MainActor in
                guard let vm = viewModel else { return }
                let today = DateContext.getToday()
                if response.actionIdentifier == UserNotificationReminderScheduler.doneActionIdentifier {
                    if let habit = vm.appState.habitList.getByUUID(uuid) {
                        vm.setEntry(habit, date: today, value: Entry.yesManual, notes: "")
                        vm.showMessage("Marked \(habit.name) done")
                    }
                } else if response.actionIdentifier == UserNotificationReminderScheduler.snoozeActionIdentifier {
                    let content = UNMutableNotificationContent()
                    content.title = response.notification.request.content.title
                    content.body = response.notification.request.content.body
                    content.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)
                    let req = UNNotificationRequest(
                        identifier: "uhabits-snooze-\(uuid)-\(Int(Date().timeIntervalSince1970))",
                        content: content,
                        trigger: trigger
                    )
                    center.add(req, withCompletionHandler: nil)
                    vm.showMessage("Snoozed reminder for 15 minutes")
                }
                completionHandler()
            }
            return
        }
        completionHandler()
    }
}

@main
struct UHabitsApp: App {
    @StateObject private var viewModel: AppViewModel
    @Environment(\.scenePhase) private var scenePhase
    private let notificationDelegate: NotificationDelegate

    init() {
        let vm = AppViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        let delegate = NotificationDelegate()
        delegate.viewModel = vm
        self.notificationDelegate = delegate
        UNUserNotificationCenter.current().delegate = delegate
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .environmentObject(viewModel)
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                viewModel.bumpRevision()
            }
        }
    }
}

private struct RootContainerView: View {
    @EnvironmentObject var viewModel: AppViewModel

    var body: some View {
        if viewModel.preferences.isFirstRun && !ProcessInfo.processInfo.arguments.contains("--ui-test-skip-intro") {
            IntroView()
        } else {
            MainHabitsListView()
        }
    }
}
