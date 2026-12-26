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
                Toggle("Hide When Nothing Is Playing", isOn: animated(\.hideWhenNotPlaying))
            } footer: {
                if model.showsLiveActivity {
                    Text(
                        "Appears when music starts playing. To get back to these settings, open SpotMenu again."
                    )
                } else if model.hideWhenNotPlaying {
                    Text("To get back to these settings while it's hidden, open SpotMenu again.")
                }
            }

            if !model.showsLiveActivity {
                // Above the controls it reflects.
                Section("Preview") {
                    StatusItemView(
                        model: previewModel,
                        menuBarPreferencesModel: model,
                        musicPlayerPreferencesModel: musicPlayerPreferencesModel,
                        playbackModel: playbackModel
                    )
                    .modifier(MenuBarBackdrop())
                }
            }

            Section("Text") {
                Toggle("Show Artist", isOn: animated(\.showArtist))
                // Else all of it goes away
                if model.showArtist, !model.hideWhenNotPlaying {
                    Toggle("Hide Artist When Paused", isOn: $model.hideArtistWhenPaused)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Toggle("Show Title", isOn: animated(\.showTitle))
                if model.showTitle, !model.hideWhenNotPlaying {
                    Toggle("Hide Title When Paused", isOn: $model.hideTitleWhenPaused)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if model.isTextVisible {
                    Toggle(isOn: $model.scrollLongText) {
                        Text("Scroll Long Titles and Artists")
                        if !model.showsLiveActivity {
                            Text("When a song starts, and when you point at it.")
                        }
                    }
                }
            }

            if model.showsLiveActivity {
                Section {
                    Toggle("Show Album Art", isOn: $model.showLiveActivityArtwork)
                    Toggle("Show Waveform", isOn: $model.showLiveActivityWaveform)
                    if model.showLiveActivityWaveform {
                        Toggle("Animate Waveform", isOn: $model.animateWaveform)
                    }
                } header: {
                    Text("Album Art and Waveform")
                } footer: {
                    if !model.showLiveActivityArtwork {
                        Text("If nothing else would show, the album art appears instead.")
                    }
                }
                Section("When Opened") {
                    Toggle("Animate Waveform", isOn: $model.animateCardWaveform)
                    Toggle("Scroll Long Titles and Artists", isOn: $model.scrollLongCardText)
                }
            } else {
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

                if model.isTextVisible {
                    Section("Layout") {
                        Toggle("Compact View", isOn: $model.compactView)
                        LabeledContent("Max Width") {
                            Slider(value: $model.maxStatusItemWidth, in: 40...300, step: 1)
                            Text("\(Int(model.maxStatusItemWidth)) pt")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 48, alignment: .trailing)
                        }
                        if !model.compactView {
                            fontWeightPicker("Font Weight", $model.fontWeightNormal)
                        } else if model.showArtist, model.showTitle {
                            fontWeightPicker("Font Weight (Top Row)", $model.fontWeightCompactTop)
                            fontWeightPicker(
                                "Font Weight (Bottom Row)", $model.fontWeightCompactBottom)
                        } else {
                            fontWeightPicker("Font Weight", $model.fontWeightCompactTop)
                        }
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

/// The end of a menu bar on a desktop, with the item among the usual ones.
private struct MenuBarBackdrop: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 14) {
            let logo = Image(systemName: "apple.logo").font(.system(size: 14))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    logo
                    Text(verbatim: "Finder").bold()
                }
                .fixedSize()
                logo
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .accessibilityHidden(true)

            content.layoutPriority(1)

            HStack(spacing: 14) {
                Image(systemName: "battery.75percent").font(.system(size: 16))
                Image(systemName: "wifi")
                Image(systemName: "switch.2")
                Text(Date.now, format: .dateTime.hour().minute())
            }
            .fixedSize()
            .accessibilityHidden(true)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .frame(height: 30)
        .padding(.bottom, 22)
        .background(
            LinearGradient(
                colors: [.blue.opacity(0.35), .purple.opacity(0.35), .orange.opacity(0.3)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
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
