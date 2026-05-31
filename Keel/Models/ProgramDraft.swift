import Foundation
import Observation

// MARK: - ProgramDraft (non-persisted, mutable authoring layer)

/// Editable mirror of `TemplateBlueprint`. The builder mutates this; only
/// `toBlueprint()` + `ProgramService.createProgramFromBlueprint(_:)` reaches the
/// persistent store. Round-trips via `init(blueprint:)`.
@Observable
final class ProgramDraft: Identifiable {
    let id = UUID()
    var name: String = ""
    var unit: WeightUnit = .lbs
    var totalWeeks: Int = 4
    var trainingDays: [TrainingDay] = [.monday, .wednesday, .friday]
    /// Smallest plate jump; defaults unit-aware (5 lb / 2.5 kg).
    var loadableIncrement: Double = 5.0
    var blocks: [BlockDraft] = []
    var weeks: [WeekDraft] = []
    var oneRepMaxes: [CompoundLift: Double] = [:]

    init() {
        regenerateStructure()
    }

    init(blueprint: TemplateBlueprint) {
        self.name = blueprint.name
        self.totalWeeks = blueprint.totalWeeks
        self.trainingDays = blueprint.defaultTrainingDays
        self.blocks = blueprint.blocks.map { BlockDraft(blueprint: $0) }
        self.weeks = blueprint.weeks.map { WeekDraft(blueprint: $0) }
    }

    /// Resizes the weeks/workouts skeleton to match `totalWeeks` and
    /// `trainingDays.count`. Preserves existing entries by `weekNumber`/`dayIndex`.
    /// Call after `totalWeeks` or `trainingDays` changes.
    func regenerateStructure() {
        var newWeeks: [WeekDraft] = []
        for w in 1...max(1, totalWeeks) {
            let existing = weeks.first { $0.weekNumber == w } ?? WeekDraft(weekNumber: w)
            existing.resizeWorkouts(to: trainingDays.count)
            newWeeks.append(existing)
        }
        self.weeks = newWeeks

        if blocks.isEmpty {
            blocks = [BlockDraft(name: "Block 1", weekStart: 1, weekEnd: totalWeeks)]
        } else {
            // Clamp blocks to the new totalWeeks bound
            for block in blocks {
                block.weekStart = min(max(1, block.weekStart), totalWeeks)
                block.weekEnd = min(max(block.weekStart, block.weekEnd), totalWeeks)
            }
        }
    }

    func toBlueprint() -> TemplateBlueprint {
        TemplateBlueprint(
            name: name,
            description: nil,
            totalWeeks: totalWeeks,
            defaultTrainingDays: trainingDays,
            blocks: blocks.map { $0.toBlueprint() },
            weeks: weeks.map { $0.toBlueprint() }
        )
    }

    /// Lifts whose 1RM is needed because at least one exercise references it via `.percentage`.
    var referencedLifts: Set<CompoundLift> {
        var result: Set<CompoundLift> = []
        for week in weeks {
            for workout in week.workouts {
                for exercise in workout.exercises {
                    if exercise.loadType == .percentage, let lift = exercise.percentageOf {
                        result.insert(lift)
                    }
                }
            }
        }
        return result
    }

    /// Inline blocking checks. Pure validation engine lands later; this is the MVP gate.
    var validationErrors: [String] {
        var errors: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Program name is required.")
        }
        let totalExercises = weeks.flatMap(\.workouts).flatMap(\.exercises).count
        if totalExercises == 0 {
            errors.append("Add at least one exercise.")
        }
        for lift in referencedLifts where (oneRepMaxes[lift] ?? 0) <= 0 {
            errors.append("Enter your \(lift.displayName) 1RM.")
        }
        for week in weeks {
            for workout in week.workouts {
                for exercise in workout.exercises {
                    if exercise.loadType == .percentage {
                        if exercise.percentage == nil || (exercise.percentage ?? 0) <= 0 {
                            errors.append("\(exercise.displayName): percentage required.")
                        }
                        if exercise.percentageOf == nil {
                            errors.append("\(exercise.displayName): pick which lift the % is of.")
                        }
                    }
                }
            }
        }
        return errors
    }
}

// MARK: - BlockDraft

@Observable
final class BlockDraft: Identifiable {
    let id = UUID()
    var name: String
    var weekStart: Int
    var weekEnd: Int
    var summary: String?

    init(name: String, weekStart: Int, weekEnd: Int, summary: String? = nil) {
        self.name = name
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.summary = summary
    }

    init(blueprint: BlockBlueprint) {
        self.name = blueprint.name
        self.weekStart = blueprint.weekStart
        self.weekEnd = blueprint.weekEnd
        self.summary = blueprint.description
    }

    func toBlueprint() -> BlockBlueprint {
        BlockBlueprint(name: name, weekStart: weekStart, weekEnd: weekEnd, description: summary)
    }
}

// MARK: - WeekDraft

@Observable
final class WeekDraft: Identifiable {
    let id = UUID()
    var weekNumber: Int
    var isDeload: Bool = false
    var workouts: [WorkoutDraft] = []

    init(weekNumber: Int) {
        self.weekNumber = weekNumber
    }

    init(blueprint: WeekBlueprint) {
        self.weekNumber = blueprint.weekNumber
        self.workouts = blueprint.workouts.map { WorkoutDraft(blueprint: $0) }
    }

    /// Match workout count to `count`, preserving leading entries (so changing
    /// training-day count doesn't lose exercise data already entered).
    func resizeWorkouts(to count: Int) {
        if workouts.count < count {
            for d in workouts.count..<count {
                workouts.append(WorkoutDraft(name: "Day \(d + 1)", dayIndex: d))
            }
        } else if workouts.count > count {
            workouts.removeLast(workouts.count - count)
        }
    }

    func toBlueprint() -> WeekBlueprint {
        WeekBlueprint(weekNumber: weekNumber, workouts: workouts.map { $0.toBlueprint() })
    }

    /// Replace this week's deload flag and workouts (matched by `dayIndex`)
    /// with deep-copied contents of the source. `weekNumber` stays as-is.
    func replaceContents(from source: WeekDraft) {
        self.isDeload = source.isDeload
        for srcWorkout in source.workouts {
            if let dest = self.workouts.first(where: { $0.dayIndex == srcWorkout.dayIndex }) {
                dest.replaceContents(from: srcWorkout)
            }
        }
    }
}

// MARK: - WorkoutDraft

@Observable
final class WorkoutDraft: Identifiable {
    let id = UUID()
    var name: String
    var dayIndex: Int
    var exercises: [ExerciseDraft] = []

    init(name: String, dayIndex: Int) {
        self.name = name
        self.dayIndex = dayIndex
    }

    init(blueprint: WorkoutBlueprint) {
        self.name = blueprint.name
        self.dayIndex = blueprint.dayIndex
        self.exercises = blueprint.exercises.map { ExerciseDraft(blueprint: $0) }
    }

    func toBlueprint() -> WorkoutBlueprint {
        let bps = exercises.enumerated().map { i, ex in ex.toBlueprint(orderIndex: i) }
        return WorkoutBlueprint(name: name, dayIndex: dayIndex, exercises: bps)
    }

    /// Replace this workout's name and exercises (deep-copied) with the source.
    /// `dayIndex` stays as-is so the destination keeps its slot.
    func replaceContents(from source: WorkoutDraft) {
        self.name = source.name
        self.exercises = source.exercises.map { $0.deepCopy() }
    }
}

// MARK: - ExerciseDraft

@Observable
final class ExerciseDraft: Identifiable {
    let id = UUID()
    /// Optional forward link to a catalog `ExerciseDefinition`. Not used by analytics in v1.
    var definitionID: UUID?
    var name: String = ""
    var tag: ExerciseTag?
    var warmupSets: Int = 0
    var workingSets: Int = 3
    var targetReps: String = "8"
    var loadType: LoadType = .rpe
    var percentage: Double?
    var percentageOf: CompoundLift?
    var rpeTarget: String?
    var restPeriod: String = "2-3 min"
    var notes: String = ""
    var substitutions: [String] = []
    var isBodyweight: Bool = false
    var isDumbbell: Bool = false
    var isBarbell: Bool = false
    var muscleGroups: [MuscleGroup] = []

    init() {}

    init(blueprint: ExerciseBlueprint) {
        self.name = blueprint.name
        self.tag = blueprint.tag
        self.warmupSets = blueprint.warmupSets
        self.workingSets = blueprint.workingSets
        self.targetReps = blueprint.targetReps
        self.loadType = blueprint.loadType
        self.percentage = blueprint.percentage
        self.percentageOf = blueprint.percentageOf
        self.rpeTarget = blueprint.rpeTarget
        self.restPeriod = blueprint.restPeriod
        self.notes = blueprint.notes
        self.substitutions = blueprint.substitutions
        self.isBodyweight = blueprint.isBodyweight
        self.isDumbbell = blueprint.isDumbbell
        self.isBarbell = blueprint.isBarbell
        self.muscleGroups = blueprint.muscleGroups
    }

    /// Copy fields from a catalog definition. Called by the picker.
    /// If the picked name matches a tracked compound lift exactly, also wires up
    /// `percentageOf` so the user doesn't have to set it twice.
    func apply(definition: ExerciseDefinition) {
        self.definitionID = definition.id
        self.name = definition.name
        self.muscleGroups = definition.muscleGroups
        self.isBarbell = definition.isBarbell
        self.isDumbbell = definition.isDumbbell
        self.isBodyweight = definition.isBodyweight
        if let dlt = definition.defaultLoadType {
            self.loadType = dlt
        }
        if let lift = CompoundLift.allCases.first(where: { $0.displayName == definition.name }) {
            self.percentageOf = lift
        }
    }

    /// Deep copy producing a new draft with a fresh `id`. Used for duplication.
    func deepCopy() -> ExerciseDraft {
        let copy = ExerciseDraft()
        copy.definitionID = self.definitionID
        copy.name = self.name
        copy.tag = self.tag
        copy.warmupSets = self.warmupSets
        copy.workingSets = self.workingSets
        copy.targetReps = self.targetReps
        copy.loadType = self.loadType
        copy.percentage = self.percentage
        copy.percentageOf = self.percentageOf
        copy.rpeTarget = self.rpeTarget
        copy.restPeriod = self.restPeriod
        copy.notes = self.notes
        copy.substitutions = self.substitutions
        copy.isBodyweight = self.isBodyweight
        copy.isDumbbell = self.isDumbbell
        copy.isBarbell = self.isBarbell
        copy.muscleGroups = self.muscleGroups
        return copy
    }

    func toBlueprint(orderIndex: Int) -> ExerciseBlueprint {
        ExerciseBlueprint(
            name: name,
            orderIndex: orderIndex,
            tag: tag,
            warmupSets: warmupSets,
            workingSets: workingSets,
            targetReps: targetReps,
            loadType: loadType,
            percentage: percentage,
            percentageOf: percentageOf,
            rpeTarget: rpeTarget,
            restPeriod: restPeriod,
            notes: notes,
            substitutions: substitutions,
            isBodyweight: isBodyweight,
            isDumbbell: isDumbbell,
            isBarbell: isBarbell,
            muscleGroups: muscleGroups.isEmpty ? nil : muscleGroups
        )
    }

    var displayName: String {
        name.isEmpty ? "Untitled" : name
    }
}
