import Foundation

/// Bounds numeric keyboard input before integer conversion or arithmetic.
enum DurationInput {
    static func bounded(_ seconds: Double, limit: Double) -> Double {
        seconds.isFinite ? min(limit, max(0, seconds)) : 0
    }
    static func replacingMinutes(_ minutes: Int, in seconds: Double, limit: Double) -> Double {
        let safeMinutes = min(Int(limit / 60), max(0, minutes))
        let rest = Int(bounded(seconds, limit: limit)) % 60
        return min(limit, Double(safeMinutes * 60 + rest))
    }
    static func replacingSeconds(_ remainder: Int, in seconds: Double, limit: Double) -> Double {
        let minutes = Int(bounded(seconds, limit: limit)) / 60
        return min(limit, Double(minutes * 60 + min(59, max(0, remainder))))
    }
}
