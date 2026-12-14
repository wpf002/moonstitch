import StoreKit
import SwiftUI

/// The Plus paywall, shown as a sheet from Tonight, Library and Kids.
struct PlusView: View {
    @Environment(PlusStore.self) private var store
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @State private var selectedID = PlusStore.yearlyID
    @State private var working = false
    @State private var error: String?
    @State private var notice: String?
    @State private var gated: GatedAction?
    @State private var showingPrivacy = false

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    private static let perks: [(symbol: String, label: String)] = [
        ("moon.stars.fill", "20 Stories a Night"),
        ("photo.on.rectangle.angled", "Every Page Illustrated"),
        ("person.2.fill", "Up to 4 Kids"),
        ("books.vertical.fill", "Every Story Kept"),
        ("person.3.fill", "Shared With Family"),
    ]

    private var selected: Product? { store.products.first { $0.id == selectedID } }

    var body: some View {
        NavigationStack {
            ZStack {
                NightBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        header
                        perks
                        plans
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.top, Space.l)
                    .padding(.bottom, Space.xl)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .safeAreaInset(edge: .bottom) { buyBar }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .font(Typeface.ui(.body, weight: .medium))
                }
            }
            .task { await load() }
            .parentalGate($gated)
            .sheet(isPresented: $showingPrivacy) { PrivacyView() }
            .onChange(of: account.isPlus) { _, isPlus in
                if isPlus { dismiss() }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            MoonMark(size: 64)
            Text("Moonstitch Plus")
                .font(Typeface.title(36))
                .foregroundStyle(Palette.moon)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var perks: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(Self.perks, id: \.label) { perk in
                Label {
                    Text(perk.label).foregroundStyle(Palette.moon)
                } icon: {
                    Image(systemName: perk.symbol)
                        .foregroundStyle(Palette.lamp)
                        .frame(width: 28)
                }
                .font(Typeface.ui(.body, weight: .medium))
            }
        }
    }

    @ViewBuilder private var plans: some View {
        if store.products.isEmpty {
            HStack {
                Spacer()
                if error == nil { ProgressView().tint(Palette.lamp) }
                Spacer()
            }
            .frame(minHeight: 148)
        } else {
            VStack(spacing: Space.m) {
                ForEach(store.products, id: \.id) { product in
                    PlanCard(product: product, selected: product.id == selectedID) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selectedID = product.id }
                    }
                }
            }
        }
    }

    private var buyBar: some View {
        VStack(spacing: Space.s) {
            if let message = error ?? notice {
                Text(message)
                    .font(Typeface.ui(.footnote, weight: .medium))
                    .foregroundStyle(error == nil ? Palette.haze : Palette.ember)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            Button {
                gated = GatedAction { Task { await buy() } }
            } label: {
                if working {
                    ProgressView().tint(Palette.night)
                } else {
                    Text(store.trialEligible ? "Start Free Trial" : "Subscribe")
                }
            }
            .buttonStyle(LampButtonStyle())
            .disabled(working || selected == nil)

            if let selected {
                Text(terms(for: selected))
                    .font(Typeface.ui(.caption))
                    .foregroundStyle(Palette.haze)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: Space.xl) {
                Button("Restore") { gated = GatedAction { Task { await restore() } } }
                    .disabled(working)
                Button("Terms") { gated = GatedAction { openURL(Self.termsURL) } }
                Button("Privacy") { showingPrivacy = true }
            }
            .font(Typeface.ui(.footnote, weight: .semibold))
            .frame(minHeight: 44)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.abyss.opacity(0.96).ignoresSafeArea())
    }

    /// Apple requires the price, period and renewal terms next to the buy button.
    private func terms(for product: Product) -> String {
        let period = product.id == PlusStore.yearlyID ? "year" : "month"
        let price = "\(product.displayPrice) a \(period)"
        return store.trialEligible
            ? "7 days free, then \(price). Renews until canceled."
            : "\(price). Renews until canceled."
    }

    private func load() async {
        do {
            try await store.loadProducts()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func buy() async {
        guard let selected else { return }
        working = true
        defer { working = false }
        withAnimation { error = nil; notice = nil }
        do {
            if try await store.purchase(selected) == .pending {
                withAnimation { notice = "Waiting for Approval" }
            }
        } catch {
            withAnimation { self.error = error.localizedDescription }
        }
    }

    private func restore() async {
        working = true
        defer { working = false }
        withAnimation { error = nil; notice = nil }
        do {
            try await store.restore()
            if !account.isPlus { withAnimation { notice = "No Plus Subscription Found" } }
        } catch {
            withAnimation { self.error = error.localizedDescription }
        }
    }
}

private struct PlanCard: View {
    let product: Product
    let selected: Bool
    let action: () -> Void

    private var isYearly: Bool { product.id == PlusStore.yearlyID }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(selected ? Palette.night : Palette.haze)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isYearly ? "Yearly" : "Monthly")
                        .font(Typeface.ui(.headline, weight: .semibold))
                    if isYearly {
                        Text("\((product.price / 12).formatted(product.priceFormatStyle)) a Month")
                            .font(Typeface.ui(.footnote, weight: .medium))
                            .opacity(0.8)
                    }
                }
                Spacer()
                Text(product.displayPrice)
                    .font(Typeface.ui(.headline, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(selected ? Palette.night : Palette.moon)
            .padding(.horizontal, Space.l)
            .frame(minHeight: 68)
            .card(radius: 18,
                  fill: selected ? Palette.lamp : Palette.dusk.opacity(0.7),
                  thread: selected ? Palette.night.opacity(0.3) : Palette.thread)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
