import SwiftUI
import MapKit

struct GoView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var tripTracker: TripTracker

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    liveCard
                    if tripTracker.isTracking {
                        metricsCard
                    }
                    tripsSection
                }
                .padding(20)
            }
            .background(CosmoTheme.background.ignoresSafeArea())
            .navigationTitle("Trajets")
        }
    }

    private var liveCard: some View {
        VStack(spacing: 16) {
            Text(tripTracker.isTracking ? (tripTracker.isPaused ? "Trajet en pause" : "Trajet en cours") : "Prêt à partir")
                .font(.title2.bold())

            if tripTracker.authorizationDenied {
                Text("Autorisez la localisation pour enregistrer vos trajets.")
                    .foregroundStyle(CosmoTheme.danger)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                if !tripTracker.isTracking {
                    Button("Démarrer") {
                        tripTracker.start()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CosmoTheme.controlActive)
                } else {
                    if tripTracker.isPaused {
                        Button("Reprendre") { tripTracker.resume() }
                            .buttonStyle(.borderedProminent)
                            .tint(CosmoTheme.controlActive)
                    } else {
                        Button("Pause") { tripTracker.pause() }
                            .buttonStyle(.bordered)
                    }
                    Button("Terminer", role: .destructive) {
                        appModel.finishTrip()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .cosmoCard()
    }

    private var metricsCard: some View {
        VStack(spacing: 16) {
            HStack {
                metric("Distance", formatDistance(tripTracker.currentDistanceMeters))
                metric("Durée", formatDuration(tripTracker.currentDuration))
                metric("Vitesse", String(format: "%.0f %@", convertedSpeed(tripTracker.currentSpeedKmh), speedUnit))
            }
        }
        .cosmoCard()
    }

    private var tripsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Historique local")
                .font(.headline)
            if appModel.trips.isEmpty {
                Text("Aucun trajet enregistré pour le moment.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(appModel.trips) { trip in
                    NavigationLink {
                        TripDetailView(trip: trip)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.headline)
                                Text("\(formatDistance(trip.distanceMeters)) · \(formatDuration(trip.durationSeconds))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            appModel.deleteTrip(trip)
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .cosmoCard()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var speedUnit: String {
        appModel.preferences.measurementUnit == .miles ? "mph" : "km/h"
    }

    private func convertedSpeed(_ kmh: Double) -> Double {
        appModel.preferences.measurementUnit == .miles ? kmh * 0.621371 : kmh
    }

    private func formatDistance(_ meters: Double) -> String {
        if appModel.preferences.measurementUnit == .miles {
            return String(format: "%.1f mi", meters / 1609.34)
        }
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000)
        }
        return String(format: "%.0f m", meters)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%dh %02d", h, m)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

struct TripDetailView: View {
    let trip: TripRecord

    private var region: MKCoordinateRegion {
        guard let first = trip.points.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }
        let lats = trip.points.map(\.latitude)
        let lons = trip.points.map(\.longitude)
        let minLat = lats.min() ?? first.latitude
        let maxLat = lats.max() ?? first.latitude
        let minLon = lons.min() ?? first.longitude
        let maxLon = lons.max() ?? first.longitude
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.005, (maxLat - minLat) * 1.4),
                longitudeDelta: max(0.005, (maxLon - minLon) * 1.4)
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Map {
                    if trip.points.count > 1 {
                        MapPolyline(coordinates: trip.points.map {
                            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                        })
                        .stroke(CosmoTheme.tripLine, lineWidth: 4)
                    }
                }
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Group {
                    labeled("Distance", String(format: "%.2f km", trip.distanceMeters / 1000))
                    labeled("Durée", formatDuration(trip.durationSeconds))
                    labeled("Vitesse moyenne", String(format: "%.1f km/h", trip.averageSpeedKmh))
                    labeled("Vitesse max", String(format: "%.1f km/h", trip.maxSpeedKmh))
                    labeled("Points GPS", "\(trip.points.count)")
                }
            }
            .padding(20)
        }
        .background(CosmoTheme.background.ignoresSafeArea())
        .navigationTitle("Détail trajet")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { _ = region }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
        .cosmoCard()
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}
