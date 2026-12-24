import XCTest
import HealthKit
@testable import OpenWearablesHealthSDK

/// HealthKit offers no way to create an activity that carries sets, so the decoder is tested on the
/// archive content iOS 27.3.1 wrote for a real Gym Strength workout.
final class StrengthSetsTests: XCTestCase {

    private func objects(exerciseType: Int, sets: Any) throws -> [Any] {
        let data = try PropertyListSerialization.data(fromPropertyList: sets, format: .binary, options: 0)
        return ["$null", ["exerciseType": exerciseType, "activityType": 50], Data([1, 2, 3]), data]
    }

    func testCountedSetHasRepetitionsWeightSideAndEquipment() throws {
        let archive = try objects(exerciseType: 217, sets: [[
            "duration": 2.5855579376220703,
            "actions": [[
                "repetitionType": ["value": ["repCount": 7]],
                "codableWeight": ["value": 8.0, "unitString": "kg"],
                "side": 2,
                "equipment": [9]
            ]]
        ]])

        let set = try XCTUnwrap(StrengthSets.decodeSets(archive).first)

        XCTAssertEqual(StrengthSets.decodeExerciseType(archive), 217)
        XCTAssertEqual(set["repetitions"] as? Int, 7)
        XCTAssertEqual(set["weightKg"] as? Double, 8)
        XCTAssertEqual(set["side"] as? Int, 2)
        XCTAssertEqual(set["equipment"] as? [Int], [9])
        XCTAssertTrue(set["durationSeconds"] is NSNull)
    }

    func testTimedSetHasADurationAndNoRepetitions() throws {
        let archive = try objects(exerciseType: 166, sets: [[
            "duration": 45,
            "actions": [[
                "repetitionType": ["notApplicable": [String: Any]()], "duration": 45, "side": 3, "equipment": [0]
            ]]
        ]])

        let set = try XCTUnwrap(StrengthSets.decodeSets(archive).first)

        XCTAssertEqual(set["durationSeconds"] as? Double, 45)
        XCTAssertTrue(set["repetitions"] is NSNull)
        XCTAssertTrue(set["weightKg"] is NSNull)
    }

    func testPoundsAreConvertedAndAnUnknownUnitIsLeftOut() throws {
        func weight(_ unit: String) throws -> Any? {
            let action: [String: Any] = ["codableWeight": ["value": 10, "unitString": unit]]
            return StrengthSets.decodeSets(try objects(exerciseType: 1, sets: [["actions": [action]]])).first?["weightKg"]
        }

        XCTAssertEqual(try XCTUnwrap(weight("lb") as? Double), 4.5359237, accuracy: 0.0001)
        XCTAssertTrue(try weight("plates") is NSNull)
    }

    func testAnotherArchiveLayoutYieldsNoSets() throws {
        XCTAssertTrue(StrengthSets.decodeSets([]).isEmpty)
        XCTAssertTrue(StrengthSets.decodeSets(try objects(exerciseType: 1, sets: ["actions": "changed"])).isEmpty)
        XCTAssertTrue(StrengthSets.decodeSets(try objects(exerciseType: 1, sets: [["actions": [Any]()]])).isEmpty)
    }

    func testWorkoutWithoutSetsHasNullSegments() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        for type in [HKWorkoutActivityType.traditionalStrengthTraining, .running] {
            let workout = HKWorkout(activityType: type, start: start, end: start.addingTimeInterval(60))
            let payload = OpenWearablesHealthSDK.shared.buildCombinedPayload(samples: [workout])
            let workouts = (payload["data"] as? [String: Any])?["workouts"] as? [[String: Any]]
            XCTAssertTrue(workouts?.first?["segments"] is NSNull)
        }
    }
}
