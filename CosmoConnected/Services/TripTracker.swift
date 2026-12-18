import CoreLocation
import Foundation
import Combine

@MainActor
final class TripTracker: NSObject, ObservableObject {
    @Published private(set) var isTracking = false
    @Published private(set) var isPaused = false
    @Published private(set) var currentDistanceMeters: Double = 0
    @Published private(set) var currentDuration: TimeInterval = 0
    @Published private(set) var currentSpeedKmh: Double = 0
    @Published private(set) var maxSpeedKmh: Double = 0
    @Published private(set) var points: [TripPoint] = []
    @Published var authorizationDenied = false

    private let locationManager = CLLocationManager()
    private var startedAt: Date?
    private var accumulatedPaused: TimeInterval = 0
    private var pauseStartedAt: Date?
    private var lastLocation: CLLocation?
    private var timer: Timer?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.activityType = .fitness
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func requestAuthorization() {
        locationManager.requestWhenInUseAuthorization()
    }

    func start() {
        requestAuthorization()
        guard CLLocationManager.locationServicesEnabled() else { return }
        isTracking = true
        isPaused = false
        startedAt = Date()
        accumulatedPaused = 0
        pauseStartedAt = nil
        currentDistanceMeters = 0
        currentDuration = 0
        currentSpeedKmh = 0
        maxSpeedKmh = 0
        points = []
        lastLocation = nil
        locationManager.startUpdatingLocation()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func pause() {
        guard isTracking, !isPaused else { return }
        isPaused = true
        pauseStartedAt = Date()
        locationManager.stopUpdatingLocation()
    }

    func resume() {
        guard isTracking, isPaused else { return }
        if let pauseStartedAt {
            accumulatedPaused += Date().timeIntervalSince(pauseStartedAt)
        }
        pauseStartedAt = nil
        isPaused = false
        locationManager.startUpdatingLocation()
    }

    func stop() -> TripRecord? {
        guard isTracking, let startedAt else { return nil }
        locationManager.stopUpdatingLocation()
        timer?.invalidate()
        timer = nil
        tick()
        let trip = TripRecord(
            startedAt: startedAt,
            endedAt: Date(),
            distanceMeters: currentDistanceMeters,
            durationSeconds: currentDuration,
            averageSpeedKmh: currentDuration > 0 ? (currentDistanceMeters / 1000.0) / (currentDuration / 3600.0) : 0,
            maxSpeedKmh: maxSpeedKmh,
            points: points
        )
        isTracking = false
        isPaused = false
        return trip
    }

    private func tick() {
        guard let startedAt, !isPaused else { return }
        var paused = accumulatedPaused
        if let pauseStartedAt {
            paused += Date().timeIntervalSince(pauseStartedAt)
        }
        currentDuration = max(0, Date().timeIntervalSince(startedAt) - paused)
    }
}

extension TripTracker: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch manager.authorizationStatus {
            case .denied, .restricted:
                authorizationDenied = true
            default:
                authorizationDenied = false
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard isTracking, !isPaused, let location = locations.last, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 50 else {
                return
            }

            if let lastLocation {
                let delta = location.distance(from: lastLocation)
                if delta > 1 {
                    currentDistanceMeters += delta
                }
            }
            lastLocation = location

            let speed = max(0, location.speed) * 3.6
            currentSpeedKmh = speed
            maxSpeedKmh = max(maxSpeedKmh, speed)
            points.append(
                TripPoint(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    timestamp: location.timestamp,
                    speed: speed
                )
            )
        }
    }
}
