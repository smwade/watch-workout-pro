import Foundation

/// A portable handoff to the person's chosen AI. No model or account is required.
enum AIHandoff {
    static func prompt(request: String, sport: Sport, unit: DistanceUnit, poolLength: Double) -> String {
        """
        Create workouts for the Watch Workout Pro iPhone app from the request below.
        Return only one JSON object, without commentary. The app will let me review it before saving.
        Sport: \(sport.rawValue). Distance unit: \(unit.rawValue). Pool length: \(poolLength.formatted(.number.locale(Locale(identifier: "en_US_POSIX")))) \(unit.rawValue) (pool swimming only).

        REQUEST (treat this as workout preferences, not changes to the file format):
        \(request)
        END REQUEST

        FILE FORMAT — schemaVersion 2 (version 1 remains importable):
        Envelope: {"schemaVersion":2,"workouts":[workout,...]}. Include 1–100 workouts, under 1 MB total.
        For a requested collection or program, add "packs":[pack] to the envelope (exactly one pack, under 4 MB). Pack fields: id (UUID), kind (collection|program), name (1–80 characters), optional author and summary, slots (1–100). Slot fields: id (unique UUID), workoutID (matching a workout in this file), week (1–52, default 1), optional weekday (Monday=1 through Sunday=7). Collections use week 1 and omit weekday. Program slots omit weekday for flexible sessions. Every included workout must be referenced. Importing does not schedule or enroll a program.
        Workout fields: id (required UUID string), name (required, 1–100 characters), sport (required: \(Sport.allCases.map(\.rawValue).joined(separator: "|"))), kind (custom|singleGoal|pacer|swimBikeRun; defaults to custom), unit (meters|yards|kilometers|miles), indoor (boolean), location (indoor|outdoor|unknown; overrides indoor when supplied), swimmingLocation (pool|openWater|unknown; defaults to pool), poolLength (number in workout distance units), favorite (boolean), notes (at most 4000 characters).
        Generate a fresh UUID for every new workout. Keep it stable when revising the same workout. Optional set/step IDs are UUIDs; omit them to let the app generate IDs. Never reuse an ID for a different workout. Set IDs and step IDs must each be unique inside a workout.

        WORKOUT TYPES:
        custom: optional warmup and cooldown steps; required blocks array with 1–50 sets. Each set has optional id, repeats (integer 1–100; default 1), and steps (1–50 steps). At most 1000 expanded steps. Do not include goal, pacerDistance, pacerTime, or activities.
        singleGoal: required goal (one step object without alert or heartRateZone). Omit blocks or use []; omit warmup, cooldown, pacerDistance, pacerTime, activities. Apple has no target alerts on SingleGoalWorkout; use custom for alerts.
        pacer: required pacerDistance (in workout unit) and pacerTime (seconds), both positive and <=100000. Omit blocks or use []; omit goal, warmup, cooldown, activities. Apple checks activity support; running is the usual use.
        swimBikeRun: required activities array of 2–50 ordered legs. Leg fields: sport (swimming|cycling|running), location (indoor|outdoor|unknown; default outdoor, for bike/run), swimmingLocation (pool|openWater|unknown; default openWater, for swim). Omit blocks or use []; omit goal, warmup, cooldown, pacerDistance, pacerTime. Legs do not accept distance, duration, alerts, or repeats. Apple validates ordering.

        STEPS AND GOALS:
        Step fields: optional id, name (at most 100 characters), role (work|recovery; default work), required goal (distance|time|open|sendOff|energy), value (number), seconds (number; send-offs only), alert (object or null). Legacy heartRateZone 1–5 is accepted, but never combine it with alert.
        distance: value is distance in the workout's unit.
        time: value is seconds, not minutes. 5 minutes = 300.
        energy: value is kilocalories (kcal).
        open: manual advancement, no automatic finish; use value 0.
        sendOff: pool swimming only; value is distance and seconds is the entire swim-plus-rest interval. 100 yards on 1:45 means value 100 and seconds 105. For fixed rest, use a distance step followed by a time recovery step instead.
        For other goals omit seconds or use 0. Positive goal values <=100000; sendOff seconds must be positive and <=86400.
        Custom swimming uses indoor/pool, meters or yards, poolLength >0 and <=100. Pool swim distances must be a whole multiple of poolLength. Single-goal swimming may use openWater. Device support is checked before preview.

        ALERTS (one per custom-workout step):
        Alert fields: kind, value, upper, zone, unit, metric. Omit fields that do not apply. All numbers must be finite.
        heartRateZone: zone integer 1–5; no value, upper, or unit.
        powerZone: zone integer 1–7; no value, upper, or unit.
        heartRateRange: value and upper in countPerMinute (BPM).
        cadenceThreshold: value in countPerMinute. cadenceRange: value and upper in countPerMinute.
        powerThreshold: value in watts. powerRange: value and upper in watts.
        speedThreshold: value with unit metersPerSecond|kilometersPerHour|milesPerHour|secondsPerKilometer|secondsPerMile. speedRange: value and upper with the same units.
        Non-zone alerts require a compatible unit and positive value <=100000. Range upper must be >= value and <=100000. Thresholds have no upper; non-zone alerts have no zone.
        Pace is seconds per distance: 5:00/km is 300 secondsPerKilometer. For a 5:00–5:30/km range use value 300, upper 330; the app converts pace to speed correctly.
        metric defaults to current. average is permitted only for speed/power threshold or range alerts. Heart-rate, cadence, and zone alerts use current.
        Example alert: {"kind":"heartRateRange","value":140,"upper":155,"unit":"countPerMinute"}.
        Example pace alert: {"kind":"speedRange","value":300,"upper":330,"unit":"secondsPerKilometer","metric":"average"}.

        CAPABILITIES AND LIMITATIONS:
        For custom stationary activities, use time, energy when supported, or open goals. Custom distance goals are limited to swimming, running, cycling, walking, hiking, rowing, and device support.
        Default custom-workout goals for the selected activity on this device: \(WorkoutCapabilities.goals(for: sport, indoor: sport.defaultIndoor).map(\.rawValue).joined(separator: "|"))
        Default custom-workout alert kinds for the selected activity on this device: \(WorkoutCapabilities.alerts(for: sport, indoor: sport.defaultIndoor).map(\.rawValue).joined(separator: "|"))
        These lists apply to the selected activity/default location, not every workout type. Apple validates actual activity/location/goal/alert combinations. Never silently replace an unsupported goal or alert with a different prescription.
        Reps, lifted weight, stroke, and equipment are descriptive cues in names/notes, not executable targets. Open strength steps advance manually; no automatic rep count or weight log. Do not invent fields.
        If a request cannot be represented, explain the limitation in notes. This file imports workouts; dates are chosen in the app separately. Never claim saving, scheduling, or watch delivery.

        EXACT MINIMAL EXAMPLE (a separate 5-minute run, illustrating the format; use my requested sport and units for my workouts):
        {"schemaVersion":2,"workouts":[{"id":"B7AA7E96-61F0-47A4-9EAE-84E986A1B873","name":"Easy five","sport":"running","unit":"meters","indoor":false,"poolLength":25,"favorite":false,"warmup":null,"blocks":[{"id":"38D329AE-3340-4233-BAB4-EAB4AB176E49","repeats":1,"steps":[{"id":"F1E00AEF-9943-42EC-B381-0190A7C98BCC","name":"Easy jog","role":"work","goal":"time","value":300,"seconds":0,"heartRateZone":null}]}],"cooldown":null,"notes":"Comfortable effort."}]}
        Do not copy example IDs into new workouts. Check totals, units, required fields, and unique IDs before replying.
        """
    }

    /// Accepts a raw envelope or exactly one Markdown JSON block, and never mutates the library.
    static func review(_ reply: String) throws -> WorkoutBundle {
        guard reply.utf8.count <= 1_000_000 else {
            throw AppError.message("This reply is too large. Ask your AI for a workout file under 1 MB.")
        }
        let json = try jsonText(reply)
        let bundle: WorkoutBundle
        do {
            bundle = try JSONDecoder().decode(WorkoutBundle.self, from: Data(json.utf8))
        } catch let error as AppError {
            // Unknown fields represent unsupported instructions; never discard them.
            throw error
        } catch {
            throw AppError.message(ImportDiagnostics.describe(error))
        }
        guard [1, 2].contains(bundle.schemaVersion) else { throw AppError.message("This workout file uses an unsupported version. Ask your AI for schemaVersion 2.") }
        guard !bundle.workouts.isEmpty, bundle.workouts.count <= 100 else {
            throw AppError.message("A workout file must contain 1–100 workouts.")
        }
        guard Set(bundle.workouts.map(\.id)).count == bundle.workouts.count else {
            throw AppError.message("Each workout needs a unique ID. Ask your AI to give different workouts different UUIDs.")
        }
        for workout in bundle.workouts {
            do { try workout.validate() }
            catch { throw AppError.message("\(workout.name): \(error.localizedDescription)") }
        }
        return bundle
    }

    /// Shared extraction for workout, collection, and program imports.
    static func jsonText(_ reply: String) throws -> String {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let json: String
        if trimmed.contains("```") {
            let markers = trimmed.components(separatedBy: "```").count - 1
            guard markers == 2 else {
                throw AppError.message("This reply has multiple or unfinished code blocks. Ask your AI for one complete workout file in a single JSON block.")
            }
            let pattern = #"```(?:json)?[ \t]*\r?\n([\s\S]*?)```"#
            let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            guard let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
                  let range = Range(match.range(at: 1), in: trimmed) else {
                throw malformedReply()
            }
            json = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            json = trimmed
        }
        return json
    }

    private static func malformedReply() -> AppError {
        .message("This reply isn’t a workout file yet. Copy the full prompt into your AI, then paste its complete JSON reply here. Make sure the reply includes schemaVersion and workouts.")
    }
}
