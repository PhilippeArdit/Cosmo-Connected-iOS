import SwiftUI
import ContactsUI

struct AngelsView: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var showEditor = false
    @State private var editingAngel: GuardianAngel?
    @State private var showContactPicker = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Ajoutez jusqu’à 3 anges gardiens. Les contacts restent sur cet iPhone : aucun serveur Cosmo n’est utilisé.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }

                Section("Anges gardiens") {
                    if appModel.angels.isEmpty {
                        Text("Aucun ange pour le moment.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appModel.angels) { angel in
                            Button {
                                editingAngel = angel
                                showEditor = true
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(angel.name)
                                        .font(.headline)
                                        .foregroundStyle(CosmoTheme.primaryText)
                                    Text(angel.phone)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    HStack {
                                        if angel.notifyOnCrash {
                                            Label("Chute", systemImage: "exclamationmark.bubble.fill")
                                        }
                                        if angel.shareTrip {
                                            Label("Trajet", systemImage: "location.fill")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(CosmoTheme.primaryText.opacity(0.7))
                                }
                            }
                        }
                        .onDelete { indexSet in
                            indexSet.map { appModel.angels[$0] }.forEach(appModel.deleteAngel)
                        }
                    }
                }

                if appModel.angels.count < 3 {
                    Section {
                        Button {
                            editingAngel = GuardianAngel(name: "", phone: "")
                            showEditor = true
                        } label: {
                            Label("Ajouter manuellement", systemImage: "plus")
                        }
                        Button {
                            showContactPicker = true
                        } label: {
                            Label("Depuis Contacts", systemImage: "person.crop.circle.badge.plus")
                        }
                    }
                }
            }
            .navigationTitle("Anges gardiens")
            .sheet(isPresented: $showEditor) {
                if let angel = editingAngel {
                    AngelEditorView(angel: angel) { saved in
                        appModel.saveAngel(saved)
                        showEditor = false
                    }
                }
            }
            .sheet(isPresented: $showContactPicker) {
                ContactPickerView { name, phone in
                    appModel.saveAngel(GuardianAngel(name: name, phone: phone))
                    showContactPicker = false
                }
            }
        }
    }
}

struct AngelEditorView: View {
    @State var angel: GuardianAngel
    var onSave: (GuardianAngel) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nom", text: $angel.name)
                TextField("Téléphone", text: $angel.phone)
                    .keyboardType(.phonePad)
                Toggle("Alerte en cas de chute", isOn: $angel.notifyOnCrash)
                Toggle("Partage de trajet", isOn: $angel.shareTrip)
            }
            .navigationTitle("Ange gardien")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        onSave(angel)
                    }
                    .disabled(angel.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              angel.phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct ContactPickerView: UIViewControllerRepresentable {
    var onPick: (String, String) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return picker
    }

    func updateUIViewController(_ uiViewController: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String, String) -> Void

        init(onPick: @escaping (String, String) -> Void) {
            self.onPick = onPick
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = CNContactFormatter.string(from: contact, style: .fullName) ?? "Contact"
            let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
            onPick(name, phone)
        }
    }
}
