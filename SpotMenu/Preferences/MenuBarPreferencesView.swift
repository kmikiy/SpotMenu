import SwiftUI

struct MenuBarPreferencesView: View {
    @ObservedObject var model: MenuBarPreferencesModel
    @ObservedObject var playbackModel: PlaybackModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    @State private var isSpotifyAuthenticated = false

    @StateObject private var previewModel: StatusItemModel = {
        let model = StatusItemModel()
        model.artist = "Lorem Ipsum"
        model.title = "Ut Sit Amet Justo Efficitur, Imperdiet Elit Sit Amet"
        model.isPlaying = true
        model.isLiked = true
        return model
    }()

    var body: some View {
        Form {
            Section {
                if #available(macOS 27.3, *) {
                    Picker("Show in Menu Bar As", selection: $model.useLiveActivity) {
                        Text("SpotMenu Item").tag(false)
                        Text("Live Activity").tag(true)
                    }
                }
                Toggle("Hide When Nothing Is Playing", isOn: $model.hideWhenNotPlaying)
            } footer: {
                if model.showsLiveActivity {
                    Text(
                        "Appears when music starts playing. To get back to these settings, open SpotMenu again."
                    )
                } else if model.hideWhenNotPlaying {
                    Text("To get back to these settings while it's hidden, open SpotMenu again.")
                }
            }

            if model.showsLiveActivity {
                Section("In the Menu Bar") {
                    Toggle("Show Album Art", isOn: $model.showLiveActivityArtwork)
                    Toggle("Show Waveform", isOn: $model.showLiveActivityWaveform)
                    if model.showLiveActivityWaveform {
                        Toggle("Animate Waveform", isOn: $model.animateWaveform)
                    }
                    Toggle("Scroll Long Titles and Artists", isOn: $model.scrollLongText)
                }
                Section("When Opened") {
                    Toggle("Animate Waveform", isOn: $model.animateCardWaveform)
                    Toggle("Scroll Long Titles and Artists", isOn: $model.scrollLongCardText)
                }
            } else {
                // Above the controls it reflects.
                Section("Preview") {
                    StatusItemView(
                        model: previewModel,
                        menuBarPreferencesModel: model,
                        musicPlayerPreferencesModel: musicPlayerPreferencesModel,
                        playbackModel: playbackModel
                    )
                    .frame(width: model.maxStatusItemWidth, height: 22)
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundColor(.gray.opacity(0.4))
                    )
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }

            Section("Text") {
                Toggle("Show Artist", isOn: animated(\.showArtist))
                if model.showArtist {
                    Toggle("Hide Artist When Paused", isOn: $model.hideArtistWhenPaused)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Toggle("Show Title", isOn: animated(\.showTitle))
                if model.showTitle {
                    Picker(
                        "Long-form Content",
                        selection: $musicPlayerPreferencesModel.longFormTitleStyle
                    ) {
                        ForEach(LongFormTitleStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    Toggle("Hide Title When Paused", isOn: $model.hideTitleWhenPaused)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if !model.showsLiveActivity {
                    Toggle(isOn: $model.scrollLongText) {
                        Text("Scroll Long Titles and Artists")
                        Text("When a song starts, and when you point at it.")
                    }
                }
            }

            if !model.showsLiveActivity {
                Section {
                    Toggle("Show Playing Icon", isOn: $model.showIsPlayingIcon)
                    if playbackModel.isLikingImplemented
                        && musicPlayerPreferencesModel.likingEnabled
                    {
                        Toggle(
                            "Show Liked Icon",
                            isOn: Binding(
                                get: { model.showIsLikedIcon },
                                set: { newValue in
                                    model.showIsLikedIcon = newValue
                                    if newValue && !isSpotifyAuthenticated {
                                        LoginWindowManager.showLoginWindow(
                                            with: musicPlayerPreferencesModel
                                        )
                                    }
                                }
                            ))
                    }
                    Toggle("Show App Icon", isOn: animated(\.showAppIcon))
                } header: {
                    Text("Icons")
                } footer: {
                    if !model.showAppIcon {
                        Text("If nothing else would show, the app icon appears instead.")
                    }
                }

                Section("Layout") {
                    Toggle("Compact View", isOn: $model.compactView)
                    LabeledContent("Max Width") {
                        Slider(value: $model.maxStatusItemWidth, in: 40...300, step: 1)
                        Text("\(Int(model.maxStatusItemWidth)) pt")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                    if model.compactView {
                        fontWeightPicker("Font Weight (Top Row)", $model.fontWeightCompactTop)
                        fontWeightPicker(
                            "Font Weight (Bottom Row)", $model.fontWeightCompactBottom)
                    } else {
                        fontWeightPicker("Font Weight", $model.fontWeightNormal)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 600)
        .onAppear {
            SpotifyAuthManager.shared.checkAuthenticationStatus {
                self.isSpotifyAuthenticated = $0
            }
        }
    }

    private func animated(_ key: ReferenceWritableKeyPath<MenuBarPreferencesModel, Bool>)
        -> Binding<Bool>
    {
        Binding(
            get: { model[keyPath: key] },
            set: { newValue in
                withAnimation(.easeInOut(duration: 0.2)) { model[keyPath: key] = newValue }
            }
        )
    }

    private func fontWeightPicker(_ title: String, _ selection: Binding<MenuBarFontWeight>)
        -> some View
    {
        Picker(title, selection: selection) {
            ForEach(MenuBarFontWeight.allCases, id: \.self) { weight in
                Text(weight.rawValue.capitalized).tag(weight)
            }
        }
    }
}

#Preview {
    MenuBarPreferencesView(
        model: MenuBarPreferencesModel(),
        playbackModel: PlaybackModel(
            preferences: MusicPlayerPreferencesModel()
        ),
        musicPlayerPreferencesModel: MusicPlayerPreferencesModel()
    )
}
