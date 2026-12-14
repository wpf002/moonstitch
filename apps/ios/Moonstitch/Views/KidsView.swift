import SwiftData
import SwiftUI

struct KidsView: View {
    @Query(sort: \Kid.createdAt) private var kids: [Kid]
    @State private var editing: Kid?
    @State private var adding = false
    @State private var showingPlus = false
    @State private var showingPrivacy = false
    @Environment(Account.self) private var account

    private var canAdd: Bool { account.canAddKid(currentCount: kids.count) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.m) {
                    ForEach(kids) { kid in
                        Button { editing = kid } label: { KidCard(kid: kid) }
                            .buttonStyle(PressableStyle())
                    }
                    if !canAdd, let max = account.me?.maxKids {
                        if account.isPlus {
                            Label("\(max) Kids Max", systemImage: "sparkles")
                                .font(Typeface.ui(.footnote, weight: .semibold))
                                .foregroundStyle(Palette.haze)
                                .padding(.top, Space.s)
                        } else {
                            PlusLink("Plus Adds Up to 4 Kids") { showingPlus = true }
                                .padding(.top, Space.s)
                        }
                    }
                    Button { showingPrivacy = true } label: {
                        Label("Names Stay on This Phone", systemImage: "lock.fill")
                            .font(Typeface.ui(.footnote, weight: .medium))
                            .foregroundStyle(Palette.haze)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Opens the privacy policy")
                    .padding(.top, Space.s)
                }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.s)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(NightBackground())
            .navigationTitle("Kids")
            .toolbar {
                Button { adding = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.night)
                        .frame(width: 36, height: 36)
                        .background(Palette.lamp, in: Circle())
                        .opacity(canAdd ? 1 : 0.4)
                }
                .disabled(!canAdd)
                .accessibilityLabel("Add Kid")
            }
            .sheet(item: $editing) { KidEditorView(kid: $0) }
            .sheet(isPresented: $adding) { KidEditorView(kid: nil) }
            .sheet(isPresented: $showingPlus) { PlusView() }
            .sheet(isPresented: $showingPrivacy) { PrivacyView() }
            .task { await account.refresh() }
        }
    }
}

private struct KidCard: View {
    let kid: Kid

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Monogram(name: kid.name, size: 56)
            VStack(alignment: .leading, spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kid.name).font(Typeface.title(22)).foregroundStyle(Palette.moon)
                    Text("Age \(kid.ageYears) · \(kid.pronoun.label)")
                        .font(Typeface.ui(.footnote, weight: .medium))
                        .foregroundStyle(Palette.haze)
                }
                if !kid.interests.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(kid.interests, id: \.self) { Chip(label: $0) }
                    }
                }
                if kid.hasSidekick {
                    Label(sidekickLine, systemImage: "pawprint.fill")
                        .font(Typeface.ui(.footnote, weight: .medium))
                        .foregroundStyle(Palette.lamp)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.haze)
                .padding(.top, Space.s)
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var sidekickLine: String {
        let kind = (kid.sidekickKind ?? "").capitalized
        guard let name = kid.sidekickName, !name.isEmpty else { return kind }
        return "\(name) the \(kind)"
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
    @State private var confirmingDelete = false
    @FocusState private var interestFocused: Bool

    private static let ages = 2...10
    private static let maxInterests = 5
    private static let maxNameLength = 40

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var trimmedKind: String { sidekickKind.trimmingCharacters(in: .whitespaces) }
    private var sidekickOK: Bool { trimmedKind.isEmpty || InputRules.isPlainWords(trimmedKind) }
    private var canSave: Bool { !trimmedName.isEmpty && trimmedName.count <= Self.maxNameLength && sidekickOK }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xxl) {
                    whoSection
                    lovesSection
                    sidekickSection
                    if kid != nil { deleteButton }
                }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.l)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NightBackground())
            .navigationTitle(kid == nil ? "Add Kid" : "Edit Kid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Palette.haze)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .font(Typeface.ui(.body, weight: .semibold))
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete \(trimmedName)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: deleteKid)
            } message: {
                Text("Their stories stay in the Library.")
            }
            .onAppear(perform: load)
        }
        .presentationBackground(Palette.night)
    }

    private var whoSection: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            SectionLabel("Who's Listening")
            VStack(alignment: .leading, spacing: Space.l) {
                field("First Name") {
                    TextField("", text: $name, prompt: Text("Maya").foregroundStyle(Palette.haze.opacity(0.6)))
                        .textContentType(.givenName)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    fieldLabel("Age")
                    HStack(spacing: Space.l) {
                        stepButton("minus", label: "Younger", disabled: age <= Self.ages.lowerBound) { age -= 1 }
                        Text("\(age)")
                            .font(Typeface.title(30))
                            .foregroundStyle(Palette.moon)
                            .monospacedDigit()
                            .frame(minWidth: 44)
                            .contentTransition(.numericText(value: Double(age)))
                            .accessibilityLabel("Age \(age)")
                        stepButton("plus", label: "Older", disabled: age >= Self.ages.upperBound) { age += 1 }
                    }
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    fieldLabel("Pronouns")
                    PillPicker(options: Pronoun.allCases, selection: $pronoun) { $0.label }
                }
            }
            .padding(Space.l)
            .card()
        }
    }

    private var lovesSection: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack {
                SectionLabel("Loves")
                Spacer()
                Text("\(interests.count) of \(Self.maxInterests)")
                    .font(Typeface.ui(.caption, weight: .medium))
                    .foregroundStyle(Palette.haze)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: Space.m) {
                if !interests.isEmpty {
                    FlowLayout(spacing: Space.s) {
                        ForEach(interests, id: \.self) { interest in
                            Chip(label: interest) { withAnimation(.snappy) { interests.removeAll { $0 == interest } } }
                        }
                    }
                }
                if interests.count < Self.maxInterests {
                    HStack(spacing: Space.s) {
                        input {
                            TextField("", text: $newInterest, prompt: Text("Rockets, Cats, Puddles").foregroundStyle(Palette.haze.opacity(0.6)))
                                .focused($interestFocused)
                                .submitLabel(.done)
                                .onSubmit(addInterest)
                        }
                        Button("Add", action: addInterest)
                            .font(Typeface.ui(.callout, weight: .semibold))
                            .foregroundStyle(Palette.night)
                            .frame(minWidth: 64, minHeight: 48)
                            .background(Palette.lamp, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .opacity(InputRules.isPlainWords(newInterest) ? 1 : 0.4)
                            .disabled(!InputRules.isPlainWords(newInterest))
                            .accessibilityHint("Plain words, 2 to 30 letters")
                    }
                }
            }
            .padding(Space.l)
            .card()
        }
    }

    private var sidekickSection: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            SectionLabel("Sidekick")
            VStack(alignment: .leading, spacing: Space.l) {
                field("Kind") {
                    TextField("", text: $sidekickKind, prompt: Text("Dog, Stuffed Bunny").foregroundStyle(Palette.haze.opacity(0.6)))
                        .autocorrectionDisabled()
                }
                if !sidekickOK {
                    Label("Use plain words, like \"stuffed bunny\".", systemImage: "exclamationmark.circle.fill")
                        .font(Typeface.ui(.footnote, weight: .medium))
                        .foregroundStyle(Palette.ember)
                }
                field("Name") {
                    TextField("", text: $sidekickName, prompt: Text("Biscuit").foregroundStyle(Palette.haze.opacity(0.6)))
                        .autocorrectionDisabled()
                }
                .disabled(trimmedKind.isEmpty)
                .opacity(trimmedKind.isEmpty ? 0.45 : 1)
            }
            .padding(Space.l)
            .card()
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) { confirmingDelete = true } label: {
            Text("Delete Kid")
                .font(Typeface.ui(.callout, weight: .semibold))
                .foregroundStyle(Palette.ember)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(.top, Space.l)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(Typeface.ui(.footnote, weight: .semibold)).foregroundStyle(Palette.haze)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            fieldLabel(label)
            input(content)
        }
    }

    private func input<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(Typeface.ui(.body, weight: .medium))
            .foregroundStyle(Palette.moon)
            .padding(.horizontal, Space.l)
            .frame(minHeight: 48)
            .background(Palette.night.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.thread, lineWidth: 1))
    }

    private func stepButton(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Palette.moon)
                .frame(width: 44, height: 44)
                .background(Palette.night.opacity(0.6), in: Circle())
                .stitched(Circle(), inset: 2)
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
    }

    private func addInterest() {
        let t = newInterest.trimmingCharacters(in: .whitespaces)
        guard InputRules.isPlainWords(t), interests.count < Self.maxInterests,
              !interests.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
        withAnimation(.snappy) { interests.append(t) }
        newInterest = ""
        interestFocused = interests.count < Self.maxInterests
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
        let sName = sidekickName.trimmingCharacters(in: .whitespaces)
        let target = kid ?? Kid(name: trimmedName, ageYears: age, pronoun: pronoun)
        target.name = trimmedName
        target.ageYears = age
        target.pronoun = pronoun
        target.interests = interests
        target.sidekickKind = trimmedKind.isEmpty ? nil : trimmedKind
        target.sidekickName = trimmedKind.isEmpty || sName.isEmpty ? nil : sName
        if kid == nil { context.insert(target) }
        dismiss()
    }

    private func deleteKid() {
        guard let kid else { return }
        context.delete(kid)
        dismiss()
    }
}
