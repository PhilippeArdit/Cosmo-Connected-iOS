import SwiftUI

struct DevicesView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var ble: CosmoBleManager
    @State private var showScanner = false
    @State private var renameText = ""
    @State private var deviceToRename: SavedCosmoDevice?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("Slots BLE", systemImage: "link")
                        Spacer()
                        Text("\(ble.connectedCount)/\(CosmoBleManager.maxConnections)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } footer: {
                    Text("Deux appareils Cosmo peuvent rester connectés en même temps (ex. feu + télécommande).")
                }

                if !appModel.savedDevices.isEmpty {
                    Section("Appareils enregistrés") {
                        ForEach(appModel.savedDevices) { device in
                            deviceRow(device)
                        }
                        .onDelete { indexSet in
                            indexSet.map { appModel.savedDevices[$0] }.forEach(appModel.removeDevice)
                        }
                    }
                }

                Section {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Apparier un Cosmo", systemImage: "plus.circle.fill")
                    }
                    .disabled(ble.connectedCount >= CosmoBleManager.maxConnections && !showScanner)
                } footer: {
                    Text("Fonctionne hors ligne via Bluetooth. Aucun compte Cosmo Connected n’est requis.")
                }

                if let error = ble.lastError, !error.isEmpty {
                    Section("Diagnostic") {
                        Text(error)
                            .foregroundStyle(CosmoTheme.danger)
                        Button("Effacer") { ble.lastError = nil }
                    }
                }
            }
            .navigationTitle("Mes Cosmo")
            .sheet(isPresented: $showScanner) {
                DeviceScannerView()
                    .environmentObject(appModel)
                    .environmentObject(ble)
            }
            .alert("Renommer", isPresented: Binding(
                get: { deviceToRename != nil },
                set: { if !$0 { deviceToRename = nil } }
            )) {
                TextField("Nom", text: $renameText)
                Button("Enregistrer") {
                    if let device = deviceToRename {
                        ble.rename(renameText, for: device.peripheralID)
                        if let index = appModel.savedDevices.firstIndex(where: { $0.id == device.id }) {
                            appModel.savedDevices[index].name = renameText
                            LocalStore.saveDevices(appModel.savedDevices)
                        }
                    }
                    deviceToRename = nil
                }
                Button("Annuler", role: .cancel) { deviceToRename = nil }
            }
        }
    }

    @ViewBuilder
    private func deviceRow(_ device: SavedCosmoDevice) -> some View {
        let connected = ble.isConnected(device.peripheralID)
        let connecting = ble.connection(for: device.peripheralID)?.connectionState == .connecting

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.headline)
                        .foregroundStyle(CosmoTheme.primaryText)
                    Text(device.model.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let mac = device.bluetoothMAC {
                        Text(mac)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    } else if device.model.family == .bike {
                        Text("MAC en attente (Manufacturer Data)")
                            .font(.caption2)
                            .foregroundStyle(CosmoTheme.accent)
                    }
                }
                Spacer()
                if connected {
                    Text("Connecté")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CosmoTheme.success.opacity(0.15))
                        .foregroundStyle(CosmoTheme.success)
                        .clipShape(Capsule())
                } else if connecting {
                    Text("Connexion…")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                if connected {
                    Button("Déconnecter") { ble.disconnect(device.peripheralID) }
                    Button("Commander") { ble.select(device.peripheralID); appModel.selectedTab = .home }
                } else {
                    Button("Connecter") { ble.connect(saved: device) }
                        .disabled(
                            !device.model.isSupported
                            || !ble.bluetoothReady
                            || ble.connectedCount >= CosmoBleManager.maxConnections
                        )
                }
                Button("Renommer") {
                    renameText = device.name
                    deviceToRename = device
                }
                .disabled(!connected)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }
}

struct DeviceScannerView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var ble: CosmoBleManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Connectés : \(ble.connectedCount)/\(CosmoBleManager.maxConnections)")
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(ble.scannedDevices.filter(\.model.isSupported)) { device in
                        let alreadyConnected = ble.isConnected(device.peripheralID)
                        Button {
                            guard !alreadyConnected else {
                                dismiss()
                                return
                            }
                            guard ble.connectedCount < CosmoBleManager.maxConnections else {
                                ble.lastError = "Deux appareils Cosmo maximum. Déconnectez-en un pour en ajouter un autre."
                                return
                            }
                            appModel.addOrUpdateDevice(from: device)
                            ble.connect(to: device)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name)
                                        .foregroundStyle(CosmoTheme.primaryText)
                                    Text(device.model.displayName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let mac = device.bluetoothMAC {
                                        Text("MAC \(mac)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(CosmoTheme.success)
                                    } else if device.model.family == .bike {
                                        Text("MAC non lue (pas encore de Manufacturer Data)")
                                            .font(.caption2)
                                            .foregroundStyle(CosmoTheme.accent)
                                    }
                                }
                                Spacer()
                                if alreadyConnected {
                                    Text("Déjà connecté")
                                        .font(.caption)
                                        .foregroundStyle(CosmoTheme.success)
                                } else {
                                    Text("\(device.rssi) dBm")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(!alreadyConnected && ble.connectedCount >= CosmoBleManager.maxConnections)
                    }

                    let unsupported = ble.scannedDevices.filter { !$0.model.isSupported }
                    if !unsupported.isEmpty {
                        ForEach(unsupported) { device in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(device.name)
                                Text("Cosmo Vision n’est pas pris en charge ici.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(ble.isScanning ? "Recherche en cours…" : "Appareils trouvés")
                } footer: {
                    Text("Approchez le Cosmo, allumez-le, puis sélectionnez-le. Pour un Ride, la MAC publique est lue dans le Manufacturer Data (ex. B3:BA:F1:C9:DF:C9) — indispensable pour lier la télécommande.")
                }
            }
            .navigationTitle("Appariement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") {
                        ble.stopScan()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(ble.isScanning ? "Stop" : "Scanner") {
                        if ble.isScanning {
                            ble.stopScan()
                        } else {
                            ble.startScan()
                        }
                    }
                }
            }
            .onAppear { ble.startScan() }
            .onDisappear { ble.stopScan() }
        }
    }
}
