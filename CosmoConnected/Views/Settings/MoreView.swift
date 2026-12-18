import SwiftUI

struct MoreView: View {
    @EnvironmentObject private var appModel: AppModel

    private var weekDistance: Double {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return appModel.trips.filter { $0.startedAt >= start }.map(\.distanceMeters).reduce(0, +)
    }

    private var monthDistance: Double {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        return appModel.trips.filter { $0.startedAt >= start }.map(\.distanceMeters).reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Statistiques locales") {
                    LabeledContent("Trajets", value: "\(appModel.trips.count)")
                    LabeledContent("7 derniers jours", value: String(format: "%.1f km", weekDistance / 1000))
                    LabeledContent("30 derniers jours", value: String(format: "%.1f km", monthDistance / 1000))
                }

                Section("Profil local") {
                    TextField("Prénom / pseudo", text: $appModel.preferences.riderName)
                        .onChange(of: appModel.preferences.riderName) { _, _ in
                            appModel.savePreferences()
                        }
                    Picker("Unités", selection: $appModel.preferences.measurementUnit) {
                        ForEach(MeasurementUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .onChange(of: appModel.preferences.measurementUnit) { _, _ in
                        appModel.savePreferences()
                    }
                }

                Section("À propos") {
                    LabeledContent("Application", value: "Cosmo Connected iOS")
                    LabeledContent("Base Android", value: "3.3.3")
                    LabeledContent("Mode", value: "Hors ligne / local")
                    Text("Cette version fonctionne sans le site ni l’API de l’éditeur d’origine (cosmoconnected.com), devenus indisponibles. Les données restent sur l’appareil.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Produits pris en charge") {
                    ForEach([CosmoDeviceModel.ride, .rideLite, .bike, .moto, .remote], id: \.self) { model in
                        Text(model.displayName)
                    }
                    Text("Cosmo Vision : non pris en charge")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Plus")
        }
    }
}
