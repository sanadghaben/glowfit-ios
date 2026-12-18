import Foundation
import UIKit
import UserNotifications

/// يدير التذكيرات المحلية (Local Notifications) لخطوات الروتين — ما بيحتاج أي خدمة خارجية
/// (Firebase/OneSignal)، لأنه تذكير شخصي متكرر يومياً بالوقت اللي تحدّده المستخدمة، مو إشعار من سيرفر.
enum RoutineReminders {

    /// تطلب إذن الإشعارات من المستخدمة (مرة وحدة كافية، بيتذكر النظام الجواب)
    /// ولو وافقت، بنسجّل الجهاز فوراً مع آبل عشان يشتغل استقبال إشعارات Push الحقيقية كمان (نفس الإذن)
    static func requestPermission(completion: @escaping (Bool) -> Void = { _ in }) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
                if granted {
                    UIApplication.shared.registerForRemoteNotifications()
                }
                completion(granted)
            }
        }
    }

    /// يجدول تذكير يومي متكرر لخطوة معيّنة بالوقت المحدد ("HH:mm")
    static func schedule(stepId: String, title: String, time: String, isMorning: Bool) {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return }

        let content = UNMutableNotificationContent()
        content.title = isMorning ? L("reminder_morning_title") : L("reminder_evening_title")
        content.body = title
        content.sound = .default
        content.userInfo = ["route": "routine"] // عشان لما تضغط عليه ننقّلها لصفحة الروتين مباشرة

        var dateComponents = DateComponents()
        dateComponents.hour = parts[0]
        dateComponents.minute = parts[1]

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: "routine_step_\(stepId)", content: content, trigger: trigger)

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("⚠️ فشلت جدولة تذكير الروتين: \(error.localizedDescription)")
            }
        }
    }

    /// يلغي تذكير خطوة معيّنة (لو انمسح أو تعطّل)
    static func cancel(stepId: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["routine_step_\(stepId)"])
    }

    /// يعيد مزامنة كل التذكيرات دفعة وحدة بناءً على أحدث بيانات من قاعدة البيانات.
    /// التصميم النهائي: إشعار واحد لكل روتين («روتينك الصباحي جاهز · 3 خطوات») بوقت الروتين،
    /// والخطوة اللي إلها وقت خاص بتوصل لحالها وبتطلع من عدّ الروتين، والمسكّتة ما بتوصل.
    static func syncAll(with steps: [GlowFitAPI.RoutineStepData], routines: [GlowFitAPI.RoutineData]) {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        guard RoutineReminderPrefs.enabled else { return }
        for routine in routines {
            let isMorning = routine.time_of_day == "morning"
            let mine = steps.filter { $0.routine_id == routine.id }
            var routineCount = 0
            for step in mine {
                switch RoutineReminderPrefs.mode(for: step) {
                case .custom:
                    if let time = step.reminder_time, !time.isEmpty {
                        schedule(stepId: step.id, title: step.displayTitle ?? L("reminder_step_default"), time: time, isMorning: isMorning)
                    }
                case .routine: routineCount += 1
                case .none: break
                }
            }
            if routineCount > 0, let time = RoutineReminderPrefs.routineTime(isMorning: isMorning) {
                scheduleRoutine(isMorning: isMorning, stepCount: routineCount, time: time)
            }
        }
    }

    private static func scheduleRoutine(isMorning: Bool, stepCount: Int, time: String) {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return }
        let content = UNMutableNotificationContent()
        content.title = isMorning ? L("reminder_morning_ready") : L("reminder_evening_ready")
        content.body = String(format: L("reminder_routine_steps_count"), stepCount)
        content.sound = .default
        content.userInfo = ["route": "routine"]
        var dc = DateComponents(); dc.hour = parts[0]; dc.minute = parts[1]
        let request = UNNotificationRequest(identifier: "routine_\(isMorning ? "morning" : "evening")",
                                            content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true))
        UNUserNotificationCenter.current().add(request)
    }

    /// إذا الإشعارات مسكّرة من إعدادات الجوال (منعرض تنبيه أصفر بالروتين)
    static func checkDenied(_ completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async { completion(s.authorizationStatus == .denied) }
        }
    }
}

/// إعدادات التذكير اللي ما إلها عمود بالداتابيز، فبتنحفظ على الجهاز (زي الأندرويد):
/// وقت كل روتين، والخطوات اللي بدون تذكير. وقت الخطوة الخاص بضل بعمود reminder_time.
enum StepReminderMode: String, CaseIterable, Identifiable {
    case routine, custom, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .routine: return L("reminder_mode_routine")
        case .custom: return L("reminder_mode_custom")
        case .none: return L("reminder_mode_none")
        }
    }
}

enum RoutineReminderPrefs {
    private static let d = UserDefaults.standard

    /// المفتاح العام بإعدادات «الإشعارات والتذكير» بحسابي
    static var enabled: Bool {
        get { d.object(forKey: "gf_reminders_enabled") as? Bool ?? true }
        set { d.set(newValue, forKey: "gf_reminders_enabled") }
    }

    /// "HH:mm" أو nil (بدون تذكير للروتين). الافتراضي 7:00 الصبح و 8:00 المسا
    static func routineTime(isMorning: Bool) -> String? {
        let key = "gf_routine_time_\(isMorning ? "morning" : "evening")"
        if d.object(forKey: key) == nil { return isMorning ? "07:00" : "20:00" }
        let v = d.string(forKey: key) ?? ""
        return v.isEmpty ? nil : v
    }

    static func setRoutineTime(_ time: String?, isMorning: Bool) {
        d.set(time ?? "", forKey: "gf_routine_time_\(isMorning ? "morning" : "evening")")
    }

    private static var muted: Set<String> {
        get { Set(d.stringArray(forKey: "gf_muted_steps") ?? []) }
        set { d.set(Array(newValue), forKey: "gf_muted_steps") }
    }

    static func mode(for step: GlowFitAPI.RoutineStepData) -> StepReminderMode {
        if muted.contains(step.id) { return .none }
        if let t = step.reminder_time, !t.isEmpty { return .custom }
        return .routine
    }

    static func setMuted(_ on: Bool, stepId: String) {
        var m = muted
        if on { m.insert(stepId) } else { m.remove(stepId) }
        muted = m
    }
}
