import SwiftUI

// MARK: - Desktop

struct DesktopPage: View {
    @Bindable var app: AppState

    @AppStorage(Pref.overlaySize) private var size = Pref.overlaySizeDefault
    @AppStorage(Pref.overlayContext) private var context = ContextLine.previous
    @AppStorage(Pref.overlayBacking) private var backing = OverlayBacking.box
    @AppStorage(Pref.overlayScrim) private var scrim = 0.6
    @AppStorage(Pref.overlayTypeface) private var typeface = Typeface.helvetica

    var body: some View {
        PreviewPage {
            DesktopPreview(app: app, fontSize: size)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Preview of the desktop lyrics")
            HStack {
                Button("Move on Screen…") { app.editOverlayPosition() }
                Button("Reset Position") { app.overlay.resetPosition() }
                    .disabled(!app.overlay.isVisible)
            }
            Text("The lyrics float over every app and Space. Clicks go through them.")
                .foregroundStyle(.secondary)
        } options: {
            Section {
                ShowLyricsToggle(app: app, mode: .overlay) { Text("Show on desktop") }
            }
            Section("Typeface") { TypefaceGrid(selection: $typeface) }
            Section {
                Slider(value: $size.rounded(to: 1), in: Pref.overlaySizeRange) {
                    Text("Text size")
                    Text("\(Int(size)) pt").monospacedDigit()
                }
                Picker("Second line", selection: $context) {
                    ForEach(ContextLine.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Picker("Sung words", selection: $app.colorSource) {
                    ForEach(ColorSource.allCases) { Text($0.title).tag($0) }
                }
                Picker("Behind the words", selection: $backing) {
                    ForEach(OverlayBacking.allCases) { Text($0.title).tag($0) }
                }
                if backing == .shade {
                    Slider(value: $scrim, in: 0.2...0.8) {
                        Text("Shade")
                        Text("\(Int((scrim * 100).rounded()))%").monospacedDigit()
                    }
                }
            } footer: {
                Text(backing == .box ? "Readable over anything, even a white window."
                     : "Harder to read over bright or busy windows. The dark box is readable over anything.")
            }
        }
    }
}

/// The words over the worst case, a white window, at half size.
private struct DesktopPreview: View {
    let app: AppState
    let fontSize: Double

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .top) {
                Color(red: 0.36, green: 0.43, blue: 0.47)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.black.opacity(0.15)).frame(width: 7) } }
                        .padding(10)
                    Spacer(minLength: 0)
                }
                .frame(width: size.width * 0.7, height: size.height, alignment: .topLeading)
                .background(.white, in: .rect(cornerRadius: 9, style: .continuous))
                .offset(y: size.height * 0.42)
            }
            .overlay {
                OverlayLines(app: app, fontSize: fontSize / 2, width: min(fontSize * 13, size.width - 24),
                             isPlacing: app.lyrics.words == nil)
                    .position(x: size.width / 2, y: size.height * 0.5)
            }
        }
        .clipped()
    }
}
