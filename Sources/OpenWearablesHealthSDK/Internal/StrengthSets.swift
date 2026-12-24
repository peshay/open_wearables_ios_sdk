import Foundation
import HealthKit

/// Reads the sets (repetitions, weight, side, equipment) of an Apple Fitness+ Gym Strength workout.
///
/// iOS 27.3 records them, but HealthKit has no public API for them. It does deliver them inside the
/// `HKWorkoutActivity` of each set, so they are read from the object's own `NSSecureCoding` archive.
/// That uses public calls only, but the archive layout is undocumented and can change with any iOS
/// update. Everything here is therefore optional: whatever does not match is left out, and the
/// workout is sent without sets as before.
internal enum StrengthSets {

    /// Payload `segments` of a strength workout, or `NSNull()` when it has no sets.
    static func segments(of workout: HKWorkout, dateFormatter: ISO8601DateFormatter) -> Any {
        guard #available(iOS 16.0, *),
              workout.workoutActivityType == .traditionalStrengthTraining
                || workout.workoutActivityType == .functionalStrengthTraining else { return NSNull() }

        var segments: [[String: Any]] = []
        var exerciseIndex = -1
        var setIndex = 0
        var previous: (start: Date, exerciseType: Int?)?

        for activity in workout.workoutActivities {
            let objects = archivedObjects(of: activity)
            let sets = decodeSets(objects)
            guard !sets.isEmpty else { continue }

            // Every set is an activity of its own and starts when its exercise starts.
            let exerciseType = decodeExerciseType(objects)
            if previous == nil || previous?.start != activity.startDate || previous?.exerciseType != exerciseType {
                exerciseIndex += 1
                setIndex = 0
                previous = (activity.startDate, exerciseType)
            }

            for fields in sets {
                var segment = fields
                segment["type"] = "strength_set"
                segment["startDate"] = dateFormatter.string(from: activity.startDate)
                segment["endDate"] = dateFormatter.string(from: activity.endDate ?? activity.startDate)
                segment["exerciseType"] = orNull(exerciseType)
                segment["exerciseIndex"] = exerciseIndex
                segment["setIndex"] = setIndex
                segments.append(segment)
                setIndex += 1
            }
        }
        return segments.isEmpty ? NSNull() : segments
    }

    /// Object table of the keyed archive HealthKit writes for `object`.
    static func archivedObjects(of object: NSObject & NSSecureCoding) -> [Any] {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: object, requiringSecureCoding: true),
              let archive = plist(data) as? [String: Any] else { return [] }
        return archive["$objects"] as? [Any] ?? []
    }

    static func decodeExerciseType(_ objects: [Any]) -> Int? {
        objects.lazy.compactMap { ($0 as? [String: Any])?["exerciseType"] as? Int }.first
    }

    /// The sets are a property list of their own, nested as data in the archive.
    static func decodeSets(_ objects: [Any]) -> [[String: Any]] {
        for case let data as Data in objects {
            guard let sets = plist(data) as? [[String: Any]] else { continue }
            let actions = sets.flatMap { $0["actions"] as? [[String: Any]] ?? [] }
            if !actions.isEmpty { return actions.map(segmentFields) }
        }
        return []
    }

    private static func segmentFields(_ action: [String: Any]) -> [String: Any] {
        let repetitions = repetitionCount(action["repetitionType"])
        return [
            "repetitions": orNull(repetitions),
            // HealthKit also stores a length for counted sets, but only the time until the user tapped on.
            "durationSeconds": orNull(repetitions == nil ? action["duration"] as? Double : nil),
            "weightKg": orNull(kilograms(action["codableWeight"])),
            "side": orNull(action["side"] as? Int),
            "equipment": orNull(action["equipment"] as? [Int])
        ]
    }

    /// `{"value": {"repCount": 12}}` for a counted set, `{"notApplicable": {}}` for a timed one.
    private static func repetitionCount(_ value: Any?) -> Int? {
        guard let counted = (value as? [String: Any])?["value"] else { return nil }
        return counted as? Int ?? (counted as? [String: Any])?.values.lazy.compactMap { $0 as? Int }.first
    }

    /// A weight in a unit that is not listed is left out: `HKUnit(from:)` crashes on an unknown string.
    private static func kilograms(_ value: Any?) -> Double? {
        guard let weight = value as? [String: Any],
              let amount = weight["value"] as? Double,
              let unit = weight["unitString"] as? String else { return nil }
        let units: [String: HKUnit] = [
            "kg": .gramUnit(with: .kilo), "g": .gram(), "lb": .pound(), "st": .stone()
        ]
        return units[unit].map { HKQuantity(unit: $0, doubleValue: amount).doubleValue(for: .gramUnit(with: .kilo)) }
    }

    private static func orNull(_ value: Any?) -> Any { value ?? NSNull() }

    private static func plist(_ data: Data) -> Any? {
        try? PropertyListSerialization.propertyList(from: data, format: nil)
    }
}
