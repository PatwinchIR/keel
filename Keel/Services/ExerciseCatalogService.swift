import Foundation
import SwiftData

/// Seeds and queries the global `ExerciseDefinition` catalog. The picker (Milestone 0.3)
/// reads from this catalog; seeding is idempotent on `name` so launching twice never
/// produces duplicates.
@Observable
final class ExerciseCatalogService {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// UserDefaults key gating the cold seed path. Bump the suffix when the seed list
    /// grows so existing installs pick up the new rows (the fetch+skip safety net still
    /// holds even without bumping).
    private static let seedVersionKey = "keel_exerciseCatalogSeeded_v1"

    /// Inserts any built-in catalog entries not already present. Safe to call on every launch.
    /// Returns the number of rows inserted (0 after the first successful seed).
    @discardableResult
    func seedIfNeeded() -> Int {
        // Fast path: skip the SwiftData fetch entirely once we've seeded successfully.
        guard !UserDefaults.standard.bool(forKey: Self.seedVersionKey) else { return 0 }

        let existingNames: Set<String> = {
            let descriptor = FetchDescriptor<ExerciseDefinition>()
            guard let rows = try? modelContext.fetch(descriptor) else { return [] }
            return Set(rows.map(\.name))
        }()

        var inserted = 0
        for entry in Self.seedEntries {
            guard !existingNames.contains(entry.name) else { continue }
            let definition = ExerciseDefinition(
                name: entry.name,
                muscleGroups: MuscleGroup.forExercise(entry.name),
                isBarbell: entry.isBarbell,
                isDumbbell: entry.isDumbbell,
                isBodyweight: entry.isBodyweight,
                defaultLoadType: entry.defaultLoadType,
                isCustom: false
            )
            modelContext.insert(definition)
            inserted += 1
        }

        if inserted > 0 {
            try? modelContext.save()
        }
        UserDefaults.standard.set(true, forKey: Self.seedVersionKey)
        return inserted
    }

    // MARK: - Seed data

    /// One entry per built-in exercise name. Muscle groups are resolved from
    /// `MuscleGroup.forExercise(_:)` (the catalog seed source per the plan), so they
    /// stay in lockstep with the existing template. Equipment flags and load-type
    /// defaults are carried here because `forExercise` doesn't track them.
    private struct SeedEntry {
        let name: String
        var isBarbell: Bool = false
        var isDumbbell: Bool = false
        var isBodyweight: Bool = false
        var defaultLoadType: LoadType? = nil
    }

    private static let seedEntries: [SeedEntry] = [
        // MARK: Compound lifts (percentage default)
        SeedEntry(name: "Back Squat", isBarbell: true, defaultLoadType: .percentage),
        SeedEntry(name: "Bench Press", isBarbell: true, defaultLoadType: .percentage),
        SeedEntry(name: "Deadlift", isBarbell: true, defaultLoadType: .percentage),
        SeedEntry(name: "Reset Deadlift", isBarbell: true, defaultLoadType: .percentage),
        SeedEntry(name: "Sumo deadlift", isBarbell: true),
        SeedEntry(name: "Overhead Press", isBarbell: true, defaultLoadType: .percentage),

        // MARK: Chest
        SeedEntry(name: "DB Incline Press", isDumbbell: true),
        SeedEntry(name: "Barbell incline press", isBarbell: true),
        SeedEntry(name: "Low Incline DB Press", isDumbbell: true),
        SeedEntry(name: "Low incline machine press"),
        SeedEntry(name: "Low incline barbell press", isBarbell: true),
        SeedEntry(name: "Low to High Cable Flye"),
        SeedEntry(name: "Pec deck"),
        SeedEntry(name: "DB flye", isDumbbell: true),
        SeedEntry(name: "Decline Bench Press", isBarbell: true),
        SeedEntry(name: "Deficit push-up", isBodyweight: true),
        SeedEntry(name: "Push Up", isBodyweight: true),
        SeedEntry(name: "Dip", isBodyweight: true),

        // MARK: Back
        SeedEntry(name: "Chin-Up", isBodyweight: true),
        SeedEntry(name: "Neutral-grip pull-up", isBodyweight: true),
        SeedEntry(name: "Pronated Pulldown"),
        SeedEntry(name: "Pull-up", isBodyweight: true),
        SeedEntry(name: "Supinated pulldown"),
        SeedEntry(name: "Wide Grip Lat Pulldown"),
        SeedEntry(name: "Lat pulldown"),
        SeedEntry(name: "Weighted Pullup", isBodyweight: true),
        SeedEntry(name: "Dumbbell Row", isDumbbell: true),
        SeedEntry(name: "DB row", isDumbbell: true),
        SeedEntry(name: "Cable row"),
        SeedEntry(name: "Chest-supported row"),
        SeedEntry(name: "Humble Row", isDumbbell: true),
        SeedEntry(name: "Chest-Supported T-Bar Row"),
        SeedEntry(name: "Banded Chest-Supported T-Bar Row"),
        SeedEntry(name: "Pendlay Row", isBarbell: true),
        SeedEntry(name: "Cable Seated Row"),
        SeedEntry(name: "Cable Pull-Over"),

        // MARK: Shoulders
        SeedEntry(name: "DB Lateral Raise", isDumbbell: true),
        SeedEntry(name: "Machine lateral raise"),
        SeedEntry(name: "Cable lateral raise"),
        SeedEntry(name: "Cable Lateral Raise"),
        SeedEntry(name: "Egyptian Lateral Raise"),
        SeedEntry(name: "Arnold Press", isDumbbell: true),
        SeedEntry(name: "DB seated shoulder press", isDumbbell: true),
        SeedEntry(name: "Machine shoulder press"),
        SeedEntry(name: "Cable Rope Upright Row"),
        SeedEntry(name: "Rope Face Pull"),
        SeedEntry(name: "Reverse Pec Deck"),

        // MARK: Biceps
        SeedEntry(name: "Supinated EZ Bar Curl", isBarbell: true),
        SeedEntry(name: "DB curl", isDumbbell: true),
        SeedEntry(name: "Cable curl"),
        SeedEntry(name: "Hammer Curl", isDumbbell: true),
        SeedEntry(name: "EZ Bar Curl 21s", isBarbell: true),
        SeedEntry(name: "Cable Single-Arm Curl"),
        SeedEntry(name: "Incline DB Curl", isDumbbell: true),

        // MARK: Triceps
        SeedEntry(name: "Overhead Tricep Extension"),
        SeedEntry(name: "EZ bar skull crusher", isBarbell: true),
        SeedEntry(name: "Tricep Pressdown"),
        SeedEntry(name: "EZ Bar Skull Crusher", isBarbell: true),

        // MARK: Legs
        SeedEntry(name: "Lying Leg Curl"),
        SeedEntry(name: "Seated leg curl"),
        SeedEntry(name: "Sliding leg curl"),
        SeedEntry(name: "Swiss Ball Leg Curl", isBodyweight: true),
        SeedEntry(name: "Glute Ham Raise", isBodyweight: true),
        SeedEntry(name: "Leg Press"),
        SeedEntry(name: "Single-Leg Leg Press"),
        SeedEntry(name: "Leg Extension"),
        SeedEntry(name: "Barbell Hip Thrust or RDL", isBarbell: true),
        SeedEntry(name: "Stiff leg deadlift", isBarbell: true),
        SeedEntry(name: "Glute bridge", isBodyweight: true),
        SeedEntry(name: "Seated Hip Abduction"),
        SeedEntry(name: "Standing Calf Raise"),
        SeedEntry(name: "Eccentric-Accentuated Standing Calf Raise"),

        // MARK: Core
        SeedEntry(name: "Hanging Leg Raise", isBodyweight: true),
        SeedEntry(name: "Captain's chair crunch", isBodyweight: true),
        SeedEntry(name: "Reverse crunch", isBodyweight: true),
        SeedEntry(name: "Ab Wheel Rollout", isBodyweight: true),
        SeedEntry(name: "Long-lever plank", isBodyweight: true),
        SeedEntry(name: "Plank", isBodyweight: true),
        SeedEntry(name: "Hollow body hold", isBodyweight: true),
        SeedEntry(name: "Cable Crunch"),
        SeedEntry(name: "Bodyweight crunch", isBodyweight: true),
        SeedEntry(name: "V sit-up", isBodyweight: true),
        SeedEntry(name: "Bicycle Crunch", isBodyweight: true),

        // MARK: Traps
        SeedEntry(name: "Hex Bar Shrug", isBarbell: true),
        SeedEntry(name: "Smith machine shrug"),
        SeedEntry(name: "DB shrug", isDumbbell: true),
    ]
}
