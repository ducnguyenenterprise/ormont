import ComposableArchitecture
import CoreLocation
import MapKit

/// Names the place the person is at, to fill in an expense when they ask.
@DependencyClient
struct LocationClient: Sendable {
  var currentPlace: @Sendable () async throws -> String
}

enum LocationError: Error, Equatable {
  case denied
  case unavailable
}

extension LocationClient: DependencyKey {
  static let liveValue = LocationClient {
    // The session is what asks for permission, and it must outlive the updates below.
    let session = CLServiceSession(authorization: .whenInUse)
    defer { session.invalidate() }

    for try await update in CLLocationUpdate.liveUpdates() {
      if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
        throw LocationError.denied
      }
      if let location = update.location { return try await placeName(for: location) }
      if update.locationUnavailable { throw LocationError.unavailable }
    }
    throw LocationError.unavailable
  }

  static let testValue = LocationClient()

  private static func placeName(for location: CLLocation) async throws -> String {
    let name: String?
    if #available(iOS 26, *) {
      let item = try await MKReverseGeocodingRequest(location: location)?.mapItems.first
      name = item?.name
    } else {
      let placemark = try await CLGeocoder().reverseGeocodeLocation(location).first
      name = [placemark?.name, placemark?.locality].compactMap(\.self).first
    }
    guard let name else { throw LocationError.unavailable }
    return name
  }
}

extension DependencyValues {
  var location: LocationClient {
    get { self[LocationClient.self] }
    set { self[LocationClient.self] = newValue }
  }
}
