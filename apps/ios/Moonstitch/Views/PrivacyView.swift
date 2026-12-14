import SwiftUI

/// The privacy policy, read from the bundled copy of `docs/privacy-policy.md`.
struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss

    private let blocks = PolicyBlock.parse(PrivacyView.policyText)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    ForEach(blocks) { block in
                        view(for: block)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.l)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(NightBackground())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func view(for block: PolicyBlock) -> some View {
        switch block.kind {
        case .title:
            Text(block.text)
                .font(Typeface.title(34))
                .foregroundStyle(Palette.moon)
                .accessibilityAddTraits(.isHeader)
        case .heading:
            Text(block.text)
                .font(Typeface.ui(.headline, weight: .semibold))
                .foregroundStyle(Palette.lamp)
                .padding(.top, Space.l)
                .accessibilityAddTraits(.isHeader)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("•").foregroundStyle(Palette.haze)
                Text(block.text)
            }
            .font(Typeface.ui(.callout))
            .foregroundStyle(Palette.moon)
        case .paragraph:
            Text(block.text)
                .font(Typeface.ui(.callout))
                .foregroundStyle(Palette.moon.opacity(0.9))
        }
    }

    private static let policyText: String = {
        guard let url = Bundle.main.url(forResource: "privacy-policy", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "# Privacy Policy\n\nThe policy couldn't be loaded. It's also on the App Store page."
        }
        return text
    }()
}

/// One line of the policy's small Markdown subset: `#` title, `##` heading, `-` bullet, paragraph.
struct PolicyBlock: Identifiable, Equatable {
    enum Kind: Equatable { case title, heading, bullet, paragraph }

    let id: Int
    let kind: Kind
    let text: String

    static func parse(_ markdown: String) -> [PolicyBlock] {
        markdown
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { index, line in
                let (kind, text): (Kind, Substring) =
                    if line.hasPrefix("## ") { (.heading, line.dropFirst(3)) }
                    else if line.hasPrefix("# ") { (.title, line.dropFirst(2)) }
                    else if line.hasPrefix("- ") { (.bullet, line.dropFirst(2)) }
                    else { (.paragraph, Substring(line)) }
                return PolicyBlock(id: index, kind: kind, text: String(text))
            }
    }
}
