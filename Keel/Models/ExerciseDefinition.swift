import Foundation
import SwiftData

/// Explicit catalog entry for a movement, replacing the implicit lookup in `MuscleGroup.forExercise(_:)`.
/// Built-in entries are seeded from existing program data; users can add custom entries via the picker.
/// History keys on exercise `name` (not `id`), so renaming or soft-archiving never orphans logs.
@Model
final class ExerciseDefinition {
    var id: UUID
    var name: String
    var muscleGroupsRaw: [String] = []
    var isBarbell: Bool = false
    var isDumbbell: Bool = false
    var isBodyweight: Bool = false
    var defaultLoadTypeRaw: String?
    var isCustom: Bool = false
    var isArchived: Bool = false
    var createdAt: Date

    var muscleGroups: [MuscleGroup] {
        get { muscleGroupsRaw.compactMap { MuscleGroup(rawValue: $0) } }
        set { muscleGroupsRaw = newValue.map(\.rawValue) }
    }

    var defaultLoadType: LoadType? {
        get { defaultLoadTypeRaw.flatMap { LoadType(rawValue: $0) } }
        set { defaultLoadTypeRaw = newValue?.rawValue }
    }

    init(
        name: String,
        muscleGroups: [MuscleGroup] = [],
        isBarbell: Bool = false,
        isDumbbell: Bool = false,
        isBodyweight: Bool = false,
        defaultLoadType: LoadType? = nil,
        isCustom: Bool = false
    ) {
        self.id = UUID()
        self.name = name
        self.muscleGroupsRaw = muscleGroups.map(\.rawValue)
        self.isBarbell = isBarbell
        self.isDumbbell = isDumbbell
        self.isBodyweight = isBodyweight
        self.defaultLoadTypeRaw = defaultLoadType?.rawValue
        self.isCustom = isCustom
        self.isArchived = false
        self.createdAt = Date()
    }
}
