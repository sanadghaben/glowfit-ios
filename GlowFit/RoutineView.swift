import SwiftUI
import Combine

// MARK: - Routine View
struct RoutineView: View {
    @State private var selectedSegment: RoutineSegment = .morning
    @State private var routines: [GlowFitAPI.RoutineData] = []
    @State private var allSteps: [GlowFitAPI.RoutineStepData] = []
    @State private var completionsByDate: [String: [String]] = [:]
    @State private var isLoading = true
    @State private var isGenerating = false
    @State private var errorMessage: String? = nil
    @State private var showAddStep = false
    @State private var reminderStep: GlowFitAPI.RoutineStepData? = nil
    @State private var showRoutineTime = false
    @State private var notificationsDenied = false
    /// بيتغيّر لما تتغيّر إعدادات التذكير المحلية عشان الشاشة تنرسم من جديد
    @State private var prefsVersion = 0

    private var todayString: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    private var currentRoutineId: String? {
        routines.first(where: { $0.time_of_day == (selectedSegment == .morning ? "morning" : "evening") })?.id
    }
    private var currentSteps: [GlowFitAPI.RoutineStepData] {
        guard let id = currentRoutineId else { return [] }
        return allSteps.filter { $0.routine_id == id }.sorted { ($0.step_order ?? 0) < ($1.step_order ?? 0) }
    }
    private var completedTodayIds: Set<String> { Set(completionsByDate[todayString] ?? []) }
    private var completedCount: Int { currentSteps.filter { completedTodayIds.contains($0.id) }.count }
    private var progress: Double { currentSteps.isEmpty ? 0 : Double(completedCount) / Double(currentSteps.count) }

    private var allStepIds: Set<String> { Set(allSteps.map { $0.id }) }
    private var streak: Int {
        guard !allSteps.isEmpty else { return 0 }
        let cal = Calendar.current
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"
        var streakCount = 0, dayOffset = 0, skippedToday = false
        while true {
            guard let date = cal.date(byAdding: .day, value: -dayOffset, to: Date()) else { break }
            let dateStr = formatter.string(from: date)
            let doneCount = Set(completionsByDate[dateStr] ?? []).intersection(allStepIds).count
            if doneCount >= allSteps.count {
                streakCount += 1; dayOffset += 1
            } else if dayOffset == 0 && !skippedToday {
                skippedToday = true; dayOffset += 1
            } else { break }
        }
        return streakCount
    }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            AuthBackgroundView()

            if isLoading {
                ProgressView().tint(.white)
            } else if routines.isEmpty {
                RoutineEmptyState(isGenerating: $isGenerating, errorMessage: $errorMessage, onGenerate: generateRoutine)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        RoutineHeaderView(isGenerating: isGenerating, onRegenerate: generateRoutine)
                        RoutineSegmentPicker(selected: $selectedSegment)
                        RoutineProgressCard(completed: completedCount, total: currentSteps.count, progress: progress, streak: streak)
                        if notificationsDenied { NotificationsOffBanner() }
                        RoutineReminderLine(isMorning: selectedSegment == .morning, version: prefsVersion) { showRoutineTime = true }
                        RoutineStepsSection(steps: currentSteps, isDone: { completedTodayIds.contains($0) }, onToggle: toggleStep,
                                            onSetReminder: { step in reminderStep = step },
                                            onAddStep: { showAddStep = true },
                                            onDelete: deleteStep,
                                            onMoveUp: { moveStep($0, direction: -1) },
                                            onMoveDown: { moveStep($0, direction: 1) })
                        RoutineTipsCard(segment: selectedSegment)
                        Color.clear.frame(height: 100)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                }
            }
        }
        .navigationBarHidden(true)
        .autoLayoutDirection()
        .onAppear {
            loadAll()
            RoutineReminders.checkDenied { notificationsDenied = $0 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            RoutineReminders.checkDenied { notificationsDenied = $0 }
        }
        .sheet(isPresented: $showAddStep) {
            AddCustomStepSheet(isMorning: selectedSegment == .morning,
                               morningSteps: steps(for: "morning"), eveningSteps: steps(for: "evening"),
                               onAdd: addStep)
        }
        .sheet(item: $reminderStep) { step in
            ReminderTimeSheet(step: step, isMorning: selectedSegment == .morning, onSave: { mode, time in setReminder(step: step, mode: mode, time: time) })
        }
        .sheet(isPresented: $showRoutineTime) {
            RoutineTimeSheet(isMorning: selectedSegment == .morning) { time in
                RoutineReminderPrefs.setRoutineTime(time, isMorning: selectedSegment == .morning)
                if time != nil { RoutineReminders.requestPermission() }
                prefsVersion += 1
                RoutineReminders.syncAll(with: allSteps, routines: routines)
            }
        }
    }

    private func loadAll() {
        GlowFitAPI.getMyRoutines { fetchedRoutines, fetchedSteps in
            routines = fetchedRoutines
            allSteps = fetchedSteps
            RoutineReminders.syncAll(with: fetchedSteps, routines: fetchedRoutines)
            GlowFitAPI.getCompletionHistory { history in
                completionsByDate = history
                isLoading = false
            }
        }
    }

    private func steps(for timeOfDay: String) -> [GlowFitAPI.RoutineStepData] {
        guard let id = routines.first(where: { $0.time_of_day == timeOfDay })?.id else { return [] }
        return allSteps.filter { $0.routine_id == id }.sorted { ($0.step_order ?? 0) < ($1.step_order ?? 0) }
    }

    /// إضافة خطوة لروتين واحد أو للاثنين، بعد خطوة معيّنة (nil = بالآخر، "" = بالأول)
    private func addStep(_ new: NewStepRequest) {
        let group = DispatchGroup()
        for tod in new.targets {
            guard let routineId = routines.first(where: { $0.time_of_day == tod })?.id else { continue }
            let list = steps(for: tod)
            let isMorning = tod == "morning"
            var insertAt = list.count
            if let after = new.afterStepId[tod] {
                insertAt = after.isEmpty ? 0 : ((list.firstIndex { $0.id == after } ?? (list.count - 1)) + 1)
            }
            // نزيح الخطوات اللي بعد المكان الجديد خطوة لتحت
            for (i, step) in list.enumerated() where i >= insertAt {
                group.enter()
                GlowFitAPI.updateStepOrder(stepId: step.id, newOrder: i + 1) { _ in group.leave() }
            }
            for (i, step) in list.enumerated() where i < insertAt && step.step_order != i {
                group.enter()
                GlowFitAPI.updateStepOrder(stepId: step.id, newOrder: i) { _ in group.leave() }
            }
            let time: String? = new.mode == .custom ? (isMorning ? new.morningTime : new.eveningTime) : nil
            group.enter()
            GlowFitAPI.addCustomStep(routineId: routineId, title: new.title, icon: new.icon, note: new.note,
                                     reminderTime: time, order: insertAt) { _ in group.leave() }
        }
        if new.mode != .none { RoutineReminders.requestPermission() }
        group.notify(queue: .main) {
            if new.mode == .none {
                // الخطوة الجديدة ما إلها id لسا، فمنعلّمها بعد ما تنحمّل
                GlowFitAPI.getMyRoutines { _, st in
                    for s in st where s.displayTitle == new.title && !allSteps.contains(where: { $0.id == s.id }) {
                        RoutineReminderPrefs.setMuted(true, stepId: s.id)
                    }
                    loadAll()
                }
            } else {
                loadAll()
            }
        }
    }

    private func setReminder(step: GlowFitAPI.RoutineStepData, mode: StepReminderMode, time: String?) {
        RoutineReminderPrefs.setMuted(mode == .none, stepId: step.id)
        if mode != .none { RoutineReminders.requestPermission() }
        let newTime: String? = mode == .custom ? time : nil
        prefsVersion += 1
        if newTime == step.reminder_time || (newTime == nil && (step.reminder_time ?? "").isEmpty) {
            RoutineReminders.syncAll(with: allSteps, routines: routines)
            return
        }
        GlowFitAPI.updateStepReminder(stepId: step.id, reminderTime: newTime) { success in
            if success { loadAll() }
        }
    }

    private func deleteStep(_ stepId: String) {
        RoutineReminders.cancel(stepId: stepId)
        GlowFitAPI.deleteRoutineStep(stepId: stepId) { success in
            if success { loadAll() }
        }
    }

    private func moveStep(_ stepId: String, direction: Int) {
        let sorted = currentSteps
        guard let index = sorted.firstIndex(where: { $0.id == stepId }) else { return }
        let targetIndex = index + direction
        guard targetIndex >= 0 && targetIndex < sorted.count else { return }
        let current = sorted[index]
        let target = sorted[targetIndex]
        GlowFitAPI.swapStepOrder(
            stepA: current.id, orderA: current.step_order ?? index,
            stepB: target.id, orderB: target.step_order ?? targetIndex
        ) { success in
            if success { loadAll() }
        }
    }

    private func generateRoutine() {
        guard !isGenerating else { return }
        isGenerating = true
        errorMessage = nil
        GlowFitAPI.generateRoutine { result in
            switch result {
            case .success:
                loadAll()
                isGenerating = false
            case .failure(let message):
                errorMessage = message
                isGenerating = false
                isLoading = false
            }
        }
    }

    private func toggleStep(_ stepId: String) {
        let isCurrentlyDone = completedTodayIds.contains(stepId)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            var todayList = completionsByDate[todayString] ?? []
            if isCurrentlyDone {
                todayList.removeAll { $0 == stepId }
            } else {
                todayList.append(stepId)
            }
            completionsByDate[todayString] = todayList
        }
        GlowFitAPI.toggleStepCompletion(stepId: stepId, isCompleting: !isCurrentlyDone) { success in
            if !success {
                withAnimation {
                    var todayList = completionsByDate[todayString] ?? []
                    if isCurrentlyDone {
                        todayList.append(stepId)
                    } else {
                        todayList.removeAll { $0 == stepId }
                    }
                    completionsByDate[todayString] = todayList
                }
            }
        }
    }
}

// MARK: - Empty State (ما في روتين لسا)
struct RoutineEmptyState: View {
    @Binding var isGenerating: Bool
    @Binding var errorMessage: String?
    let onGenerate: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("🧴").font(.system(size: 50))
            Text(L("routine_no_routine_yet"))
                .font(.custom("Tajawal-Bold", size: 18))
                .foregroundColor(.white)
            Text(L("routine_no_routine_cta"))
                .font(.custom("Tajawal-Regular", size: 13))
                .foregroundColor(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)

            if let errorMessage = errorMessage {
                Text(errorMessage)
                    .font(.custom("Tajawal-Medium", size: 13))
                    .foregroundColor(Color(red: 0.97, green: 0.44, blue: 0.44))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }

            Button(action: onGenerate) {
                if isGenerating {
                    ProgressView().tint(.white).frame(maxWidth: 220).padding(.vertical, 16)
                } else {
                    Text(L("routine_build_now"))
                        .font(.custom("Tajawal-Bold", size: 16)).foregroundColor(.white)
                        .frame(maxWidth: 220).padding(.vertical, 16)
                }
            }
            .disabled(isGenerating)
            .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
            .cornerRadius(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 20)
    }
}

// MARK: - Segment
enum RoutineSegment: String, CaseIterable {
    case morning = "الصباح ☀️"
    case evening = "المساء 🌙"

    var displayName: String {
        self == .morning ? L("routine_morning_tab") : L("routine_evening_tab")
    }
}

// MARK: - Header
struct RoutineHeaderView: View {
    let isGenerating: Bool
    let onRegenerate: () -> Void
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("routine_care_title"))
                    .font(.custom("Tajawal-Bold", size: 22))
                    .foregroundColor(.white)
                Text(L("routine_care_subtitle"))
                    .font(.custom("Tajawal-Regular", size: 13))
                    .foregroundColor(AuthColors.textSecondary)
            }
            Spacer()
            Button(action: onRegenerate) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                    if isGenerating {
                        ProgressView().tint(.white).scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .disabled(isGenerating)
        }
    }
}

// MARK: - Segment Picker
struct RoutineSegmentPicker: View {
    @Binding var selected: RoutineSegment
    var body: some View {
        HStack(spacing: 0) {
            ForEach(RoutineSegment.allCases, id: \.self) { seg in
                Button(action: { withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { selected = seg } }) {
                    Text(seg.displayName)
                        .font(.custom("Tajawal-Bold", size: 14))
                        .foregroundColor(selected == seg ? .white : Color.white.opacity(0.65))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            Group {
                                if selected == seg {
                                    LinearGradient(colors: [AuthColors.primaryPurple.opacity(0.55), AuthColors.primaryPink.opacity(0.35)],
                                                   startPoint: .leading, endPoint: .trailing)
                                    .cornerRadius(10)
                                } else { Color.clear }
                            }
                        )
                }
            }
        }
        .padding(5)
        .background(Color.white.opacity(0.04))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }
}

// MARK: - Progress Card
struct RoutineProgressCard: View {
    let completed: Int
    let total: Int
    let progress: Double
    let streak: Int
    @State private var animated = false

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(format: L("routine_progress_of"), completed, total))
                        .font(.custom("Tajawal-Bold", size: 30))
                        .foregroundColor(.white)
                    Text(L("routine_steps_completed_today"))
                        .font(.custom("Tajawal-Regular", size: 13))
                        .foregroundColor(AuthColors.textSecondary)
                }
                Spacer()
                VStack(spacing: 4) {
                    ZStack {
                        Circle().fill(AuthColors.warning.opacity(0.15)).frame(width: 52, height: 52)
                        Image(systemName: "flame.fill").font(.system(size: 22)).foregroundColor(AuthColors.warning)
                    }
                    Text(String(format: L("routine_streak_days"), streak))
                        .font(.custom("Tajawal-Bold", size: 12))
                        .foregroundColor(Color(red: 0.98, green: 0.75, blue: 0.14))
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)).frame(height: 8)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * (animated ? progress : 0), height: 8)
                        .animation(.easeOut(duration: 1.0).delay(0.2), value: animated)
                }
            }
            .frame(height: 8)

            HStack {
                Label(progress >= 1 ? L("routine_all_done_today") : L("routine_keep_going"), systemImage: "sparkles")
                    .font(.custom("Tajawal-Medium", size: 12))
                    .foregroundColor(AuthColors.lilac)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.custom("Tajawal-Bold", size: 12))
                    .foregroundColor(AuthColors.lilac)
            }
        }
        .padding(22)
        .background(Color.white.opacity(0.04))
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .onAppear { withAnimation { animated = true } }
        .onChange(of: progress) { _ in
            animated = false
            withAnimation(.easeOut(duration: 0.8)) { animated = true }
        }
    }
}

// MARK: - Steps Section
struct RoutineStepsSection: View {
    let steps: [GlowFitAPI.RoutineStepData]
    let isDone: (String) -> Bool
    let onToggle: (String) -> Void
    let onSetReminder: (GlowFitAPI.RoutineStepData) -> Void
    let onAddStep: () -> Void
    let onDelete: (String) -> Void
    let onMoveUp: (String) -> Void
    let onMoveDown: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet").font(.system(size: 15, weight: .semibold)).foregroundColor(AuthColors.lilac)
                Text(L("routine_steps_label")).font(.custom("Tajawal-Bold", size: 16)).foregroundColor(.white)
                Spacer()
                Button(action: onAddStep) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                        Text(L("routine_add_step")).font(.custom("Tajawal-Bold", size: 12))
                    }
                    .foregroundColor(AuthColors.lilac)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(AuthColors.primaryPurple.opacity(0.15))
                    .cornerRadius(10)
                }
            }
            VStack(spacing: 10) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    RoutineStepCard(
                        step: step, done: isDone(step.id), onToggle: { onToggle(step.id) },
                        onReminderTap: { onSetReminder(step) },
                        onDelete: { onDelete(step.id) },
                        onMoveUp: { onMoveUp(step.id) },
                        onMoveDown: { onMoveDown(step.id) },
                        canMoveUp: index > 0,
                        canMoveDown: index < steps.count - 1
                    )
                }
            }
        }
    }
}

// MARK: - Step Card
struct RoutineStepCard: View {
    let step: GlowFitAPI.RoutineStepData
    let done: Bool
    let onToggle: () -> Void
    let onReminderTap: () -> Void
    let onDelete: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let canMoveUp: Bool
    let canMoveDown: Bool

    @State private var showDeleteConfirm = false

    private var subtitle: String {
        if let product = step.products, let name = product.name {
            return product.brand != nil ? "\(product.brand!) — \(name)" : name
        }
        return step.displayNote ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(AuthColors.primaryPurple.opacity(0.18))
                        .frame(width: 48, height: 48)
                    Text(step.icon ?? "✨").font(.system(size: 22))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(step.displayTitle ?? L("routine_step_default_name"))
                        .font(.custom("Tajawal-Bold", size: 15))
                        .foregroundColor(done ? Color.white.opacity(0.6) : .white)
                        .strikethrough(done, color: Color.white.opacity(0.4))
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.custom("Tajawal-Regular", size: 12))
                            .foregroundColor(Color.white.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                Spacer()

                // زر التذكير: وقت خاص (بالوقت)، مع الروتين، أو مسكّت
                Button(action: onReminderTap) {
                    let mode = RoutineReminderPrefs.mode(for: step)
                    VStack(spacing: 2) {
                        Image(systemName: mode == .none ? "bell.slash" : (mode == .custom ? "bell.fill" : "bell"))
                            .font(.system(size: 15))
                            .foregroundColor(mode == .custom ? AuthColors.lilac : Color.white.opacity(0.6))
                        if mode == .custom, let time = step.reminder_time, !time.isEmpty {
                            Text(RoutineTimeRange.displayString(hhmm: time))
                                .font(.custom("Tajawal-Bold", size: 12))
                                .foregroundColor(AuthColors.lilac)
                                .lineLimit(1).fixedSize()
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L("routine_step_reminder_title"))

                Button(action: onToggle) {
                    ZStack {
                        Circle().stroke(done ? Color.clear : Color.white.opacity(0.35), lineWidth: 2).frame(width: 26, height: 26)
                        if done {
                            Circle()
                                .fill(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 26, height: 26)
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
            }

            // شريط تحكم صغير: ترتيب لأعلى/أسفل + حذف
            HStack(spacing: 18) {
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up").font(.system(size: 12, weight: .bold))
                        .foregroundColor(canMoveUp ? .white.opacity(0.65) : .white.opacity(0.2))
                        .frame(width: 44, height: 32)
                }
                .disabled(!canMoveUp)

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        .foregroundColor(canMoveDown ? .white.opacity(0.65) : .white.opacity(0.2))
                        .frame(width: 44, height: 32)
                }
                .disabled(!canMoveDown)

                Spacer()

                Button(action: { showDeleteConfirm = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "trash").font(.system(size: 11))
                        Text(L("routine_delete")).font(.custom("Tajawal-Medium", size: 12))
                    }
                    .foregroundColor(AuthColors.danger.opacity(0.85))
                    .frame(minHeight: 32)
                }
            }
            .padding(.top, 6)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(done ? Color.white.opacity(0.02) : Color.white.opacity(0.04))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(done ? AuthColors.primaryPurple.opacity(0.2) : Color.white.opacity(0.06), lineWidth: 1))
        .alert(L("routine_delete_confirm_title"), isPresented: $showDeleteConfirm) {
            Button(L("routine_delete"), role: .destructive, action: onDelete)
            Button(L("cancel_button"), role: .cancel) {}
        } message: {
            Text(L("routine_delete_confirm_message"))
        }
    }
}

// MARK: - نطاق الوقت المنطقي حسب الفترة (صباحي/مسائي) + عرض واضح صباحاً/مساءً
enum RoutineTimeRange {
    static func range(isMorning: Bool) -> ClosedRange<Date> {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if isMorning {
            let start = cal.date(bySettingHour: 4, minute: 0, second: 0, of: today)!
            let end = cal.date(bySettingHour: 11, minute: 59, second: 0, of: today)!
            return start...end
        } else {
            let start = cal.date(bySettingHour: 16, minute: 0, second: 0, of: today)!
            let end = cal.date(bySettingHour: 23, minute: 59, second: 0, of: today)!
            return start...end
        }
    }

    static func defaultTime(isMorning: Bool) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return cal.date(bySettingHour: isMorning ? 7 : 20, minute: 0, second: 0, of: today)!
    }

    static func displayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = AppLanguage.locale
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    /// "20:30" → "8:30 م" / "8:30 PM"
    static func displayString(hhmm: String) -> String {
        guard let d = date(hhmm: hhmm) else { return hhmm }
        return displayString(d)
    }

    static func date(hhmm: String) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
    }

    static func hhmm(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

// MARK: - Tips Card
struct RoutineTipsCard: View {
    let segment: RoutineSegment
    var tipText: String {
        segment == .morning ? L("routine_tip_morning") : L("routine_tip_evening")
    }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [AuthColors.primaryPurple.opacity(0.2), AuthColors.primaryPink.opacity(0.2)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 42, height: 42)
                Image(systemName: "lightbulb.fill").font(.system(size: 18)).foregroundColor(AuthColors.warning)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("routine_tip_of_day"))
                    .font(.custom("Tajawal-Bold", size: 14))
                    .foregroundColor(.white)
                Text(tipText)
                    .font(.custom("Tajawal-Regular", size: 13))
                    .foregroundColor(Color.white.opacity(0.65))
                    .lineSpacing(4)
            }
        }
        .padding(18)
        .background(LinearGradient(colors: [Color.blue.opacity(0.08), AuthColors.primaryPurple.opacity(0.08)],
                                   startPoint: .leading, endPoint: .trailing))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AuthColors.primaryPurple.opacity(0.15), lineWidth: 1))
    }
}
