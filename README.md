# Application "Cosmo Connected" pour iOS **sans le site ni l’API** de l’éditeur d’origine

## Appareil concerné

Cosmo Ride, un éclairage arrière innovant pour les cyclistes souhaitant une technologie de pointe en matière de sécurité. Équipé de 4 modes de feux, d'un accéléromètre, d'une détection de chute (et d'un partage de trajets en temps réel), le COSMO RIDE vous assure une expérience de conduite sécurisée et connectée.

- Cosmo RIDE (lampe LED)
- Cosmo REMOTE (télécommande à 3 boutons)

![ride+remote.](./images/ride+remote.png)

## Pourquoi ce dépôt

Cosmo Connected, fabricant du feu arrière connecté Cosmo Ride, a été placée en liquidation judiciaire le 11 juin 2026 par le tribunal de commerce de Paris.

Fonctionnalités perdues :

- appairage de nouveaux équipements impossible
- suivi de trajets et alerte chute désactivés
- les appareils déjà appairés continuent toutefois de fonctionner

Il s'agit ici de mettre à disposition une **ré-écriture en Swift/SwiftUI** de l’application Android **Cosmo Connected 3.3.3**.
Cette **version pour iOS** est conçue pour fonctionner **sans le site ni l’API** de l’éditeur d’origine (`cosmoconnected.com` / `cosmo-api.cosmoconnected.com`).

NB : après ce travail, une version Android tierce a été signalée ici (non vérifiée) :

[![Cosmo Revived](./images/cosmoc-revived-lockup.png)](https://www.cosmoc-revived.fr/)

## Ouvrir le projet sur macOS

```bash
open "CosmoConnected.xcodeproj"
```

Puis dans Xcode : choisir un **iPhone physique** (Bluetooth requis pour les feux), sélectionner votre _Team_ de signature, et lancer Run.

## Fonctionnalités locales

- Appariement BLE Cosmo Ride / Ride Lite / Bike / Moto / télécommande
- Commandes feux (position, warning, clignotants), luminosité, freinage, extinction
- Alerte chute plein écran → appel 112 + SMS position via Messages
- Anges gardiens (max 3) stockés sur l’appareil
- Trajets GPS et statistiques locales
- Aucun compte, aucune dépendance cloud éditeur

Non repris (services éditeur disparus) : login cloud, Fusion+/assurance, sync trajets serveur, téléchargement firmware distant, FAQ/CGU cosmoconnected.com.

## Prérequis

- Xcode 15+ / iOS 17+
- iPhone réel pour tester le Bluetooth Cosmo

## Images

![doc](./images/doc.jpg)

![clignottant](./images/blink.webp)

---

## Notes de développeur

### Architecture du code

| Zone                        | Rôle                                                                |
| --------------------------- | ------------------------------------------------------------------- |
| `BLE/CosmoBleManager.swift` | CoreBluetooth : scan, connexion (max 2), notify, bridge Remote↔Ride |
| `BLE/CosmoCommands.swift`   | Payloads binaires (bike / moto / remote), dont bind `0x11`          |
| `BLE/BleUUIDs.swift`        | UUID GATT Cosmo (`B265…` Ride/Bike, `B365…` Remote)                 |
| `Models/DeviceModels.swift` | Modèles, `MACDiscovery`, états live                                 |
| `Services/AppModel.swift`   | Orchestration UI + persistance                                      |
| `Services/LocalStore.swift` | UserDefaults / stockage local (appareils, anges, trajets)           |

Référence protocole : APK Android **3.3.3** décompilée

### Deux modes Remote ↔ Ride

1. **Relais iPhone** — Ride + Remote connectés à l’app : les notifications `REMOTE_ACTION` sont renvoyées en commandes bike. Utile pour régler / diagnostiquer.
2. **Lien direct (bind matériel)** — l’app écrit la MAC du Ride dans la Remote (`REMOTE_COMMAND`, opcode `0x11`), puis déconnecte les deux. Ensuite la Remote pilote le Ride **sans téléphone**.

Le bouton **« Appairer Remote et Ride »** déclenche uniquement le mode 2 (pas de bind automatique à chaque connexion).

### MAC sur iOS (point critique)

Android lit `BluetoothDevice.getAddress()` au **scan**. iOS n’expose pas l’adresse BLE système (UUID CoreBluetooth ≠ MAC).

Source iOS : **Manufacturer Data** du Ride :

- Company ID : `<BC62>` (little-endian `0xBC62` = Ride / Ride Lite)
- Exemple nRF Connect : `B3 BA F1 C9 DF C9 21`
- MAC retenue : **6 premiers octets** → `B3:BA:F1:C9:DF:C9`
- Payload bind validé : **`[11 B3 BA F1 C9 DF C9]`** (même ordre d’octets, **sans** inversion)

Ne pas confondre avec l’endianness du SDK Android (qui inverse parfois selon `getAddress()`) : pour cette app, le wire format ci-dessus est la référence terrain.

### Actions Remote (UI)

La caractéristique action peut envoyer l’enum (`1`/`2`/`3`) **ou** des opcodes bike :

| Octet                 | Signification            |
| --------------------- | ------------------------ |
| `0x11` / `2`          | Clignotant droit         |
| `0x12` / `1`          | Clignotant gauche        |
| `0x13` / `0x14` / `3` | Warning (bouton central) |

Parsing : `RemoteAction.fromPayload(_:)`.

### BLE / UX à connaître

- Tester sur **device réel** (le simulateur n’a pas de BLE Cosmo).
- Jusqu’à **2** périphériques connectés en parallèle.
- Après un bind réussi, reconnecter Ride + Remote à l’app ne doit **pas** relancer le bind (sinon déconnexion forcée).
- Extinction longue (bouton central ~3 s) : les deux peuvent s’éteindre ; la Remote peut exiger un retour en mode appairage (2 flèches) pour se reconnecter à l’app.
- Logs Xcode du type `PointerUI` / `cannot add handler` : bruit simulateur / système, hors app.

### Persistance locale

Appareils enregistrés (UUID CoreBluetooth + MAC Manufacturer Data si connue), anges gardiens et trajets : tout reste sur l’iPhone. Changer d’iPhone = rescan / ré-appairage.
