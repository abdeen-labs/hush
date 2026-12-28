#if os(iOS)
import SwiftUI

/// Names the current mix and gives it an icon.
struct SaveSceneSheet: View {
    @Binding var name: String
    @Binding var icon: String
    /// The mix being saved, for its poster.
    let sources: [SoundSource]
    let iconChoices: [String]
    let onSave: () -> Void

    /// Any fixed moment of the sea.
    private static let artID = UUID()

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var nameFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 44

    /// Adaptive, not a fixed 6 columns: six 44pt circles plus spacing
    /// overflowed 375pt phones and every accessibility text size.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: iconSize), spacing: 12)]
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    /// The poster this scene will get, with the name written on it.
    private var poster: some View {
        let mood = SeascapeState.mood(for: sources)
        let water = SeascapePalette.palette(for: mood, isDark: colorScheme == .dark).waves[3].color
        let shape = RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            Spacer(minLength: 44)
            TextField("Scene name", text: $name)
                .font(.system(.title, design: .serif, weight: .semibold))
                .focused($nameFieldFocused)
                .submitLabel(.done)
        }
        .foregroundStyle(HushPalette.textPrimary)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
        .background {
            SceneArt(sources: sources, id: Self.artID, moonX: 0.76, horizon: 0.42)
                .overlay {
                    LinearGradient(colors: [water.opacity(0), water.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(HushPalette.outline, lineWidth: 1))
        .contentShape(shape)
        .onTapGesture { nameFieldFocused = true }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                HushBackdrop()

                ScrollView {
                    VStack(spacing: 24) {
                        poster

                        VStack(alignment: .leading, spacing: 12) {
                            Text("Icon")
                                .font(.headline)
                                .foregroundStyle(HushPalette.textPrimary)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(iconChoices, id: \.self) { choice in
                                    let selected = icon == choice
                                    Button {
                                        icon = choice
                                    } label: {
                                        Image(systemName: choice)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(selected ? HushPalette.onAccent : HushPalette.textPrimary)
                                            .frame(width: iconSize, height: iconSize)
                                            .background(
                                                Circle()
                                                    .fill(selected ? HushPalette.accent : HushPalette.surfaceRaised)
                                            )
                                    }
                                    .buttonStyle(HushPressButtonStyle())
                                    .accessibilityLabel(HushSymbolName.label(for: choice))
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                            .sensoryFeedback(.selection, trigger: icon)
                        }
                        .padding(20)
                        .hushPanel(fill: HushPalette.panelFillSoft)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.immediately)
            }
            .navigationTitle("Save Scene")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(HushPalette.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave() }
                        .fontWeight(.semibold)
                        .foregroundStyle(trimmedName.isEmpty ? HushPalette.textMuted : HushPalette.accentSoft)
                        .disabled(trimmedName.isEmpty)
                }
            }
            // Defer focus past the sheet presentation animation. The keyboard
            // snapshot done by UIKit when this field becomes first responder
            // mid-animation used to starve the audio render thread; the
            // 450ms delay was found by profiling on-device. `.defaultFocus`
            // is undocumented to defer past presentation, so we keep the
            // explicit delay until verified otherwise.
            .task {
                try? await Task.sleep(for: .milliseconds(450))
                nameFieldFocused = true
            }
        }
        .tint(HushPalette.accentSoft)
    }
}
#endif
