import SwiftUI

struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                SheetBackdrop()

                List {
                    Group {
                        Section {
                            Text("Hush is free and open source software (GPL v3)")
                                .font(.subheadline)
                                .foregroundStyle(HushPalette.textPrimary)
                        }

                        Section {
                            VStack(alignment: .leading, spacing: 10) {
                                creditRow(
                                    text: "Most sounds are from Moodist (moodist.mvze.net)",
                                    detail: "MIT License, with some under the Pixabay Content License or CC0"
                                )

                                if let url = URL(string: "https://github.com/remvze/moodist") {
                                    Link(destination: url) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "link")
                                                .font(.caption)
                                            Text("Moodist on GitHub")
                                                .font(.subheadline)
                                        }
                                        .foregroundStyle(HushPalette.accentSoft)
                                    }
                                }
                            }

                            creditRow(
                                text: "Sounds licensed under the Pixabay Content License",
                                detail: "Free for commercial use, no attribution required"
                            )

                            creditRow(
                                text: "Sounds licensed under CC0 (Creative Commons Zero)",
                                detail: "Public domain"
                            )
                        } header: {
                            MoodSectionHeader("Sounds")
                        }

                        Section {
                            creditRow(
                                text: "Lottie by Airbnb, for the launch animation on iPhone and iPad",
                                detail: "Apache License 2.0"
                            )
                        } header: {
                            MoodSectionHeader("Software")
                        }

                        Section {
                            NavigationLink("License Texts") {
                                LicenseTextsView()
                            }
                        }
                    }
                    .listRowBackground(Rectangle().fill(MoodPanelFill()))
                }
                .scrollContentBackground(.hidden)
                .hushGroupedList()
                .foregroundStyle(HushPalette.textPrimary)
            }
            .navigationTitle("Credits")
            .hushInlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HushPalette.textPrimary)
                }
            }
        }
    }

    @ViewBuilder
    private func creditRow(text: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(HushPalette.textPrimary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(HushPalette.textSecondary)
        }
    }
}

/// The full license texts, from `Resources/LICENSE-THIRD-PARTY.txt`.
private struct LicenseTextsView: View {
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource: "LICENSE-THIRD-PARTY", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n")
    }()

    var body: some View {
        ZStack {
            SheetBackdrop()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Self.paragraphs.indices, id: \.self) { index in
                        Text(verbatim: Self.paragraphs[index])
                            .font(.caption)
                            .foregroundStyle(HushPalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
        .navigationTitle("License Texts")
        .hushInlineTitle()
    }
}
