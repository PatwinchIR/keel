import SwiftUI
import SwiftData

// MARK: - Keyboard dismissal helper

private extension View {
    /// Tap-to-dismiss for the keyboard. Apply to background fills (not interactive
    /// children) so it doesn't swallow taps on buttons/text fields.
    func endEditingOnTap() -> some View {
        self.onTapGesture {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil, from: nil, for: nil
            )
        }
    }
}

// MARK: - ProgramBuilderView (root)

struct ProgramBuilderView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let editingProgram: Program?

    @State private var draft = ProgramDraft()
    @State private var showValidationAlert = false
    @State private var weekToCopy: WeekDraft?
    @State private var displayMode: BuilderDisplayMode = .compact
    @State private var editingExercise: ExerciseDraft?
    @State private var workoutToCopy: WorkoutCopyContext?

    init(editingProgram: Program? = nil) {
        self.editingProgram = editingProgram
        if let editingProgram {
            let initial = ProgramDraft(blueprint: editingProgram.toBlueprint())
            initial.unit = editingProgram.unit
            initial.loadableIncrement = editingProgram.unit == .kg ? 2.5 : 5.0
            initial.oneRepMaxes = editingProgram.lockedOneRepMaxes
            _draft = State(initialValue: initial)
        }
    }

    private var isEditing: Bool { editingProgram != nil }

    enum BuilderDisplayMode: String, CaseIterable {
        case compact = "Weeks"
        case expanded = "All"
    }

    /// Sheet payload — needs both the workout and the source week (so the
    /// picker can exclude it from the target list).
    struct WorkoutCopyContext: Identifiable {
        let id = UUID()
        let workout: WorkoutDraft
        let sourceWeek: WeekDraft
    }

    var body: some View {
        NavigationStack {
            ZStack {
                K.Colors.background.ignoresSafeArea()
                    .endEditingOnTap()

                ScrollView {
                    VStack(alignment: .leading, spacing: K.Spacing.xl) {
                        programCard
                        scheduleCard
                        loadsCard
                        oneRepMaxesCard

                        viewModeToggle

                        switch displayMode {
                        case .compact: weeksSection
                        case .expanded: expandedSection
                        }

                        saveButton

                        Spacer(minLength: 80)
                    }
                    .padding(K.Spacing.lg)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(isEditing ? "Edit Program" : "New Program")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(K.Colors.secondary)
                }
            }
            .toolbarBackground(K.Colors.surface, for: .navigationBar)
            .task {
                // Pre-fill from any 1RMs already recorded in the app, so the user
                // doesn't have to re-enter them in the builder.
                let service = ProgramService(modelContext: modelContext)
                let existing = service.currentOneRepMaxes()
                for (lift, weight) in existing where (draft.oneRepMaxes[lift] ?? 0) <= 0 {
                    draft.oneRepMaxes[lift] = weight
                }
            }
            .alert("Can't save yet", isPresented: $showValidationAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(draft.validationErrors.joined(separator: "\n"))
            }
            .sheet(item: $weekToCopy) { week in
                WeekRangePickerSheet(
                    title: "Copy Week \(week.weekNumber)",
                    totalWeeks: draft.totalWeeks,
                    excludeWeek: week.weekNumber
                ) { targets in
                    copyWeek(week, to: targets)
                }
            }
            .sheet(item: $workoutToCopy) { ctx in
                WeekRangePickerSheet(
                    title: "Copy \(ctx.workout.name.isEmpty ? "workout" : ctx.workout.name)",
                    totalWeeks: draft.totalWeeks,
                    excludeWeek: ctx.sourceWeek.weekNumber
                ) { targets in
                    copyWorkout(ctx.workout, to: targets)
                }
            }
            .sheet(item: $editingExercise) { exercise in
                ExerciseEditorView(
                    exercise: exercise,
                    draft: draft,
                    onDelete: { deleteExercise(exercise) }
                )
            }
        }
    }

    // MARK: Settings cards

    @ViewBuilder
    private var programCard: some View {
        sectionCard(title: "PROGRAM") {
            labeledField("Name") {
                styledTextField(placeholder: "My Program", text: $draft.name)
            }
        }
    }

    @ViewBuilder
    private var scheduleCard: some View {
        sectionCard(title: "SCHEDULE") {
            labeledField("Total Weeks") {
                HStack(spacing: K.Spacing.sm) {
                    styledIntField(value: Binding(
                        get: { draft.totalWeeks },
                        set: { newValue in
                            draft.totalWeeks = max(1, min(52, newValue))
                            draft.regenerateStructure()
                        }
                    ), placeholder: "10", width: 88)
                    Text("weeks")
                        .font(.keelCaption)
                        .foregroundStyle(K.Colors.secondary)
                    Spacer()
                }
            }

            labeledField("Training Days") {
                HStack(spacing: K.Spacing.xs) {
                    ForEach(TrainingDay.allCases, id: \.rawValue) { day in
                        trainingDayButton(day)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var loadsCard: some View {
        sectionCard(title: "LOADS") {
            labeledField("Unit") {
                Picker("", selection: $draft.unit) {
                    ForEach(WeightUnit.allCases, id: \.self) { u in
                        Text(u.label.uppercased()).tag(u)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: draft.unit) { _, newUnit in
                    if draft.loadableIncrement == 5.0 && newUnit == .kg {
                        draft.loadableIncrement = 2.5
                    } else if draft.loadableIncrement == 2.5 && newUnit == .lbs {
                        draft.loadableIncrement = 5.0
                    }
                }
            }

            labeledField("Smallest Plate Jump") {
                HStack(spacing: K.Spacing.sm) {
                    styledDoubleField(value: $draft.loadableIncrement, placeholder: "5", width: 88)
                    Text(draft.unit.label)
                        .font(.keelCaption)
                        .foregroundStyle(K.Colors.secondary)
                    Spacer()
                }
            }
        }
    }

    // MARK: View-mode toggle + weeks

    @ViewBuilder
    private var viewModeToggle: some View {
        VStack(alignment: .leading, spacing: K.Spacing.sm) {
            Text("WORKOUTS")
                .sectionHeader()

            Picker("View", selection: $displayMode) {
                ForEach(BuilderDisplayMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private var weeksSection: some View {
        VStack(alignment: .leading, spacing: K.Spacing.sm) {
            ForEach(draft.weeks) { week in
                NavigationLink {
                    WeekEditorView(week: week, draft: draft)
                } label: {
                    weekRow(week)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        weekToCopy = week
                    } label: {
                        Label("Copy week to…", systemImage: "doc.on.doc")
                    }
                }
            }

            Text("Long-press a week to copy it to other weeks.")
                .font(.caption2)
                .foregroundStyle(K.Colors.tertiary)
                .padding(.top, K.Spacing.xs)
        }
    }

    private func weekRow(_ week: WeekDraft) -> some View {
        let totalExercises = week.workouts.flatMap(\.exercises).count

        return HStack(spacing: K.Spacing.sm) {
            Text("Week \(week.weekNumber)")
                .font(.keelHeadline)
                .foregroundStyle(K.Colors.primary)

            if week.isDeload {
                deloadBadge
            }

            Spacer()

            Text("\(week.workouts.count) day\(week.workouts.count == 1 ? "" : "s") · \(totalExercises) ex")
                .font(.keelCaption)
                .foregroundStyle(K.Colors.tertiary)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(K.Colors.tertiary)
        }
        .padding(K.Spacing.lg)
        .background(K.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }

    // MARK: Expanded section (all weeks/workouts/exercises in one scroll)

    @ViewBuilder
    private var expandedSection: some View {
        VStack(alignment: .leading, spacing: K.Spacing.md) {
            ForEach(draft.weeks) { week in
                expandedWeekBlock(week)
            }

            Text("Tap an exercise to edit. Use the ⋯ menu on a week or workout to copy.")
                .font(.caption2)
                .foregroundStyle(K.Colors.tertiary)
                .padding(.top, K.Spacing.xs)
        }
    }

    @ViewBuilder
    private func expandedWeekBlock(_ week: WeekDraft) -> some View {
        VStack(alignment: .leading, spacing: K.Spacing.md) {
            HStack(spacing: K.Spacing.sm) {
                Text("WEEK \(week.weekNumber)")
                    .sectionHeader()

                if week.isDeload {
                    deloadBadge
                }

                Spacer()

                Menu {
                    Toggle(isOn: Binding(
                        get: { week.isDeload },
                        set: { week.isDeload = $0 }
                    )) {
                        Label("Deload Week", systemImage: "moon.zzz")
                    }
                    Button {
                        weekToCopy = week
                    } label: {
                        Label("Copy week to…", systemImage: "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(K.Colors.tertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
            }

            VStack(spacing: K.Spacing.sm) {
                ForEach(week.workouts) { workout in
                    expandedWorkoutBlock(workout, in: week)
                }
            }
        }
        .padding(K.Spacing.lg)
        .background(K.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }

    @ViewBuilder
    private func expandedWorkoutBlock(_ workout: WorkoutDraft, in week: WeekDraft) -> some View {
        let dayLabel: String = workout.dayIndex < draft.trainingDays.count
            ? draft.trainingDays[workout.dayIndex].shortName.uppercased()
            : "D\(workout.dayIndex + 1)"

        VStack(alignment: .leading, spacing: K.Spacing.sm) {
            HStack(spacing: K.Spacing.sm) {
                Text(dayLabel)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(K.Colors.secondary)
                    .frame(width: 32, alignment: .leading)

                Text(workout.name.isEmpty ? "Day \(workout.dayIndex + 1)" : workout.name)
                    .font(.keelHeadline)
                    .foregroundStyle(K.Colors.primary)

                Spacer()

                Menu {
                    Button {
                        workoutToCopy = WorkoutCopyContext(workout: workout, sourceWeek: week)
                    } label: {
                        Label("Copy workout to…", systemImage: "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(K.Colors.tertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
            }

            if workout.exercises.isEmpty {
                Text("No exercises yet")
                    .font(.keelCaption)
                    .foregroundStyle(K.Colors.tertiary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 4) {
                    ForEach(workout.exercises) { exercise in
                        Button {
                            editingExercise = exercise
                        } label: {
                            compactExerciseRow(exercise)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                let new = ExerciseDraft()
                workout.exercises.append(new)
                editingExercise = new
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus.circle")
                    Text("Add exercise")
                }
                .font(.keelCaption)
                .foregroundStyle(K.Colors.accent)
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(K.Spacing.md)
        .background(K.Colors.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }

    private func compactExerciseRow(_ exercise: ExerciseDraft) -> some View {
        HStack(spacing: K.Spacing.sm) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: K.Spacing.xs) {
                    if let tag = exercise.tag {
                        Text(tag.prefix)
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .foregroundStyle(tag.color)
                    }
                    Text(exercise.displayName)
                        .font(.keelBody)
                        .foregroundStyle(K.Colors.primary)
                }
                Text(exerciseSubtitle(exercise))
                    .font(.keelCaption)
                    .foregroundStyle(K.Colors.tertiary)
            }
            Spacer()
            Image(systemName: "pencil")
                .font(.caption2)
                .foregroundStyle(K.Colors.tertiary)
        }
        .padding(.horizontal, K.Spacing.sm)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func exerciseSubtitle(_ exercise: ExerciseDraft) -> String {
        var parts: [String] = []
        if exercise.workingSets > 0 {
            parts.append("\(exercise.workingSets)×\(exercise.targetReps)")
        }
        switch exercise.loadType {
        case .percentage:
            if let pct = exercise.percentage, let lift = exercise.percentageOf {
                parts.append("\(Int(pct * 100))% \(lift.shortName)")
            } else {
                parts.append("% (set up)")
            }
        case .rpe:
            if let rpe = exercise.rpeTarget, !rpe.isEmpty {
                parts.append(rpe)
            }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Save

    @ViewBuilder
    private var saveButton: some View {
        Button {
            if draft.validationErrors.isEmpty {
                finalizeProgram()
            } else {
                showValidationAlert = true
            }
        } label: {
            Text(isEditing ? "SAVE CHANGES" : "CREATE PROGRAM")
                .font(.keelHeadline)
                .foregroundStyle(K.Colors.background)
                .frame(maxWidth: .infinity)
                .padding(.vertical, K.Spacing.lg)
                .background(K.Colors.accent)
                .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
        }
        .padding(.top, K.Spacing.lg)
    }

    // MARK: Section helpers

    @ViewBuilder
    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: K.Spacing.md) {
            Text(title)
                .sectionHeader()

            VStack(alignment: .leading, spacing: K.Spacing.lg) {
                content()
            }
            .padding(K.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(K.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
        }
    }

    @ViewBuilder
    private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: K.Spacing.xs) {
            Text(label.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(K.Colors.secondary)
                .tracking(1)
            content()
        }
    }

    @ViewBuilder
    private func styledTextField(placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.keelBody)
            .foregroundStyle(K.Colors.primary)
            .padding(.horizontal, K.Spacing.md)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(K.Colors.background)
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
            .overlay(
                RoundedRectangle(cornerRadius: K.Radius.sharp)
                    .stroke(K.Colors.surfaceBorder, lineWidth: 1)
            )
    }

    @ViewBuilder
    private func styledIntField(value: Binding<Int>, placeholder: String, width: CGFloat) -> some View {
        TextField(placeholder, value: value, format: .number)
            .keyboardType(.numberPad)
            .font(.keelMono)
            .foregroundStyle(K.Colors.primary)
            .multilineTextAlignment(.center)
            .padding(.vertical, 12)
            .frame(width: width)
            .background(K.Colors.background)
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
            .overlay(
                RoundedRectangle(cornerRadius: K.Radius.sharp)
                    .stroke(K.Colors.surfaceBorder, lineWidth: 1)
            )
    }

    @ViewBuilder
    private func styledDoubleField(value: Binding<Double>, placeholder: String, width: CGFloat) -> some View {
        TextField(placeholder, value: value, format: .number)
            .keyboardType(.decimalPad)
            .font(.keelMono)
            .foregroundStyle(K.Colors.primary)
            .multilineTextAlignment(.center)
            .padding(.vertical, 12)
            .frame(width: width)
            .background(K.Colors.background)
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
            .overlay(
                RoundedRectangle(cornerRadius: K.Radius.sharp)
                    .stroke(K.Colors.surfaceBorder, lineWidth: 1)
            )
    }

    private func trainingDayButton(_ day: TrainingDay) -> some View {
        let selected = draft.trainingDays.contains(day)
        return Button {
            toggleTrainingDay(day)
        } label: {
            Text(day.shortName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(selected ? K.Colors.background : K.Colors.secondary)
                .frame(width: 38, height: 38)
                .background(selected ? K.Colors.accent : K.Colors.background)
                .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
                .overlay(
                    RoundedRectangle(cornerRadius: K.Radius.sharp)
                        .stroke(selected ? K.Colors.accent : K.Colors.surfaceBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var deloadBadge: some View {
        Text("DELOAD")
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(K.Colors.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(K.Colors.accent.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }

    // MARK: Mutations

    private func toggleTrainingDay(_ day: TrainingDay) {
        if draft.trainingDays.contains(day) {
            draft.trainingDays.removeAll { $0 == day }
        } else {
            draft.trainingDays.append(day)
            draft.trainingDays.sort()
        }
        draft.regenerateStructure()
    }

    private func copyWeek(_ source: WeekDraft, to targetWeeks: Set<Int>) {
        for w in targetWeeks {
            if let target = draft.weeks.first(where: { $0.weekNumber == w }) {
                target.replaceContents(from: source)
            }
        }
    }

    private func copyWorkout(_ source: WorkoutDraft, to targetWeeks: Set<Int>) {
        for w in targetWeeks {
            guard let target = draft.weeks.first(where: { $0.weekNumber == w }) else { continue }
            if let dest = target.workouts.first(where: { $0.dayIndex == source.dayIndex }) {
                dest.replaceContents(from: source)
            }
        }
    }

    private func deleteExercise(_ exercise: ExerciseDraft) {
        for week in draft.weeks {
            for workout in week.workouts {
                workout.exercises.removeAll { $0.id == exercise.id }
            }
        }
        editingExercise = nil
    }

    private func finalizeProgram() {
        let service = ProgramService(modelContext: modelContext)
        for (lift, weight) in draft.oneRepMaxes where weight > 0 {
            service.saveOneRepMax(lift: lift, weight: weight, cycleNumber: editingProgram?.currentCycleNumber ?? 1)
        }
        if let editingProgram {
            service.updateProgramFromBlueprint(editingProgram, blueprint: draft.toBlueprint(), oneRepMaxes: draft.oneRepMaxes)
        } else {
            _ = service.createProgramFromBlueprint(draft.toBlueprint(), oneRepMaxes: draft.oneRepMaxes)
        }
        dismiss()
    }

    // MARK: 1RMs card

    @ViewBuilder
    private var oneRepMaxesCard: some View {
        let referenced = Array(draft.referencedLifts).sorted { $0.rawValue < $1.rawValue }
        if !referenced.isEmpty {
            VStack(alignment: .leading, spacing: K.Spacing.md) {
                Text("1RMS")
                    .sectionHeader()

                VStack(spacing: K.Spacing.md) {
                    ForEach(referenced) { lift in
                        HStack(spacing: K.Spacing.sm) {
                            Text(lift.displayName)
                                .font(.keelBody)
                                .foregroundStyle(K.Colors.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            styledDoubleField(value: Binding(
                                get: { draft.oneRepMaxes[lift] ?? 0 },
                                set: { draft.oneRepMaxes[lift] = $0 }
                            ), placeholder: "0", width: 88)
                            Text(draft.unit.label)
                                .font(.keelCaption)
                                .foregroundStyle(K.Colors.secondary)
                                .frame(width: 28, alignment: .leading)
                        }
                    }

                    Text("Used to compute working weights for % exercises. Editable in each exercise too.")
                        .font(.caption2)
                        .foregroundStyle(K.Colors.tertiary)
                        .padding(.top, K.Spacing.xs)
                }
                .padding(K.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(K.Colors.surface)
                .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
            }
        }
    }
}

// MARK: - WeekEditorView

private struct WeekEditorView: View {
    @Bindable var week: WeekDraft
    let draft: ProgramDraft
    @State private var workoutToCopy: WorkoutDraft?

    private var trainingDays: [TrainingDay] { draft.trainingDays }

    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()
                .endEditingOnTap()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.xl) {
                    // Week-level options
                    VStack(spacing: 1) {
                        Toggle(isOn: $week.isDeload) {
                            Text("Deload Week")
                                .font(.keelBody)
                                .foregroundStyle(K.Colors.primary)
                        }
                        .tint(K.Colors.accent)
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.md)
                        .background(K.Colors.surface)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))

                    // Workouts
                    VStack(alignment: .leading, spacing: K.Spacing.sm) {
                        Text("WORKOUTS")
                            .sectionHeader()

                        ForEach(week.workouts) { workout in
                            NavigationLink {
                                WorkoutEditorView(workout: workout, draft: draft)
                            } label: {
                                workoutRow(workout)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    workoutToCopy = workout
                                } label: {
                                    Label("Copy workout to…", systemImage: "doc.on.doc")
                                }
                            }
                        }
                    }

                    Text("Long-press a workout to copy it to other weeks.")
                        .font(.caption2)
                        .foregroundStyle(K.Colors.tertiary)

                    Spacer(minLength: 80)
                }
                .padding(K.Spacing.lg)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Week \(week.weekNumber)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $workoutToCopy) { workout in
            WeekRangePickerSheet(
                title: "Copy \(workout.name.isEmpty ? "workout" : workout.name)",
                totalWeeks: draft.totalWeeks,
                excludeWeek: week.weekNumber
            ) { targets in
                copyWorkout(workout, to: targets)
            }
        }
    }

    private func copyWorkout(_ source: WorkoutDraft, to targetWeeks: Set<Int>) {
        for w in targetWeeks {
            guard let target = draft.weeks.first(where: { $0.weekNumber == w }) else { continue }
            if let dest = target.workouts.first(where: { $0.dayIndex == source.dayIndex }) {
                dest.replaceContents(from: source)
            }
        }
    }

    private func workoutRow(_ workout: WorkoutDraft) -> some View {
        let dayLabel: String = {
            if workout.dayIndex < trainingDays.count {
                return trainingDays[workout.dayIndex].shortName.uppercased()
            }
            return "D\(workout.dayIndex + 1)"
        }()

        return HStack(spacing: K.Spacing.md) {
            Text(dayLabel)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(K.Colors.secondary)
                .frame(width: 36, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(workout.name.isEmpty ? "Day \(workout.dayIndex + 1)" : workout.name)
                    .font(.keelHeadline)
                    .foregroundStyle(K.Colors.primary)
                Text("\(workout.exercises.count) exercise\(workout.exercises.count == 1 ? "" : "s")")
                    .font(.keelCaption)
                    .foregroundStyle(K.Colors.tertiary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(K.Colors.tertiary)
        }
        .padding(K.Spacing.lg)
        .background(K.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }
}

// MARK: - WeekRangePickerSheet

/// Shared sheet for picking target weeks to copy a workout or week into.
/// `excludeWeek` is the source — it's hidden from the picker.
private struct WeekRangePickerSheet: View {
    let title: String
    let totalWeeks: Int
    let excludeWeek: Int
    let onApply: (Set<Int>) -> Void

    @State private var selection: Set<Int> = []
    @Environment(\.dismiss) private var dismiss

    private var targetWeeks: [Int] {
        (1...totalWeeks).filter { $0 != excludeWeek }
    }

    private let columns = [GridItem(.adaptive(minimum: 80), spacing: K.Spacing.sm)]

    var body: some View {
        NavigationStack {
            ZStack {
                K.Colors.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: K.Spacing.lg) {
                        HStack {
                            Button("Select all") { selection = Set(targetWeeks) }
                                .font(.keelCaption)
                                .foregroundStyle(K.Colors.accent)
                            Spacer()
                            Button("Clear") { selection.removeAll() }
                                .font(.keelCaption)
                                .foregroundStyle(K.Colors.secondary)
                        }

                        LazyVGrid(columns: columns, spacing: K.Spacing.sm) {
                            ForEach(targetWeeks, id: \.self) { week in
                                weekChip(week)
                            }
                        }

                        Text("Overwrites the workout/week at each selected target.")
                            .font(.caption2)
                            .foregroundStyle(K.Colors.tertiary)
                    }
                    .padding(K.Spacing.lg)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(K.Colors.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selection.isEmpty ? "Copy" : "Copy (\(selection.count))") {
                        onApply(selection)
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                    .foregroundStyle(selection.isEmpty ? K.Colors.tertiary : K.Colors.accent)
                }
            }
            .toolbarBackground(K.Colors.surface, for: .navigationBar)
        }
    }

    private func weekChip(_ week: Int) -> some View {
        let isSelected = selection.contains(week)
        return Button {
            if isSelected { selection.remove(week) } else { selection.insert(week) }
        } label: {
            Text("Week \(week)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isSelected ? K.Colors.background : K.Colors.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, K.Spacing.md)
                .background(isSelected ? K.Colors.accent : K.Colors.surface)
                .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - WorkoutEditorView

private struct WorkoutEditorView: View {
    @Bindable var workout: WorkoutDraft
    let draft: ProgramDraft
    @State private var editingExercise: ExerciseDraft?

    private var trainingDays: [TrainingDay] { draft.trainingDays }

    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()
                .endEditingOnTap()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.xl) {
                    // Workout name
                    VStack(spacing: 1) {
                        HStack {
                            Text("Name")
                                .font(.keelCaption)
                                .foregroundStyle(K.Colors.secondary)
                            Spacer()
                            TextField("Workout name", text: $workout.name)
                                .font(.keelBody)
                                .foregroundStyle(K.Colors.primary)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.md)
                        .background(K.Colors.surface)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))

                    // Exercises
                    VStack(alignment: .leading, spacing: K.Spacing.sm) {
                        Text("EXERCISES")
                            .sectionHeader()

                        ForEach(workout.exercises) { exercise in
                            Button {
                                editingExercise = exercise
                            } label: {
                                exerciseRow(exercise)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            let new = ExerciseDraft()
                            workout.exercises.append(new)
                            editingExercise = new
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill")
                                Text("ADD EXERCISE")
                            }
                            .font(.keelHeadline)
                            .foregroundStyle(K.Colors.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, K.Spacing.lg)
                            .overlay(
                                RoundedRectangle(cornerRadius: K.Radius.sharp)
                                    .stroke(K.Colors.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4]))
                            )
                        }
                    }

                    Spacer(minLength: 80)
                }
                .padding(K.Spacing.lg)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(workout.name.isEmpty ? "Workout" : workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingExercise) { exercise in
            ExerciseEditorView(
                exercise: exercise,
                draft: draft,
                onDelete: {
                    workout.exercises.removeAll { $0.id == exercise.id }
                    editingExercise = nil
                }
            )
        }
    }

    private func exerciseRow(_ exercise: ExerciseDraft) -> some View {
        HStack(spacing: K.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: K.Spacing.xs) {
                    if let tag = exercise.tag {
                        Text(tag.prefix)
                            .font(.system(size: 9, weight: .heavy, design: .monospaced))
                            .foregroundStyle(tag.color)
                    }
                    Text(exercise.displayName)
                        .font(.keelHeadline)
                        .foregroundStyle(K.Colors.primary)
                }
                Text(exerciseSubtitle(exercise))
                    .font(.keelCaption)
                    .foregroundStyle(K.Colors.tertiary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(K.Colors.tertiary)
        }
        .padding(K.Spacing.lg)
        .background(K.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }

    private func exerciseSubtitle(_ exercise: ExerciseDraft) -> String {
        var parts: [String] = []
        if exercise.workingSets > 0 {
            parts.append("\(exercise.workingSets)×\(exercise.targetReps)")
        }
        switch exercise.loadType {
        case .percentage:
            if let pct = exercise.percentage, let lift = exercise.percentageOf {
                parts.append("\(Int(pct * 100))% \(lift.shortName)")
            } else {
                parts.append("% (set up)")
            }
        case .rpe:
            if let rpe = exercise.rpeTarget, !rpe.isEmpty {
                parts.append(rpe)
            }
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - ExerciseEditorView

private struct ExerciseEditorView: View {
    @Bindable var exercise: ExerciseDraft
    let draft: ProgramDraft
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var showCatalogPicker = false
    @State private var showDeleteConfirm = false
    @FocusState private var isInputFocused: Bool

    /// Live preview of the working weight (`1RM × % rounded to loadable increment`).
    /// Mirrors the math `ProgramService.createSetLogs` will use at create time.
    private var computedWorkingWeight: Double? {
        guard exercise.loadType == .percentage,
              let pct = exercise.percentage, pct > 0,
              let lift = exercise.percentageOf,
              let orm = draft.oneRepMaxes[lift], orm > 0 else { return nil }
        let inc = draft.loadableIncrement > 0 ? draft.loadableIncrement : 5.0
        return (orm * pct / inc).rounded() * inc
    }

    private func weightLabel(_ w: Double) -> String {
        w == w.rounded() ? "\(Int(w))" : String(format: "%.1f", w)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                K.Colors.background.ignoresSafeArea()
                    .endEditingOnTap()

                Form {
                    Section("Name") {
                        HStack {
                            TextField("Exercise name", text: $exercise.name)
                                .focused($isInputFocused)
                            Button {
                                showCatalogPicker = true
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(K.Colors.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Section("Tag") {
                        Picker("Tag", selection: Binding(
                            get: { exercise.tag },
                            set: { exercise.tag = $0 }
                        )) {
                            Text("None").tag(ExerciseTag?.none)
                            Text("Topset").tag(ExerciseTag?.some(.topset))
                            Text("Backoff").tag(ExerciseTag?.some(.backoff))
                        }
                        .pickerStyle(.segmented)
                    }

                    Section("Sets & Reps") {
                        Stepper("Warmup sets: \(exercise.warmupSets)", value: $exercise.warmupSets, in: 0...10)
                        Stepper("Working sets: \(exercise.workingSets)", value: $exercise.workingSets, in: 1...20)
                        HStack {
                            Text("Target reps")
                            Spacer()
                            TextField("8", text: $exercise.targetReps)
                                .multilineTextAlignment(.trailing)
                                .focused($isInputFocused)
                                .frame(width: 80)
                        }
                        Text("Formats: 8 · 3-5 · 15/15 · 10+2 · AMRAP · RPE only")
                            .font(.caption2)
                            .foregroundStyle(K.Colors.tertiary)
                    }

                    Section("Load") {
                        Picker("Load type", selection: $exercise.loadType) {
                            Text("Percentage").tag(LoadType.percentage)
                            Text("RPE").tag(LoadType.rpe)
                        }
                        .pickerStyle(.segmented)

                        if exercise.loadType == .percentage {
                            HStack {
                                Text("Percentage")
                                Spacer()
                                TextField("0.75", value: $exercise.percentage, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .focused($isInputFocused)
                                    .frame(width: 80)
                            }
                            Text("Enter as decimal (e.g. 0.75 = 75%)")
                                .font(.caption2)
                                .foregroundStyle(K.Colors.tertiary)

                            Picker("Percentage of", selection: Binding(
                                get: { exercise.percentageOf },
                                set: { exercise.percentageOf = $0 }
                            )) {
                                Text("Select lift").tag(CompoundLift?.none)
                                ForEach(CompoundLift.allCases) { lift in
                                    Text(lift.displayName).tag(CompoundLift?.some(lift))
                                }
                            }

                            if let lift = exercise.percentageOf {
                                HStack {
                                    Text("\(lift.shortName) 1RM")
                                    Spacer()
                                    TextField("0", value: Binding(
                                        get: { draft.oneRepMaxes[lift] ?? 0 },
                                        set: { draft.oneRepMaxes[lift] = $0 }
                                    ), format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .focused($isInputFocused)
                                    .frame(width: 80)
                                    Text(draft.unit.label)
                                        .font(.caption)
                                        .foregroundStyle(K.Colors.tertiary)
                                }

                                if let computed = computedWorkingWeight {
                                    HStack {
                                        Text("Working weight")
                                            .foregroundStyle(K.Colors.secondary)
                                        Spacer()
                                        Text("\(weightLabel(computed)) \(draft.unit.label)")
                                            .font(.system(.body, design: .monospaced, weight: .semibold))
                                            .foregroundStyle(K.Colors.accent)
                                    }
                                }
                            }
                        } else {
                            HStack {
                                Text("RPE target")
                                Spacer()
                                TextField("RPE8", text: Binding(
                                    get: { exercise.rpeTarget ?? "" },
                                    set: { exercise.rpeTarget = $0.isEmpty ? nil : $0 }
                                ))
                                .multilineTextAlignment(.trailing)
                                .focused($isInputFocused)
                                .frame(width: 80)
                            }
                        }
                    }

                    Section("Rest") {
                        HStack {
                            Text("Rest period")
                            Spacer()
                            TextField("2-3 min", text: $exercise.restPeriod)
                                .multilineTextAlignment(.trailing)
                                .focused($isInputFocused)
                                .frame(width: 100)
                        }
                    }

                    Section("Equipment") {
                        Toggle("Barbell", isOn: $exercise.isBarbell)
                        Toggle("Dumbbell", isOn: $exercise.isDumbbell)
                        Toggle("Bodyweight", isOn: $exercise.isBodyweight)
                    }

                    Section("Muscle Groups") {
                        ForEach(MuscleGroup.allCases) { group in
                            Toggle(group.displayName, isOn: Binding(
                                get: { exercise.muscleGroups.contains(group) },
                                set: { isOn in
                                    if isOn {
                                        if !exercise.muscleGroups.contains(group) {
                                            exercise.muscleGroups.append(group)
                                        }
                                    } else {
                                        exercise.muscleGroups.removeAll { $0 == group }
                                    }
                                }
                            ))
                        }
                    }

                    Section("Notes") {
                        TextField("Optional cues", text: $exercise.notes, axis: .vertical)
                            .lineLimit(3...6)
                            .focused($isInputFocused)
                    }

                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Image(systemName: "trash")
                                Text("Delete Exercise")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(exercise.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(K.Colors.accent)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isInputFocused = false }
                        .foregroundStyle(K.Colors.accent)
                }
            }
            .sheet(isPresented: $showCatalogPicker) {
                CatalogPickerSheet { definition in
                    exercise.apply(definition: definition)
                    showCatalogPicker = false
                }
            }
            .alert("Delete this exercise?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) { onDelete() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

// MARK: - CatalogPickerSheet

private struct CatalogPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<ExerciseDefinition> { !$0.isArchived },
           sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    let onPick: (ExerciseDefinition) -> Void

    @State private var searchText: String = ""

    private var filtered: [ExerciseDefinition] {
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return definitions }
        return definitions.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { def in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(def.name)
                            .font(.keelBody)
                            .foregroundStyle(K.Colors.primary)
                        HStack(spacing: K.Spacing.xs) {
                            if def.isBarbell { equipBadge("Barbell") }
                            if def.isDumbbell { equipBadge("Dumbbell") }
                            if def.isBodyweight { equipBadge("Bodyweight") }
                            Text(def.muscleGroups.map(\.shortName).joined(separator: ", "))
                                .font(.keelCaption)
                                .foregroundStyle(K.Colors.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { onPick(def) }
                }
            }
            .searchable(text: $searchText, prompt: "Search exercises")
            .navigationTitle("Pick Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func equipBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(K.Colors.secondary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(K.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
    }
}


