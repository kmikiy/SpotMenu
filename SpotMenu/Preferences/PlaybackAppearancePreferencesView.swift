import SwiftUI

struct PlaybackAppearancePreferencesView: View {
    @ObservedObject var model: PlaybackAppearancePreferencesModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    @ObservedObject var playbackModel: PlaybackModel

    var body: some View {
        Form {
            Section("Preview") {
                PlaybackView(
                    model: playbackModel,
                    preferences: model,
                    musicPlayerPreferencesModel: musicPlayerPreferencesModel
                )
                .frame(maxWidth: .infinity)
            }

            if #available(macOS 26, *) {
                Section {
                    Picker("Design", selection: $model.design) {
                        ForEach(PlaybackAppearancePreferencesModel.Design.allCases) {
                            Text($0.rawValue).tag($0)
                        }
                    }
                }
            }

            Section("Colors") {
                if !model.usesLiquidGlass {
                    ColorPicker(
                        "Hover Tint Color",
                        selection: Binding(
                            get: { Color(model.hoverTintColor) },
                            set: { model.hoverTintColor = NSColor($0) }
                        ))
                }
                Picker("Foreground Color", selection: $model.foregroundColor) {
                    ForEach(PlaybackAppearancePreferencesModel.ForegroundColorOption.allCases) {
                        option in
                        Text(option.rawValue.capitalized).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            if !model.usesLiquidGlass {
                Section("Effects") {
                    percentSlider("Blur Intensity", $model.blurIntensity)
                    percentSlider("Hover Tint Opacity", $model.hoverTintOpacity)
                }
            }

            Section("Text") {
                Toggle(isOn: $model.scrollLongText) {
                    Text("Scroll Long Titles and Artists")
                    Text("When you open it, when a song starts, and when you point at it.")
                }
            }

            Section {
                Toggle("Show Volume Control", isOn: $model.showVolumeControl)
            } header: {
                Text("Controls")
            } footer: {
                Text("Show a speaker icon in the playback window to adjust the player's volume.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 600)
    }

    private func percentSlider(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: 0...1)
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
    }
}

#Preview {
    PlaybackAppearancePreferencesView(
        model: PlaybackAppearancePreferencesModel(),
        musicPlayerPreferencesModel: MusicPlayerPreferencesModel(),
        playbackModel: PlaybackModel(preferences: MusicPlayerPreferencesModel())
    )
}