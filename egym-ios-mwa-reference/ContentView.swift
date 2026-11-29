import SwiftUI
import EgymMwaSdk

/// A member the MWAs open as, with this context on this channel: a logged-in BMA member or a local RMWA profile.
struct LoggedInMember {
  let initialContext: [String: Any]
  let channel: String
}

struct ContentView: View {
  // Without a BMA member, Workouts and Bioage open with the selected RMWA profile or the sample context.
  var member: LoggedInMember?

  @State private var profileFiles = RMWAProfile.loadAll()
  // nil is the sample context.
  @State private var selectedProfileID: String?
  @State private var expiredProfile: RMWAProfile?

  private static let sampleContext: [String: Any] = [
    "email": "email@example.com",
    "firstName": "Oleksandr",
    "lastName": "Usyk",
    "dateOfBirth": "1990-01-01",
    "gymLocation": "DE01",
    "language": "de-DE",
    "measurementSystem": "METRIC",
    "gender": "MALE",
//    "memberId": "jwt", // unique member id signed in JWT
    "cardNumber": "000123123123" // 12 digit number with leading zeros
  ]

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: "globe")
        .imageScale(.large)
        .foregroundStyle(.tint)
      Text("Hello, world!")

      // The BMA login decides who Workouts and NFC run as.
      if member == nil {
        profilePicker
      }

      Button("Workouts MWA") { openAsProfile(appId: "851e0894", startingRoute: "/workouts/home", unless: member) }
      // Bioage never runs as the BMA member.
      Button("Bioage MWA") { openAsProfile(appId: "068a3720", startingRoute: "/bioage/home", unless: nil) }
      Button("NFC MWA") { open(appId: "dcbe378a", startingRoute: "/nfc/home", as: member) }
      // The web reference MWA (egym/mwa-reference) demos the EGYM plugins, the MWA navigation plugin among them.
      Button("Reference MWA") { open(appId: "9d727e58", startingRoute: "/home", as: nil, channel: "develop") }
    }
    .padding()
    .alert(
      "The token has expired",
      isPresented: Binding(get: { expiredProfile != nil }, set: { if !$0 { expiredProfile = nil } }),
      presenting: expiredProfile
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: { profile in
      Text("Run scripts/rmwa-profile.sh --refresh, then run the app again to open the MWAs as \(profile.profileId).")
    }
  }

  private var profiles: [RMWAProfile] {
    profileFiles.compactMap { try? $0.profile.get() }
  }

  private var selectedProfile: RMWAProfile? {
    profiles.first { $0.id == selectedProfileID }
  }

  /// The sample context, or a local RMWA profile from scripts/rmwa-profile.sh.
  private var profilePicker: some View {
    VStack(spacing: 4) {
      Picker("Run as", selection: $selectedProfileID) {
        Text("Sample context").tag(String?.none)
        ForEach(profiles) { profile in
          Text(profile.profileId).tag(String?.some(profile.profileId))
        }
      }
      .pickerStyle(.menu)

      Group {
        if let profile = selectedProfile {
          Text("\(profile.environment): \(profile.clientId), location \(profile.gymLocation), channel \(profile.channel)")
          if profile.environment == "production" {
            Text("Production: the MWAs reach real production services").foregroundStyle(.orange)
          }
          if profile.tokenExpiry > Date() {
            Text("Token valid until \(profile.tokenExpiry.formatted(date: .omitted, time: .shortened))")
          } else {
            Text("Token expired: run scripts/rmwa-profile.sh --refresh").foregroundStyle(.red)
          }
        } else if profileFiles.isEmpty {
          Text("Add RMWA profiles with scripts/rmwa-profile.sh")
        }
        ForEach(profileFiles) { file in
          if case let .failure(error) = file.profile {
            Text("\(file.fileName): \(error.localizedDescription)").foregroundStyle(.red)
          }
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
    }
  }

  /// Opens as `member`, else as the selected RMWA profile, else with the sample context. An expired token opens
  /// nothing: it never falls back to the sample context.
  private func openAsProfile(appId: String, startingRoute: String, unless member: LoggedInMember?) {
    guard member == nil, let profile = selectedProfile else {
      open(appId: appId, startingRoute: startingRoute, as: member)
      return
    }
    guard profile.tokenExpiry > Date() else {
      expiredProfile = profile
      return
    }
    open(appId: appId, startingRoute: startingRoute, as: profile.member)
  }

  /// The package shows the MWA full screen, loads its live update first and closes it on dismiss.
  private func open(appId: String, startingRoute: String, as member: LoggedInMember?, channel: String = "reference") {
    let options = EgymMwaOpenOptions(
      appId: appId,
      channel: member?.channel ?? channel,
      startingRoute: startingRoute,
      initialContext: member?.initialContext ?? Self.sampleContext
    )
    let status = EgymMwa.open(options) { reason in
      print("\(appId) closed by \(reason.rawValue)")
    }
    if status != .opened {
      print("\(appId) did not open: \(status.rawValue)")
    }
  }
}
