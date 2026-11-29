import Foundation

/// A local RMWA profile. `scripts/rmwa-profile.sh` writes it as `<profileId>.rmwa-profile.json` into the git-ignored
/// `RMWAProfiles` folder, and Xcode copies it into the app.
struct RMWAProfile: Identifiable {
    static let fileSuffix = ".rmwa-profile.json"
    /// The mwa-api host of each supported environment. The MWA adds the path `/mwa/api`.
    static let mwaApiHosts = [
        "ext-1": "https://mwa-api.ext-1.test.co.egym.coffee",
        "production": "https://mwa-api.int.api.egym.com",
    ]

    let profileId: String
    let environment: String
    let channel: String
    let clientId: String
    let gymLocation: String
    let email: String
    /// The short-lived signed member id token, not the member id itself.
    let memberId: String
    let tokenExpiry: Date

    var id: String { profileId }

    /// The context of a memberId partner, which sends the member's email with the token, as partner apps do.
    /// The MWA derives the key issuer from `clientId`.
    var member: LoggedInMember {
        LoggedInMember(
            initialContext: [
                "clientId": clientId,
                "gymLocation": gymLocation,
                "email": email,
                "memberId": memberId,
                "url": Self.mwaApiHosts[environment] ?? "",
                "language": "en-US",
                "measurementSystem": "METRIC",
            ],
            channel: channel
        )
    }
}

enum RMWAProfileError: LocalizedError {
    case notAProfile
    case fields(missing: [String], unknown: [String])
    case unsupportedVersion
    case unsupportedEnvironment(String)
    case blank(String)
    case fileName
    case notASignedToken

    var errorDescription: String? {
        switch self {
        case .notAProfile: "not a profile JSON object"
        case let .fields(missing, unknown):
            [missing.isEmpty ? nil : "missing fields: \(missing.joined(separator: ", "))",
             unknown.isEmpty ? nil : "unknown fields: \(unknown.joined(separator: ", "))"]
                .compactMap { $0 }.joined(separator: "; ")
        case .unsupportedVersion: "version must be 1"
        case let .unsupportedEnvironment(environment): "environment \(environment) is not supported, only ext-1 and production"
        case let .blank(field): "\(field) is blank"
        case .fileName: "profileId does not match the file name"
        case .notASignedToken: "memberId is not a signed token with an expiry"
        }
    }
}

/// A profile file in the app, with its profile or the reason it was rejected.
struct RMWAProfileFile: Identifiable {
    let fileName: String
    let profile: Result<RMWAProfile, Error>

    var id: String { fileName }
}

extension RMWAProfile {
    private struct File: Decodable {
        struct Context: Decodable {
            let clientId: String
            let gymLocation: String
            let email: String
            let memberId: String
        }

        let version: Int
        let profileId: String
        let environment: String
        let channel: String
        let context: Context
    }

    /// Every profile file in the app, sorted by file name.
    static func loadAll(from bundle: Bundle = .main) -> [RMWAProfileFile] {
        guard let resources = bundle.resourceURL,
              let files = FileManager.default.enumerator(at: resources, includingPropertiesForKeys: nil) else {
            return []
        }
        return files.compactMap { $0 as? URL }
            .filter { $0.lastPathComponent.hasSuffix(fileSuffix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                RMWAProfileFile(
                    fileName: url.lastPathComponent,
                    profile: Result { try RMWAProfile(data: Data(contentsOf: url), fileName: url.lastPathComponent) }
                )
            }
    }

    /// Accepts only the shared profile format, so a wrong file never opens an MWA as someone else.
    init(data: Data, fileName: String) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RMWAProfileError.notAProfile
        }
        try Self.checkFields(of: root, expected: ["version", "profileId", "environment", "channel", "context"], prefix: "")
        if let context = root["context"] as? [String: Any] {
            try Self.checkFields(of: context, expected: ["clientId", "gymLocation", "email", "memberId"], prefix: "context.")
        }
        let file = try JSONDecoder().decode(File.self, from: data)

        guard file.version == 1 else { throw RMWAProfileError.unsupportedVersion }
        guard Self.mwaApiHosts[file.environment] != nil else {
            throw RMWAProfileError.unsupportedEnvironment(file.environment)
        }
        let values = [
            ("profileId", file.profileId), ("channel", file.channel), ("context.clientId", file.context.clientId),
            ("context.gymLocation", file.context.gymLocation), ("context.email", file.context.email),
            ("context.memberId", file.context.memberId),
        ]
        for (field, value) in values where value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RMWAProfileError.blank(field)
        }
        guard fileName == file.profileId + Self.fileSuffix else { throw RMWAProfileError.fileName }

        profileId = file.profileId
        environment = file.environment
        channel = file.channel
        clientId = file.context.clientId
        gymLocation = file.context.gymLocation
        email = file.context.email
        memberId = file.context.memberId
        tokenExpiry = try Self.expiry(ofToken: file.context.memberId)
    }

    private static func checkFields(of object: [String: Any], expected: Set<String>, prefix: String) throws {
        let keys = Set(object.keys)
        let missing = expected.subtracting(keys).sorted().map { prefix + $0 }
        let unknown = keys.subtracting(expected).sorted().map { prefix + $0 }
        guard missing.isEmpty, unknown.isEmpty else {
            throw RMWAProfileError.fields(missing: missing, unknown: unknown)
        }
    }

    /// Reads `exp` from the token's payload without checking the signature; the backend checks it.
    static func expiry(ofToken token: String) throws -> Date {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw RMWAProfileError.notASignedToken }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let payload = Data(base64Encoded: base64),
              let claims = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let exp = claims["exp"] as? NSNumber else {
            throw RMWAProfileError.notASignedToken
        }
        return Date(timeIntervalSince1970: exp.doubleValue)
    }
}
