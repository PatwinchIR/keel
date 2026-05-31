import SwiftUI
import SwiftData

@main
struct KeelApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Program.self,
            Block.self,
            Workout.self,
            Exercise.self,
            SetLog.self,
            OneRepMax.self,
            BodyComposition.self,
            ProgramTemplate.self,
            CardioLog.self,
            WorkoutHistory.self,
            SetHistory.self,
            ExerciseDefinition.self
        ])
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false
        )

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            // Fail loud — never silently destroy the user's store. If migration
            // throws, the on-disk SwiftData file is left untouched so it can be
            // recovered (downgrade, manual fix) rather than wiped on next launch.
            fatalError("ModelContainer init failed; on-disk store preserved. Error: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
        }
        .modelContainer(sharedModelContainer)
    }
}
