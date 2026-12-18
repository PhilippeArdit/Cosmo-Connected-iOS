import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var ble: CosmoBleManager
    @EnvironmentObject private var tripTracker: TripTracker
    @State private var page = 0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [CosmoTheme.ink, CosmoTheme.ink.opacity(0.85), Color(red: 0.18, green: 0.34, blue: 0.40)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()
                Image(systemName: pageIcon)
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(CosmoTheme.accent)
                    .symbolEffect(.pulse, options: .repeating, isActive: page == 0)

                Text("Cosmo Connected")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text(pageTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(pageSubtitle)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                Spacer()

                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? CosmoTheme.accent : .white.opacity(0.35))
                            .frame(width: index == page ? 28 : 8, height: 8)
                    }
                }

                Button(action: advance) {
                    Text(page == 2 ? "Continuer sans compte" : "Suivant")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(CosmoTheme.accent)
                        .foregroundStyle(CosmoTheme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }

    private var pageIcon: String {
        switch page {
        case 0: return "light.beacon.max.fill"
        case 1: return "map.fill"
        default: return "person.3.fill"
        }
    }

    private var pageTitle: String {
        switch page {
        case 0: return "Roulez en sécurité"
        case 1: return "Suivez vos trajets"
        default: return "Anges gardiens locaux"
        }
    }

    private var pageSubtitle: String {
        switch page {
        case 0:
            return "Contrôlez vos feux Cosmo (Ride, Moto, télécommande) en Bluetooth, sans serveur distant."
        case 1:
            return "Enregistrez distance, vitesse et parcours directement sur l’iPhone."
        default:
            return "Ajoutez jusqu’à 3 contacts d’urgence. En cas de chute détectée, envoyez votre position par SMS depuis l’appareil."
        }
    }

    private func advance() {
        if page < 2 {
            withAnimation { page += 1 }
        } else {
            tripTracker.requestAuthorization()
            appModel.completeOnboarding()
        }
    }
}
