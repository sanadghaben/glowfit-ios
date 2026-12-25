import SwiftUI

// MARK: - سطر تذكير الروتين (فوق الخطوات)
struct RoutineReminderLine: View {
    let isMorning: Bool
    /// بيتغيّر لما الوقت ينحفظ عشان السطر ينرسم من جديد
    let version: Int
    let onTap: () -> Void

    var body: some View {
        let time = RoutineReminderPrefs.routineTime(isMorning: isMorning)
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: time == nil ? "bell.slash" : "bell.fill")
                    .font(.system(size: 14)).foregroundColor(AuthColors.lilac)
                Text(L("routine_reminder_line"))
                    .font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white)
                Spacer()
                Text(time.map { RoutineTimeRange.displayString(hhmm: $0) } ?? L("routine_reminder_off"))
                    .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.lilac)
                Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right")
                    .font(.system(size: 11, weight: .bold)).foregroundColor(AuthColors.textMuted)
            }
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(Color.white.opacity(0.04)).cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        .id(version)
    }
}

// MARK: - تنبيه أصفر لما الإشعارات مسكّرة
struct NotificationsOffBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(AuthColors.warning)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("routine_notifs_off_title")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
                Text(L("routine_notifs_off_body")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
                Button(L("routine_open_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.warning)
                .frame(minHeight: 44)
            }
            Spacer()
        }
        .padding(14)
        .background(AuthColors.warning.opacity(0.1)).cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AuthColors.warning.opacity(0.35), lineWidth: 1))
    }
}

// MARK: - وقت الروتين كله
struct RoutineTimeSheet: View {
    let isMorning: Bool
    let onSave: (String?) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var enabled: Bool
    @State private var time: Date

    init(isMorning: Bool, onSave: @escaping (String?) -> Void) {
        self.isMorning = isMorning
        self.onSave = onSave
        let current = RoutineReminderPrefs.routineTime(isMorning: isMorning)
        _enabled = State(initialValue: current != nil)
        _time = State(initialValue: current.flatMap { RoutineTimeRange.date(hhmm: $0) } ?? RoutineTimeRange.defaultTime(isMorning: isMorning))
    }

    var body: some View {
        AccountSheet(title: isMorning ? L("routine_time_title_morning") : L("routine_time_title_evening")) {
            Toggle(isOn: $enabled) {
                Text(L("routine_enable_reminder")).font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white)
            }
            .tint(AuthColors.primaryPurple)
            Text(L("routine_time_note"))
                .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
            if enabled {
                RoutineWindowPicker(isMorning: isMorning, time: $time)
            }
            SheetPrimaryButton(title: L("routine_save")) {
                onSave(enabled ? RoutineTimeRange.hhmm(time) : nil)
                dismiss()
            }
        }
    }
}

// MARK: - تذكير خطوة: مع الروتين / وقت خاص / بدون
struct ReminderTimeSheet: View {
    let step: GlowFitAPI.RoutineStepData
    let isMorning: Bool
    let onSave: (StepReminderMode, String?) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var mode: StepReminderMode
    @State private var time: Date

    init(step: GlowFitAPI.RoutineStepData, isMorning: Bool, onSave: @escaping (StepReminderMode, String?) -> Void) {
        self.step = step
        self.isMorning = isMorning
        self.onSave = onSave
        _mode = State(initialValue: RoutineReminderPrefs.mode(for: step))
        _time = State(initialValue: step.reminder_time.flatMap { RoutineTimeRange.date(hhmm: $0) } ?? RoutineTimeRange.defaultTime(isMorning: isMorning))
    }

    var body: some View {
        AccountSheet(title: String(format: L("routine_reminder_title"), step.displayTitle ?? L("routine_step_default_name"))) {
            ReminderModePicker(mode: $mode)
            if mode == .custom {
                RoutineWindowPicker(isMorning: isMorning, time: $time)
            }
            SheetPrimaryButton(title: L("routine_save")) {
                onSave(mode, mode == .custom ? RoutineTimeRange.hhmm(time) : nil)
                dismiss()
            }
        }
    }
}

struct ReminderModePicker: View {
    @Binding var mode: StepReminderMode
    var body: some View {
        VStack(spacing: 8) {
            ForEach(StepReminderMode.allCases) { m in
                Button { mode = m } label: {
                    HStack {
                        Text(m.label).font(.custom("Tajawal-Medium", size: 15)).foregroundColor(.white)
                        Spacer()
                        Image(systemName: mode == m ? "largecircle.fill.circle" : "circle")
                            .foregroundColor(mode == m ? AuthColors.lilac : AuthColors.textMuted)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 48)
                    .background(mode == m ? AuthColors.primaryPurple.opacity(0.18) : Color.white.opacity(0.04))
                    .cornerRadius(12)
                }
            }
        }
    }
}

/// ساعة بس جوا فترة الروتين. الوقت اللي برا الفترة ما بينختار أصلاً (زي الأندرويد: بنمنعه، ما بنغيّره لحاله)
struct RoutineWindowPicker: View {
    let isMorning: Bool
    @Binding var time: Date
    var body: some View {
        VStack(spacing: 8) {
            Text(isMorning ? L("routine_reminder_time_morning") : L("routine_reminder_time_evening"))
                .font(.custom("Tajawal-Medium", size: 12)).foregroundColor(AuthColors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            DatePicker("", selection: $time, in: RoutineTimeRange.range(isMorning: isMorning), displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).colorScheme(.dark).labelsHidden()
                .frame(maxWidth: .infinity)
            Text(RoutineTimeRange.displayString(time))
                .font(.custom("Tajawal-Bold", size: 15)).foregroundColor(AuthColors.lilac)
        }
    }
}

struct SheetPrimaryButton: View {
    let title: String
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.custom("Tajawal-Bold", size: 17)).foregroundColor(.white.opacity(enabled ? 1 : 0.6))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(enabled
                    ? AnyShapeStyle(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(Color.white.opacity(0.08)))
                .cornerRadius(14)
        }
        .disabled(!enabled)
    }
}

// MARK: - إضافة خطوة جديدة
struct NewStepRequest {
    let title: String
    let icon: String
    let note: String
    /// "morning" و/أو "evening"
    let targets: [String]
    /// لكل روتين: بعد أي خطوة ("" = بالأول). إذا الروتين مش موجود بالقاموس = بالآخر
    let afterStepId: [String: String]
    let mode: StepReminderMode
    let morningTime: String
    let eveningTime: String
}

struct AddCustomStepSheet: View {
    let isMorning: Bool
    let morningSteps: [GlowFitAPI.RoutineStepData]
    let eveningSteps: [GlowFitAPI.RoutineStepData]
    let onAdd: (NewStepRequest) -> Void
    @Environment(\.dismiss) var dismiss

    enum Target: String, CaseIterable, Identifiable { case morning, evening, both; var id: String { rawValue } }

    @State private var title = ""
    @State private var icon = "✨"
    @State private var note = ""
    @State private var target: Target
    /// id الخطوة اللي بتيجي بعدها؛ "" = بالأول، "__end" = بالآخر
    @State private var after = "__end"
    @State private var mode: StepReminderMode = .routine
    @State private var morningTime = RoutineTimeRange.defaultTime(isMorning: true)
    @State private var eveningTime = RoutineTimeRange.defaultTime(isMorning: false)

    let iconOptions = ["✨", "🧴", "💧", "🧼", "☀️", "🌙", "🧖‍♀️", "💆‍♀️", "🍯", "🧊"]
    /// «اختاري بسرعة»: بتعبّي الاسم والأيقونة
    struct Preset: Identifiable { let key: String; let icon: String; var id: String { key } }
    let presets: [Preset] = [
        Preset(key: "step_preset_toner", icon: "💧"), Preset(key: "step_preset_serum", icon: "✨"),
        Preset(key: "step_preset_eye_cream", icon: "👁️"), Preset(key: "step_preset_exfoliant", icon: "🧽"),
        Preset(key: "step_preset_mask", icon: "🧖‍♀️"),
    ]

    init(isMorning: Bool, morningSteps: [GlowFitAPI.RoutineStepData], eveningSteps: [GlowFitAPI.RoutineStepData],
         onAdd: @escaping (NewStepRequest) -> Void) {
        self.isMorning = isMorning
        self.morningSteps = morningSteps
        self.eveningSteps = eveningSteps
        self.onAdd = onAdd
        _target = State(initialValue: isMorning ? .morning : .evening)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespaces) }
    /// مكان الخطوة بيتحدد بس لما تكون لروتين واحد
    private var positionSteps: [GlowFitAPI.RoutineStepData]? {
        switch target {
        case .morning: return morningSteps
        case .evening: return eveningSteps
        case .both: return nil
        }
    }

    var body: some View {
        AccountSheet(title: L("routine_add_step_title")) {
            section(L("step_quick_pick")) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets) { p in
                            Button {
                                title = L(p.key); icon = p.icon
                            } label: {
                                HStack(spacing: 6) {
                                    Text(p.icon)
                                    Text(L(p.key)).font(.custom("Tajawal-Medium", size: 14))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(title == L(p.key) ? AuthColors.primaryPurple.opacity(0.25) : Color.white.opacity(0.06))
                                .cornerRadius(22)
                            }
                        }
                    }
                }
            }

            EditField(label: L("field_step_name"), icon: "text.cursor", text: $title)

            section(L("routine_choose_icon")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                    ForEach(iconOptions, id: \.self) { opt in
                        Button(action: { icon = opt }) {
                            Text(opt).font(.system(size: 22))
                                .frame(width: 44, height: 44)
                                .background(icon == opt ? AuthColors.primaryPurple.opacity(0.25) : Color.white.opacity(0.04))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(icon == opt ? AuthColors.primaryPurple : Color.clear, lineWidth: 1.5))
                        }
                    }
                }
            }

            section(L("step_which_routine")) {
                HStack(spacing: 8) {
                    ForEach(Target.allCases) { t in
                        Button { target = t; after = "__end" } label: {
                            Text(L("step_target_\(t.rawValue)")).font(.custom("Tajawal-Bold", size: 14))
                                .foregroundColor(target == t ? .white : AuthColors.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(target == t ? AuthColors.primaryPurple.opacity(0.3) : Color.white.opacity(0.05))
                                .cornerRadius(12)
                        }
                    }
                }
            }

            if let list = positionSteps, !list.isEmpty {
                section(L("step_position")) {
                    Menu {
                        Button(L("step_position_first")) { after = "" }
                        ForEach(list) { s in
                            Button(String(format: L("step_position_after"), s.displayTitle ?? L("routine_step_default_name"))) { after = s.id }
                        }
                        Button(L("step_position_last")) { after = "__end" }
                    } label: {
                        HStack {
                            Text(positionLabel(list)).font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").foregroundColor(AuthColors.textMuted)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 48)
                        .background(Color.white.opacity(0.05)).cornerRadius(12)
                    }
                }
            }

            EditField(label: L("field_note_optional"), icon: "note.text", text: $note)

            section(L("routine_step_reminder_title")) {
                ReminderModePicker(mode: $mode)
                if mode == .custom {
                    if target != .evening { RoutineWindowPicker(isMorning: true, time: $morningTime) }
                    if target != .morning { RoutineWindowPicker(isMorning: false, time: $eveningTime) }
                }
            }

            SheetPrimaryButton(title: L("routine_add_step_button"), enabled: !trimmedTitle.isEmpty) {
                let targets: [String] = target == .both ? ["morning", "evening"] : [target.rawValue]
                var afterMap: [String: String] = [:]
                if target != .both, after != "__end" { afterMap[target.rawValue] = after }
                onAdd(NewStepRequest(title: trimmedTitle, icon: icon, note: note, targets: targets, afterStepId: afterMap,
                                     mode: mode, morningTime: RoutineTimeRange.hhmm(morningTime),
                                     eveningTime: RoutineTimeRange.hhmm(eveningTime)))
                dismiss()
            }
            if trimmedTitle.isEmpty {
                Text(L("step_missing_name"))
                    .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func positionLabel(_ list: [GlowFitAPI.RoutineStepData]) -> String {
        if after == "" { return L("step_position_first") }
        if let s = list.first(where: { $0.id == after }) {
            return String(format: L("step_position_after"), s.displayTitle ?? L("routine_step_default_name"))
        }
        return L("step_position_last")
    }

    @ViewBuilder
    private func section<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white.opacity(0.85))
            content()
        }
    }
}
