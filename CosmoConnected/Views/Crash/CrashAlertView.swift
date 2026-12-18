import SwiftUI
import MessageUI
import CoreLocation

struct CrashAlertView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var ble: CosmoBleManager
    @State private var countdown = 30
    @State private var timer: Timer?
    @State private var showMailComposer = false
    @State private var currentLocation: CLLocationCoordinate2D?
    @State private var locationManager = CLLocationManager()

    var body: some View {
        ZStack {
            CosmoTheme.danger.ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()
                if #available(iOS 18.0, *) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, options: .repeating)
                } else {
                    // Fallback on earlier versions
                };if #available(iOS 18.0, *) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, options: .repeating)
                } else {
                    // Fallback on earlier versions
                };if #available(iOS 18.0, *) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, options: .repeating)
                } else {
                    // Fallback on earlier versions
                }

                Text("Accident détecté")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)

                Text("Envoi automatique dans \(countdown)s")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.9))

                Text("Vos anges gardiens peuvent être prévenus par SMS depuis cet iPhone. Aucun serveur distant n’est contacté.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 28)

                Spacer()

                VStack(spacing: 12) {
                    Button {
                        callEmergency()
                    } label: {
                        Text("APPELER LE 112")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.white)
                            .foregroundStyle(CosmoTheme.danger)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button {
                        sendPosition()
                    } label: {
                        Text("ENVOYER MA POSITION")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.white.opacity(0.18))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button("Fausse alerte") {
                        timer?.invalidate()
                        appModel.dismissCrash(stopDevice: true)
                    }
                    .foregroundStyle(.white)
                    .padding(.top, 8)
                }
                .padding(24)
            }
        }
        .onAppear(perform: start)
        .onDisappear { timer?.invalidate() }
        .sheet(isPresented: $showMailComposer) {
            MessageComposeView(
                recipients: appModel.angels.filter(\.notifyOnCrash).map(\.phone),
                body: appModel.crashSMSBody(latitude: currentLocation?.latitude, longitude: currentLocation?.longitude)
            ) {
                showMailComposer = false
                appModel.dismissCrash(stopDevice: true)
            }
        }
    }

    private func start() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.requestLocation()
        // Approximate: take last known if available via a one-shot manager delegate would be better;
        // for crash UX we still allow SMS without exact fix.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                if countdown <= 1 {
                    timer?.invalidate()
                    sendPosition()
                } else {
                    countdown -= 1
                }
            }
        }
    }

    private func callEmergency() {
        if let url = URL(string: "tel://112") {
            UIApplication.shared.open(url)
        }
    }

    private func sendPosition() {
        timer?.invalidate()
        if MFMessageComposeViewController.canSendText(), !appModel.angels.filter(\.notifyOnCrash).isEmpty {
            showMailComposer = true
        } else {
            let body = appModel.crashSMSBody(latitude: currentLocation?.latitude, longitude: currentLocation?.longitude)
            let phones = appModel.angels.filter(\.notifyOnCrash).map(\.phone).joined(separator: ",")
            var components = URLComponents(string: "sms:")
            components?.queryItems = [URLQueryItem(name: "body", value: body)]
            if !phones.isEmpty {
                components = URLComponents(string: "sms:\(phones)")
                components?.queryItems = [URLQueryItem(name: "body", value: body)]
            }
            if let url = components?.url {
                UIApplication.shared.open(url)
            }
            appModel.dismissCrash(stopDevice: true)
        }
    }
}

struct MessageComposeView: UIViewControllerRepresentable {
    let recipients: [String]
    let body: String
    var onFinish: () -> Void

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = recipients
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            controller.dismiss(animated: true)
            onFinish()
        }
    }
}
