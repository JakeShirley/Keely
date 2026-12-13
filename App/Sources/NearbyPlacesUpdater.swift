import Combine
import CoreLocation
import KeyboardCore
import PlaceKit
import TextEngine
import UIKit

/// Keeps the keyboard's nearby place names current. Only the container app
/// uses location (approximate). It ranks names from the bundled place index
/// and writes just the names to the App Group, so the keyboard never sees
/// where you are.
///
/// With Always access, significant-change monitoring makes iOS relaunch the
/// app in the background after you move a kilometer or more, so the list
/// follows you without opening the app. With While Using access, it updates
/// whenever the app is opened.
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

    static let shared = NearbyPlacesUpdater(store: SettingsStore(appGroup: AppIdentity.appGroup))

    @Published private(set) var status: Status = .off
    /// False when the user granted only While Using access.
    @Published private(set) var updatesInBackground = false
    private let manager = CLLocationManager()
    private let store: SettingsStore?
    private var enabled = false
    private var monitoring = false
    /// Bumped per location fix so a slower, older ranking can't overwrite a newer one.
    private var generation = 0
    /// Opening the app again within this interval reuses the last list.
    static let refreshInterval: TimeInterval = 15 * 60

    init(store: SettingsStore?) {
        self.store = store
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    /// Call at every launch, including background relaunches for location
    /// events: monitoring has to be restarted to keep receiving them.
    func start() {
        setEnabled(store?.load().nearbyPlaceNames ?? false)
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if on {
            if let saved = store?.nearbyPlaces, let at = saved.updated, !saved.places.isEmpty {
                status = .updated(count: saved.places.count, at: at)
            }
            refresh()
        } else {
            generation += 1 // drop any ranking still in flight
            if monitoring { manager.stopMonitoringSignificantLocationChanges() }
            monitoring = false
            store?.saveNearbyPlaces(.empty)
            status = .off
        }
    }

    func refresh(force: Bool = false) {
        guard enabled else { return }
        let auth = manager.authorizationStatus
        updatesInBackground = auth == .authorizedAlways
        switch auth {
        case .notDetermined:
            status = .needsPermission
            // Offers While Using / Once; iOS asks about Always later, after a
            // background location event.
            manager.requestAlwaysAuthorization()
        case .denied, .restricted:
            generation += 1 // drop any ranking started before access was revoked
            status = .denied
        default:
            if !monitoring, CLLocationManager.significantLocationChangeMonitoringAvailable() {
                manager.startMonitoringSignificantLocationChanges()
                monitoring = true
            }
            if !force, case let .updated(_, at) = status, Date().timeIntervalSince(at) < Self.refreshInterval { return }
            if status == .locating { return }
            status = .locating
            manager.requestLocation()
        }
    }

    private func update(latitude: Double, longitude: Double) async {
        // A background relaunch gets only a few seconds; finish the write.
        let task = UIApplication.shared.beginBackgroundTask(withName: "NearbyPlaces")
        defer { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        generation += 1
        let current = generation
        let places = await Task.detached(priority: .utility) {
            PlaceIndex.bundled()?.nearby(latitude: latitude, longitude: longitude)
        }.value
        guard enabled, current == generation else { return }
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
