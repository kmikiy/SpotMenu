import SwiftUI

/// Offers what is new, once: after installing SpotMenu and after the update to 2.4.0.
struct WelcomeView: View {
    let isUpdate: Bool
    @ObservedObject var menuBarPreferencesModel: MenuBarPreferencesModel
    @ObservedObject var preferences: PlaybackAppearancePreferencesModel
    @ObservedObject var musicPlayerPreferencesModel: MusicPlayerPreferencesModel
    @StateObject var example: PlaybackModel
    let close: () -> Void

    private typealias Design = PlaybackAppearancePreferencesModel.Design

    private enum Step {
        case popoverOrLiveActivity, look
    }

    @State private var index = 0

    /// Only asks what this version of macOS has. The look is about the popover.
    private var steps: [Step] {
        guard MenuBarPreferencesModel.hasLiveActivity else { return [.look] }
        return menuBarPreferencesModel.showsLiveActivity
            ? [.popoverOrLiveActivity] : [.popoverOrLiveActivity, .look]
    }

    private var hasLiquidGlass: Bool { PlaybackAppearancePreferencesModel.hasLiquidGlass }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.largeTitle.bold())
                Text("You can change everything later. Open SpotMenu again to get to its settings.")
                    .foregroundStyle(.secondary)
            }

            switch steps[index] {
            case .popoverOrLiveActivity:
                HStack(spacing: 28) {
                    choice(
                        "Popover", "Opens from the menu bar",
                        isChosen: !menuBarPreferencesModel.useLiveActivity
                    ) {
                        menuBarPreferencesModel.useLiveActivity = false
                    } picture: {
                        popoverPicture
                    }
                    choice(
                        "Live Activity", "Appears while music plays",
                        isChosen: menuBarPreferencesModel.useLiveActivity
                    ) {
                        menuBarPreferencesModel.useLiveActivity = true
                    } picture: {
                        LiveActivityPicture(
                            example: example,
                            titleFirst: musicPlayerPreferencesModel.showTitleFirst)
                    }
                }
            case .look:
                if hasLiquidGlass {
                    HStack(spacing: 28) {
                        lookChoice(.original, "The old look")
                        lookChoice(.liquidGlass, "The new look")
                    }
                } else {
                    popover(.original)
                }
            }

            Form {
                if steps[index] == .look {
                    Section("Popover") {
                        Toggle("Show Volume Control", isOn: $preferences.showVolumeControl)
                    }
                }
                if index == 0 { LoginItemSection() }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            footer
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .padding(.bottom, 28)
        .frame(width: 720)
    }

    private var title: String {
        if index > 0 { return "Choose a Look for the Popover" }
        guard isUpdate else { return "Welcome to SpotMenu" }
        return hasLiquidGlass ? "SpotMenu Has a New Look" : "What's New in SpotMenu"
    }

    private var footer: some View {
        HStack {
            Button("Back") { index -= 1 }
                .opacity(index > 0 ? 1 : 0)
                .disabled(index == 0)
                .frame(width: 140, alignment: .leading)
            Spacer()
            HStack(spacing: 8) {
                ForEach(steps.indices, id: \.self) { i in
                    Circle()
                        .fill(i == index ? Color.accentColor : .secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
            .opacity(steps.count > 1 ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel("Step \(index + 1) of \(steps.count)")
            Spacer()
            Button {
                if index + 1 < steps.count { index += 1 } else { close() }
            } label: {
                Text(index + 1 < steps.count ? "Continue" : "Done").frame(width: 110)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .frame(width: 140, alignment: .trailing)
        }
        .controlSize(.large)
    }

    private func lookChoice(_ design: Design, _ caption: String) -> some View {
        choice(design.rawValue, caption, isChosen: preferences.design == design) {
            preferences.design = design
        } picture: {
            popover(design)
        }
    }

    private func choice(
        _ name: String, _ caption: String, isChosen: Bool, choose: @escaping () -> Void,
        @ViewBuilder picture: () -> some View
    ) -> some View {
        Button(action: choose) {
            VStack(spacing: 12) {
                picture()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .overlay {
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                            .padding(-5)
                            .opacity(isChosen ? 1 : 0)
                    }
                HStack(spacing: 6) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isChosen ? Color.accentColor : .secondary)
                    Text(name).fontWeight(.semibold)
                    Text(caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(caption)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func popover(_ design: Design) -> some View {
        PlaybackView(
            model: example,
            preferences: preferences,
            musicPlayerPreferencesModel: musicPlayerPreferencesModel,
            fixedDesign: design
        )
    }

    private var popoverPicture: some View {
        let titleFirst = musicPlayerPreferencesModel.showTitleFirst
        return WelcomePicture {
            HStack(spacing: 4) {
                Image(example.playerIconName).renderingMode(.template).resizable()
                    .frame(width: 14, height: 14)
                VStack(spacing: -2) {
                    Text(titleFirst ? example.title : example.artist)
                        .font(.system(size: 10, weight: .medium))
                    Text(titleFirst ? example.artist : example.title)
                        .font(.system(size: 9, weight: .medium))
                }
            }
        } content: {
            popover(preferences.design)
                .scaleEffect(0.8)
                .frame(width: 240, height: 240)
        }
    }
}
