import Foundation

/// Public snapshots contain only a workout, never a library, schedule, or connector credentials.
enum WorkoutSharing {
    static let urlScheme = "watchworkoutpro"
    // Accept links issued by development builds before the rename.
    static func acceptsScheme(_ scheme: String?) -> Bool {
        scheme == urlScheme || scheme == "workouttowatch"
    }
    static let host = "wwp.pulshealth.com"
    static let previousHost = "workouts.pulshealth.com"
    static let legacyHost = "workouts.ordinaryrocket.com"
    static let baseURL = URL(string: "https://\(host)")!

    static func token(from url: URL) throws -> String {
        let parts = url.path.split(separator: "/").map(String.init)
        let token: String?
        if url.scheme == "https", [host, previousHost, legacyHost].contains(url.host ?? ""), parts.count == 2, parts[0] == "w" {
            token = parts[1]
        } else if acceptsScheme(url.scheme), url.host == "share", parts.count == 1 {
            token = parts[0]
        } else { token = nil }
        guard url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              let token, token.count == 43, token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else {
            throw AppError.message("This workout link is invalid. Ask your friend to share it again.")
        }
        return token
    }

    static func publish(_ workout: WorkoutSpec) async throws -> URL {
        try workout.validate()
        var snapshot = workout
        snapshot.favorite = false
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        guard data.count <= 64_000 else { throw AppError.message("This workout is too large for a link. Share a workout file instead.") }
        var request = URLRequest(url: baseURL.appending(path: "shares"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        request.timeoutInterval = 30
        let response = try await responseData(request)
        struct Published: Decodable { let url: URL }
        let url = try JSONDecoder().decode(Published.self, from: response).url
        _ = try token(from: url)
        return url
    }

    static func load(_ url: URL) async throws -> WorkoutSpec {
        let token = try token(from: url)
        var request = URLRequest(url: baseURL.appending(path: "w/\(token)/workout.json"))
        request.timeoutInterval = 30
        let bundle = try JSONDecoder().decode(WorkoutBundle.self, from: await responseData(request))
        guard [1, 2].contains(bundle.schemaVersion), bundle.workouts.count == 1 else {
            throw AppError.message("This workout link uses an unsupported format.")
        }
        var workout = bundle.workouts[0]
        try workout.validate()
        workout.favorite = false
        return workout
    }

    private static func responseData(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw AppError.message("Couldn’t reach workout sharing. Try again.") }
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 404 { throw AppError.message("This workout link is unavailable. Ask your friend for a new link.") }
            if response.statusCode == 429 { throw AppError.message("Too many sharing requests. Please try again later.") }
            throw AppError.message("Couldn’t reach workout sharing. Please try again.")
        }
        guard data.count <= 1_000_000 else { throw AppError.message("This shared workout is too large to open.") }
        return data
    }
}
