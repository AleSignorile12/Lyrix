import SwiftUI

/// The main window. Three pages, by what you're doing: the song playing now, how the full
/// screen looks, how the desktop lyrics look. What you set once lives in Settings (⌘,).
struct ControlCenterView: View {
    @Bindable var app: AppState

    var body: some View {
        Group {
            switch app.page {
            case .nowPlaying: NowPlayingPage(app: app)
            case .fullScreen: FullScreenPage(app: app)
            case .desktop: DesktopPage(app: app)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 760, minHeight: 540)
        .toolbar(removing: .title)
        // One surface under the tabs: no toolbar backing that shows over some columns only.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar {
            // A native segmented control gets Liquid Glass from the system (HIG).
            ToolbarItem(placement: .principal) {
                Picker("Page", selection: $app.page) {
                    ForEach(AppState.Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                // Its own size: a set width left empty space at the ends of the glass.
                .fixedSize()
            }
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .help("Players, timing and shortcuts")
            }
        }
        .lyricsFileSupport(model: app.model, lyrics: app.lyrics)
    }
}

/// The artwork, or a flat colour with a note when there is none.
struct ArtworkView: View {
    let image: NSImage?
    let color: Color?
    let size: CGFloat
    var radius: CGFloat = 6

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                Rectangle().fill(color ?? .secondary.opacity(0.3))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.36, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.separator, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// One distance for every page: from the window's edges and between its parts. It's what a
/// grouped Form uses, so previews and options line up.
enum PageSpacing {
    static let gap: CGFloat = 20
}

/// A page with a live preview on the left and its options on the right. The preview never
/// scrolls away, so every change is seen as it's made.
struct PreviewPage<Preview: View, Options: View>: View {
    @ViewBuilder let preview: Preview
    @ViewBuilder let options: Options

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: PageSpacing.gap) { preview }
                .padding(.leading, PageSpacing.gap)
                .padding(.vertical, PageSpacing.gap)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Form { options }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .frame(width: 340)
        }
    }
}

/// Turns one way of showing the lyrics on or off; turning one on turns the other off.
struct ShowLyricsToggle<Label: View>: View {
    let app: AppState
    let mode: AppState.DisplayMode
    @ViewBuilder let label: Label


    var body: some View {
        Toggle(isOn: Binding(
            get: { app.lyricsOn && app.displayMode == mode },
            set: { on in
                if on { app.show(mode) }
                else { app.setLyrics(false) }
            })) { label }
    }
}
