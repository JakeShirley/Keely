import CoreLocation
import KeyboardCore
import PlaceKit
import TextEngine

/// Keeps the keyboard's nearby place names current. Only the container app
/// asks for location (approximate, while in use). It ranks names from the
/// bundled place index and writes just the names to the App Group, so the
/// keyboard never sees where you are.
@MainActor
final class NearbyPlacesUpdater: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status: Equatable {
        case off
        case needsPermission
        case denied
        case locating
        case updated(count: Int, at: Date)
        case failed
    }

    @Published private(set) var status: Status = .off
    private let manager = CLLocationManager()
    private let store: SettingsStore?
    private var enabled = false
    /// Opening the app again within this interval reuses the last list.
    static let refreshInterval: TimeInterval = 15 * 60

    init(store: SettingsStore?) {
        self.store = store
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if on {
            if let saved = store?.nearbyPlaces, let at = saved.updated, !saved.places.isEmpty {
                status = .updated(count: saved.places.count, at: at)
            }
            refresh()
        } else {
            store?.saveNearbyPlaces(.empty)
            status = .off
        }
    }

    func refresh(force: Bool = false) {
        guard enabled else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = .needsPermission
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .denied
        default:
            if !force, case let .updated(_, at) = status, Date().timeIntervalSince(at) < Self.refreshInterval { return }
            if status == .locating { return }
            status = .locating
            manager.requestLocation()
        }
    }

    private func update(latitude: Double, longitude: Double) async {
        let places = await Task.detached(priority: .utility) {
            PlaceIndex.bundled()?.nearby(latitude: latitude, longitude: longitude)
        }.value
        guard enabled else { return }
        guard let places else { status = .failed; return }
        store?.saveNearbyPlaces(places)
        status = .updated(count: places.places.count, at: places.updated ?? Date())
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in await self.update(latitude: coordinate.latitude, longitude: coordinate.longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.status == .locating { self.status = .failed }
        }
    }
}
