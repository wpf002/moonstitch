import SwiftData
import SwiftUI

struct KidsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Kid.createdAt) private var kids: [Kid]
    @State private var editing: Kid?
    @State private var adding = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(kids) { kid in
                    Button { editing = kid } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(kid.name).font(Typeface.ui(.headline, weight: .semibold))
                            Text(summary(kid)).font(Typeface.ui(.subheadline)).foregroundStyle(Palette.haze)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Palette.dusk)
                }
                .onDelete { offsets in
                    for kid in offsets.map({ kids[$0] }) { context.delete(kid) }
                }

                Section {
                    Text("Names stay on this phone. The story server only gets age, pronoun and interests.")
                        .font(Typeface.ui(.footnote))
                        .foregroundStyle(Palette.haze)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(NightBackground())
            .navigationTitle("Kids")
            .toolbar {
                Button { adding = true } label: { Label("Add Kid", systemImage: "plus") }
            }
            .sheet(item: $editing) { KidEditorView(kid: $0) }
            .sheet(isPresented: $adding) { KidEditorView(kid: nil) }
        }
    }

    private func summary(_ kid: Kid) -> String {
        var parts = ["Age \(kid.ageYears)"]
        if !kid.interests.isEmpty { parts.append(kid.interests.joined(separator: ", ")) }
        if let name = kid.sidekickName, !name.isEmpty { parts.append("with \(name)") }
        return parts.joined(separator: " · ")
    }
}

struct KidEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let kid: Kid?

    @State private var name = ""
    @State private var age = 5
    @State private var pronoun: Pronoun = .they
    @State private var interests: [String] = []
    @State private var newInterest = ""
    @State private var sidekickKind = ""
    @State private var sidekickName = ""

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var sidekickOK: Bool {
        let kind = sidekickKind.trimmingCharacters(in: .whitespaces)
        return kind.isEmpty || InputRules.isPlainWords(kind)
    }
    private var canSave: Bool { !trimmedName.isEmpty && trimmedName.count <= 40 && sidekickOK }

    var body: some View {
        NavigationStack {
            Form {
                Section("Who's Listening") {
                    TextField("First Name", text: $name)
                        .textContentType(.givenName)
                        .autocorrectionDisabled()
                    Stepper("Age \(age)", value: $age, in: 2...10)
                    Picker("Pronouns", selection: $pronoun) {
                        ForEach(Pronoun.allCases) { Text($0.label).tag($0) }
                    }
                }
                .listRowBackground(Palette.dusk)

                Section {
                    ForEach(interests, id: \.self) { Text($0) }
                        .onDelete { interests.remove(atOffsets: $0) }
                    if interests.count < 5 {
                        HStack {
                            TextField("Rockets, Cats, Puddles…", text: $newInterest)
                                .onSubmit(addInterest)
                            Button("Add", action: addInterest)
                                .disabled(!InputRules.isPlainWords(newInterest))
                        }
                    }
                } header: {
                    Text("Loves")
                } footer: {
                    Text("Up to five. Plain words only.")
                }
                .listRowBackground(Palette.dusk)

                Section {
                    TextField("Kind (Dog, Stuffed Bunny)", text: $sidekickKind)
                    TextField("Name", text: $sidekickName)
                        .disabled(sidekickKind.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Sidekick")
                } footer: {
                    Text(sidekickOK ? "Optional. A pet or favorite toy who joins every story." : "Use plain words for the kind.")
                        .foregroundStyle(sidekickOK ? Palette.haze : Palette.ember)
                }
                .listRowBackground(Palette.dusk)
            }
            .scrollContentBackground(.hidden)
            .background(NightBackground())
            .navigationTitle(kid == nil ? "Add Kid" : "Edit Kid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            .onAppear(perform: load)
        }
    }

    private func addInterest() {
        let t = newInterest.trimmingCharacters(in: .whitespaces)
        guard InputRules.isPlainWords(t), interests.count < 5,
              !interests.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
        interests.append(t)
        newInterest = ""
    }

    private func load() {
        guard let kid else { return }
        name = kid.name
        age = kid.ageYears
        pronoun = kid.pronoun
        interests = kid.interests
        sidekickKind = kid.sidekickKind ?? ""
        sidekickName = kid.sidekickName ?? ""
    }

    private func save() {
        let kind = sidekickKind.trimmingCharacters(in: .whitespaces)
        let sName = sidekickName.trimmingCharacters(in: .whitespaces)
        let target = kid ?? Kid(name: trimmedName, ageYears: age, pronoun: pronoun)
        target.name = trimmedName
        target.ageYears = age
        target.pronoun = pronoun
        target.interests = interests
        target.sidekickKind = kind.isEmpty ? nil : kind
        target.sidekickName = kind.isEmpty || sName.isEmpty ? nil : sName
        if kid == nil { context.insert(target) }
        dismiss()
    }
}
