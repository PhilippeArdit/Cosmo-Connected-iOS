import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var ble: CosmoBleManager
    @State private var manualMAC = ""
    @State private var selectedCandidateMAC: String = ""

    private var active: ConnectedCosmoDevice? { ble.selectedConnection }
    private var connectedDevices: [ConnectedCosmoDevice] {
        ble.connections.filter { $0.connectionState == .connected }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    connectionCard
                    if let active, active.connectionState == .connected {
                        if active.isRemote {
                            remotePairingCard(for: active)
                        } else {
                            controlsCard(for: active)
                            configCard(for: active)
                            if active.isLight {
                                lightMACCard(for: active)
                            }
                        }
                    } else {
                        emptyCard
                    }
                    beforeYouGoCard
                }
                .padding(20)
            }
            .background(CosmoTheme.background.ignoresSafeArea())
            .navigationTitle("Cosmo Connected")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Label(ble.bluetoothReady ? "BT OK" : "BT off", systemImage: ble.bluetoothReady ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(ble.bluetoothReady ? CosmoTheme.success : .secondary)
                }
            }
        }
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if connectedDevices.isEmpty {
                Text("Aucun appareil")
                    .font(.title2.bold())
                    .foregroundStyle(CosmoTheme.primaryText)
                Text(statusText)
                    .foregroundStyle(.secondary)
            } else {
                Text(connectedDevices.count == 1 ? "1 appareil connecté" : "\(connectedDevices.count) appareils connectés")
                    .font(.title2.bold())
                    .foregroundStyle(CosmoTheme.primaryText)

                if connectedDevices.count > 1 {
                    Picker("Appareil", selection: Binding(
                        get: { ble.selectedPeripheralID ?? connectedDevices[0].peripheralID },
                        set: { ble.select($0) }
                    )) {
                        ForEach(connectedDevices) { device in
                            Text(shortLabel(for: device)).tag(device.peripheralID)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                ForEach(connectedDevices) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.displayName)
                                .font(.headline)
                                .foregroundStyle(CosmoTheme.primaryText)
                            Text(device.model.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        batteryBadge(for: device)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(device.peripheralID == active?.peripheralID
                                  ? CosmoTheme.controlActive.opacity(0.15)
                                  : CosmoTheme.controlIdle)
                    )
                    .onTapGesture { ble.select(device.peripheralID) }
                }
            }

            if let message = ble.lastStatusMessage, !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let error = ble.lastError, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(CosmoTheme.danger)
            }
        }
        .cosmoCard()
    }

    /// Hardware bind is mandatory on Cosmo Remote — LEDs keep blinking until opcode 0x11 succeeds.
    private func remotePairingCard(for device: ConnectedCosmoDevice) -> some View {
        let light = ble.connectedLights.first
        // Always prefer Manufacturer Data MAC (e.g. B3:BA:F1:C9:DF:C9), never a reversed leftover.
        let resolvedMAC = light?.bluetoothMAC
            ?? CosmoCommands.Remote.normalizeMAC(manualMAC)
            ?? CosmoCommands.Remote.normalizeMAC(selectedCandidateMAC)

        return VStack(alignment: .leading, spacing: 16) {
            Text("Appairage télécommande")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)

            Text("Usage normal : connectez Ride et/ou Remote à l’app (relais, réglages). Le bouton ci‑dessous établit le lien direct Remote↔Ride (écriture MAC puis déconnexion).")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                stepRow(1, "Remote en appairage (2 flèches, 3 LED) + Ride connecté")
                stepRow(2, "« Appairer Remote et Ride » → bind 0x11 puis déconnexion")
                stepRow(3, "Remote contrôle Ride sans téléphone")
                stepRow(4, "Ensuite vous pouvez reconnecter les deux à l’app sans re-binder")
            }

            if let light {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MAC du Ride « \(light.displayName) »")
                        .font(.subheadline.weight(.semibold))

                    if let mac = light.bluetoothMAC {
                        HStack {
                            Text(mac)
                                .font(.body.monospaced().weight(.semibold))
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(CosmoTheme.success)
                        }
                        Text("6 premiers octets du Manufacturer Data (bind : 11 + ces octets)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("MAC pas encore lue — scan Manufacturer Data en cours. Gardez le Ride allumé à proximité.")
                            .font(.caption)
                            .foregroundStyle(CosmoTheme.danger)
                        Button("Relancer la lecture MAC") {
                            ble.harvestMACFromAdvertisingIfNeeded()
                        }
                        .buttonStyle(.bordered)
                    }

                    if let hex = light.manufacturerPayloadHex {
                        Text("Manufacturer payload : \(hex)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    TextField("MAC manuelle (secours) AA:BB:CC:DD:EE:FF", text: $manualMAC)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .onChange(of: manualMAC) { _, newValue in
                            selectedCandidateMAC = newValue
                        }
                }
                .padding(12)
                .background(CosmoTheme.controlIdle)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text("Connectez d’abord le Cosmo Ride dans l’onglet Mes Cosmo.")
                    .foregroundStyle(CosmoTheme.danger)
            }

            Button {
                guard let light else { return }
                if let mac = resolvedMAC {
                    appModel.updateSavedMAC(mac, for: light.peripheralID)
                }
                let ok = ble.bindRemoteToLight(
                    remoteID: device.peripheralID,
                    lightID: light.peripheralID,
                    lightMACOverride: resolvedMAC
                )
                if ok {
                    if let index = appModel.savedDevices.firstIndex(where: { $0.peripheralID == device.peripheralID }) {
                        appModel.savedDevices[index].boundLightPeripheralID = light.peripheralID
                        LocalStore.saveDevices(appModel.savedDevices)
                    }
                }
            } label: {
                Label("Appairer Remote et Ride", systemImage: "link.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(CosmoTheme.controlActive)
            .disabled(light == nil || resolvedMAC == nil)

            if device.liveState.isBoundToLight || appModel.savedDevices.contains(where: {
                $0.peripheralID == device.peripheralID && $0.boundLightPeripheralID != nil
            }) {
                Text("Lien direct déjà enregistré. Reconnecter les deux à l’app ne relance plus le bind. Ré-appairer seulement pour changer de Ride.")
                    .font(.footnote)
                    .foregroundStyle(CosmoTheme.accent)
            }

            if let status = ble.lastStatusMessage, !status.isEmpty {
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Relais iPhone (pendant que les deux sont connectés)")
                    .font(.subheadline.weight(.semibold))
                Text("Dernière action reçue : \(device.liveState.remoteAction.displayLabel(rawByte: device.liveState.lastRemoteActionByte))")
                    .font(.caption)
                if let raw = device.liveState.lastRemoteActionByte {
                    Text(String(format: "Octet brut : 0x%02X", raw))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            Button("Éteindre la télécommande", role: .destructive) {
                ble.powerOff(for: device.peripheralID)
            }
        }
        .cosmoCard()
        .onAppear {
            syncMACFields(from: light)
            if light?.bluetoothMAC == nil {
                ble.harvestMACFromAdvertisingIfNeeded()
            }
            if appModel.savedDevices.contains(where: {
                $0.peripheralID == device.peripheralID && $0.boundLightPeripheralID != nil
            }) {
                ble.markRemoteAlreadyBound(device.peripheralID)
            }
        }
        .onChange(of: light?.bluetoothMAC) { _, newMAC in
            guard let newMAC, let light else { return }
            selectedCandidateMAC = newMAC
            manualMAC = newMAC
            appModel.updateSavedMAC(newMAC, for: light.peripheralID)
        }
    }

    private func syncMACFields(from light: ConnectedCosmoDevice?) {
        guard let mac = light?.bluetoothMAC else { return }
        selectedCandidateMAC = mac
        manualMAC = mac
    }

    private func lightMACCard(for device: ConnectedCosmoDevice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Adresse MAC (Manufacturer Data)")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)
            Text("Lue dans l’advertising BLE du Ride (6 octets après l’ID fabricant BC62). Utilisée pour binder la télécommande.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let mac = device.bluetoothMAC {
                LabeledContent("MAC", value: mac)
                    .font(.body.monospaced())
            }
            if let hex = device.manufacturerPayloadHex {
                Text("Payload : \(hex)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            if device.bluetoothMAC == nil {
                Text("Pas encore de Manufacturer Data. Relancez un scan ou gardez le Ride allumé à proximité.")
                    .font(.caption)
                    .foregroundStyle(CosmoTheme.danger)
                Button("Lire la MAC maintenant") {
                    ble.harvestMACFromAdvertisingIfNeeded()
                }
                .buttonStyle(.bordered)
            }
        }
        .cosmoCard()
        .onAppear {
            if device.bluetoothMAC == nil {
                ble.harvestMACFromAdvertisingIfNeeded()
            }
        }
    }

    private func controlsCard(for device: ConnectedCosmoDevice) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Commandes · \(device.displayName)")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                controlButton("Feu de position", systemImage: "lightbulb.fill", active: device.liveState.positionLightOn) {
                    ble.setPositionLight(!device.liveState.positionLightOn, for: device.peripheralID)
                }
                controlButton("Warning", systemImage: "exclamationmark.triangle.fill", active: device.liveState.warningOn) {
                    ble.setWarning(!device.liveState.warningOn, for: device.peripheralID)
                }
                controlButton("Clignotant G", systemImage: "arrow.left.circle.fill", active: device.liveState.turnSignal == .left) {
                    ble.setTurnSignal(device.liveState.turnSignal == .left ? .off : .left, for: device.peripheralID)
                }
                controlButton("Clignotant D", systemImage: "arrow.right.circle.fill", active: device.liveState.turnSignal == .right) {
                    ble.setTurnSignal(device.liveState.turnSignal == .right ? .off : .right, for: device.peripheralID)
                }
            }

            if device.liveState.isCrash {
                Button("Arrêter l’alerte chute") {
                    appModel.crashSourcePeripheralID = device.peripheralID
                    appModel.dismissCrash(stopDevice: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(CosmoTheme.danger)
            }

            Button("Éteindre cet appareil", role: .destructive) {
                ble.powerOff(for: device.peripheralID)
            }
        }
        .cosmoCard()
    }

    private func configCard(for device: ConnectedCosmoDevice) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Réglages · \(device.displayName)")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)

            if device.model.family == .bike {
                Toggle("Freinage auto", isOn: Binding(
                    get: { device.liveState.brakeEnabled },
                    set: { ble.setBrakeEnabled($0, for: device.peripheralID) }
                ))
                Toggle("Luminosité auto", isOn: Binding(
                    get: { device.liveState.autoBrightness },
                    set: { ble.setAutoBrightness($0, for: device.peripheralID) }
                ))
                VStack(alignment: .leading) {
                    Text("Luminosité \(device.liveState.brightness)%")
                    Slider(
                        value: Binding(
                            get: { Double(device.liveState.brightness) },
                            set: { ble.setBrightness(Int($0), for: device.peripheralID) }
                        ),
                        in: 0...100,
                        step: 25
                    )
                }
                Picker("Extinction auto", selection: Binding(
                    get: { device.liveState.sleepDelayMinutes },
                    set: { ble.setSleepDelay(minutes: $0, for: device.peripheralID) }
                )) {
                    ForEach(AutoOffDelay.allCases) { delay in
                        Text(delay.label).tag(delay.rawValue)
                    }
                }
            }

            if device.model.family == .moto {
                Picker("Profil frein", selection: Binding(
                    get: { device.liveState.brakeProfile },
                    set: { ble.setBrakeProfile($0, for: device.peripheralID) }
                )) {
                    ForEach(BrakeProfile.allCases) { profile in
                        Text(profile.label).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .cosmoCard()
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Commencer")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)
            Text("1) Connectez le Ride (MAC lue auto via Manufacturer Data) · 2) Remote en appairage (2 flèches, 2 s) · 3) Connectez la remote — le bind 0x11 part automatiquement.")
                .foregroundStyle(.secondary)
            Button("Rechercher un appareil") {
                appModel.selectedTab = .devices
            }
            .buttonStyle(.borderedProminent)
            .tint(CosmoTheme.controlActive)
        }
        .cosmoCard()
    }

    private var beforeYouGoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Avant de partir")
                .font(.headline)
                .foregroundStyle(CosmoTheme.primaryText)
            checklistRow("Bluetooth", ok: ble.bluetoothReady)
            checklistRow("Feu connecté", ok: !ble.connectedLights.isEmpty)
            checklistRow("Remote liée (bind)", ok: ble.connectedRemotes.contains(where: \.liveState.isBoundToLight))
            checklistRow("Ange gardien", ok: !appModel.angels.isEmpty)
            Button("Lancer un trajet") {
                appModel.selectedTab = .go
            }
            .buttonStyle(.borderedProminent)
            .tint(CosmoTheme.controlActive)
        }
        .cosmoCard()
    }

    private func stepRow(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n).")
                .font(.caption.weight(.bold))
                .foregroundStyle(CosmoTheme.controlActive)
            Text(text)
                .font(.caption)
                .foregroundStyle(CosmoTheme.primaryText)
        }
    }

    private func shortLabel(for device: ConnectedCosmoDevice) -> String {
        switch device.model {
        case .remote: return "REMOTE"
        case .ride, .rideLite: return "RIDE"
        case .moto: return "MOTO"
        case .bike: return "BIKE"
        case .vision: return "VISION"
        }
    }

    private func batteryBadge(for device: ConnectedCosmoDevice) -> some View {
        HStack(spacing: 6) {
            Image(systemName: batterySymbol(for: device.liveState.battery))
            if device.isRemote && device.liveState.battery > 0 && device.liveState.battery <= 20 {
                Text("Faible").fontWeight(.semibold)
            } else {
                Text("\(device.liveState.battery)%").fontWeight(.semibold)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(CosmoTheme.accent.opacity(0.2))
        .clipShape(Capsule())
    }

    private func batterySymbol(for level: Int) -> String {
        switch level {
        case 80...100: return "battery.100"
        case 50..<80: return "battery.75"
        case 20..<50: return "battery.50"
        default: return "battery.25"
        }
    }

    private var statusText: String {
        if ble.connections.contains(where: { $0.connectionState == .connecting }) {
            return "Connexion…"
        }
        return "Déconnecté"
    }

    private func controlButton(_ title: String, systemImage: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.title2)
                Text(title)
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .foregroundStyle(active ? Color.white : CosmoTheme.primaryText)
            .background(active ? CosmoTheme.controlActive : CosmoTheme.controlIdle)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func checklistRow(_ title: String, ok: Bool) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? CosmoTheme.success : CosmoTheme.danger)
            Text(title)
                .foregroundStyle(CosmoTheme.primaryText)
            Spacer()
        }
    }
}
