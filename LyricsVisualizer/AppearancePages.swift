import SwiftUI

// MARK: - Full Screen

/// The stage itself as the preview, the three layouts under it, the rest on the right.
struct FullScreenPage: View {
    let app: AppState

    @AppStorage(Pref.stageLayout) private var layout = StageLayout.poster
    @AppStorage(Pref.stageAlignment) private var alignment = StageAlignment.leading
    @AppStorage(Pref.typeface) private var typeface = Typeface.futura
    @AppStorage(Pref.stageMoves) private var moves = StageMoves.standard
    @AppStorage(Pref.movesMixed) private var movesMixed = true
    @AppStorage(Pref.stardustPictures) private var stardustPictures = true
    @AppStorage(Pref.stardustLine) private var stardustLine = true
    @AppStorage(Pref.moveStrength) private var moveStrength = MoveStrength.medium
    @AppStorage(Pref.backdrop) private var backdrop = Backdrop.album
    @AppStorage(Pref.stageVisual) private var visual = StageVisual.silk
    @AppStorage(Pref.visualShuffle) private var shuffle = false
    @AppStorage(Pref.shuffledVisuals) private var shuffledVisuals = StageVisual.text(from: Set(StageVisual.allCases))
    @AppStorage(Pref.keepControlsVisible) private var keepControlsVisible = false
    @AppStorage(TextScale.key) private var textScale = TextScale.default
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var replay = 0
    @State private var openFolders: Set<StageVisual.Family> = []
    @State private var choosingPicture = false
    @State private var pictureFailed = false
    @AppStorage(Pref.pictureDarken) private var pictureDarken = 0.55

    /// Every background as a tile, like wallpapers in System Settings: the two flat ones, then
    /// each light drawn in this album's colours. With Shuffle on, the lights tick on and off.
    /// The background: the two flat ones and the shuffle, then the lights in folders like the
    /// wallpaper groups in System Settings, each showing one row until opened.
    @ViewBuilder private var backgroundSection: some View {
        Section {
            OptionGrid {
                ForEach([Backdrop.album, .black], id: \.self) { flat in
                    let palette = app.stagePalette(flat)
                    OptionTile(title: flat.title, isSelected: backdrop == flat, action: { backdrop = flat }) {
                        ZStack {
                            palette.field.color
                            Text("Aa").font(typeface.font(size: 22)).foregroundStyle(palette.lit.color)
                        }
                    }
                }
                OptionTile(title: Backdrop.picture.title, isSelected: backdrop == .picture,
                           action: { if app.background == nil { choosingPicture = true } else { backdrop = .picture } }) {
                    ZStack {
                        if let media = app.background {
                            // A still in the tile, even for a video: twelve moving tiles would be too much.
                            if let poster = media.poster {
                                BackgroundMediaView(media: .picture(poster), darken: pictureDarken, tint: app.colors.tint)
                            } else {
                                Color.black
                            }
                            Text("Aa").font(typeface.font(size: 22)).foregroundStyle(app.stagePalette(.picture).lit.color)
                            if media.isVideo {
                                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                    .padding(6)
                            }
                        } else {
                            Rectangle().fill(.quaternary)
                            Image(systemName: "photo.badge.plus").font(.system(size: 20)).foregroundStyle(.secondary)
                        }
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first else { return false }
                    return usePicture(at: url)
                }
                .help("Choose a picture or a video, or drop one here")
            }
            if backdrop == .picture, app.background != nil {
                Slider(value: $pictureDarken, in: 0.2...0.85) {
                    Text("Darken")
                    Text("\(Int((pictureDarken * 100).rounded()))%").monospacedDigit()
                }
                HStack {
                    Button("Choose Another…") { choosingPicture = true }
                    Button("Remove") {
                        BackgroundStore.remove()
                        app.background = nil
                        backdrop = .album
                    }
                }
            }
            Toggle(isOn: Binding(get: { shuffle && backdrop == .visual }, set: { on in
                shuffle = on
                if on { backdrop = .visual }
            })) {
                Text("Shuffle the lights")
                Text("A different light for every song. Tick the ones to use.")
            }
        } header: {
            Text("Background")
        } footer: {
            Text(backgroundNote)
        }
    }

    private var lightFolders: some View {
        ForEach(StageVisual.Family.allCases) { family in lightFolder(family) }
    }

    private func lightFolder(_ family: StageVisual.Family) -> some View {
        let colors = app.visualColors
        let shuffled = StageVisual.set(from: shuffledVisuals)
        let ticking = shuffle && backdrop == .visual
        let members = family.members
        // One row closed, unless the chosen light is further in.
        let chosenIndex = members.firstIndex(of: visual) ?? 0
        let isOpen = openFolders.contains(family) || (!ticking && backdrop == .visual && chosenIndex >= 3)
        let shown = isOpen ? members : Array(members.prefix(3))
        return Section {
            OptionGrid {
                ForEach(shown) { option in
                    OptionTile(title: option.title,
                               isSelected: backdrop == .visual && !shuffle && visual == option,
                               isTicked: ticking ? shuffled.contains(option) : nil,
                               action: { choose(option) }) {
                        if let image = StageVisualSnapshot.image(option, first: colors.0, second: colors.1) {
                            Image(nsImage: image).resizable().scaledToFill()
                        } else {
                            Color.black
                        }
                    }
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(family.title)
                Spacer()
                if ticking {
                    let all = Set(members).isSubset(of: shuffled)
                    Button(all ? "Untick All" : "Tick All") { tick(family, on: !all) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
                if members.count > 3 {
                    Button(isOpen ? "Show Less" : "Show All (\(members.count))") {
                        if isOpen { openFolders.remove(family) } else { openFolders.insert(family) }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .disabled(isOpen && !openFolders.contains(family))  // held open by the choice
                }
            }
        }
    }

    private func tick(_ family: StageVisual.Family, on: Bool) {
        var next = StageVisual.set(from: shuffledVisuals)
        if on { next.formUnion(family.members) } else { next.subtract(family.members) }
        if next.isEmpty { return }  // at least one stays in
        shuffledVisuals = StageVisual.text(from: next)
    }

    /// Keeps a copy of the picture or video and shows it. False if it's neither.
    @discardableResult private func usePicture(at url: URL) -> Bool {
        guard let media = BackgroundStore.store(from: url) else { pictureFailed = true; return false }
        app.background = media
        backdrop = .picture
        return true
    }

    /// Each colour on its own: left alone it follows the cover; picked, it stays. Text and
    /// background apart, each row with a small picture of exactly the part it changes.
    @ViewBuilder private var colorsSection: some View {
        let palette = app.stagePalette(backdrop)
        // What the words sit on, for the text samples: the flat colour, or the dark of the
        // lights and pictures.
        let behind = backdrop == .album ? palette.field.color : Color(white: 0.06)
        Section {
            colorRow("Words to come", detail: "Words not sung yet, and the line underneath.",
                     custom: \.words, current: palette.ink) {
                ColorChip(background: behind) {
                    Text("Aa").font(typeface.font(size: 15)).foregroundStyle(palette.ink.color.opacity(palette.upcoming))
                }
            }
            colorRow("Sung words", detail: "The word being sung, and the ones already sung.",
                     custom: \.sung, current: palette.lit) {
                ColorChip(background: behind) {
                    Text("Aa").font(typeface.font(size: 15)).foregroundStyle(palette.lit.color)
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("Text colours")
                Spacer()
                if !app.colors.isEmpty {
                    Button("Use the Cover's Colours") { app.colors = CustomColors() }
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("Forget every colour picked here; all of them follow the album cover again")
                }
            }
        } footer: {
            if let contrast = palette.wordsContrast, contrast < 3 {
                Label("Hard to read: the words and the background are too close. Pick a lighter or darker one.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
        if backdrop != .black {
            Section {
                switch backdrop {
                case .album:
                    colorRow("Background", detail: "The flat colour behind the words.",
                             custom: \.background, current: palette.field) {
                        ColorChip(background: palette.field.color) { EmptyView() }
                    }
                case .visual:
                    let lights = app.visualColors
                    colorRow("Main light", detail: "Most of the moving light.",
                             custom: \.light, current: lights.0) {
                        ColorChip(background: .black) {
                            Circle().fill(lights.0.withLuminance(0.4).color).frame(width: 20).blur(radius: 4)
                        }
                    }
                    colorRow("Second light", detail: "The touches of a second colour in it.",
                             custom: \.lightSecond, current: lights.1,
                             followsNote: app.colors.light == nil ? "From the cover" : "Opposite the main light") {
                        ColorChip(background: .black) {
                            HStack(spacing: -6) {
                                Circle().fill(lights.0.withLuminance(0.4).color.opacity(0.35)).frame(width: 14)
                                Circle().fill(lights.1.withLuminance(0.4).color).frame(width: 18)
                            }
                            .blur(radius: 3)
                        }
                    }
                case .picture:
                    if let media = app.background {
                        colorRow("Tint", detail: "Turns your \(media.isVideo ? "video" : "picture") one colour.",
                                 custom: \.tint, current: app.colors.tint ?? AlbumColor.RGB(r: 0.5, g: 0.5, b: 0.5),
                                 followsNote: "Off: its own colours") {
                            ColorChip(background: .black) {
                                if let poster = media.poster {
                                    BackgroundMediaView(media: .picture(poster), darken: 0.2, tint: app.colors.tint)
                                }
                            }
                        }
                    }
                case .black:
                    EmptyView()
                }
            } header: {
                Text("Background colours")
            } footer: {
                Text("Colours you don't change follow the album cover, song by song.")
            }
        }
    }

    private func colorRow<Chip: View>(_ title: String, detail: String, custom: WritableKeyPath<CustomColors, AlbumColor.RGB?>,
                                      current: AlbumColor.RGB, followsNote: String = "From the cover",
                                      @ViewBuilder chip: () -> Chip) -> some View {
        let isCustom = app.colors[keyPath: custom] != nil
        return HStack(spacing: 10) {
            chip()
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                Text(isCustom ? "Your colour" : followsNote)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(isCustom ? AnyShapeStyle(Color.accentColor.opacity(0.25)) : AnyShapeStyle(.quaternary),
                                in: .capsule)
                    .foregroundStyle(isCustom ? .primary : .secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if isCustom {
                Button {
                    app.colors[keyPath: custom] = nil
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Back to the cover's colour")
                .accessibilityLabel("Reset \(title)")
            }
            ColorPicker(title, selection: Binding(
                get: { current.color },
                set: { app.colors[keyPath: custom] = AlbumColor.RGB($0) }), supportsOpacity: false)
                .labelsHidden()
                .help("Pick the colour of \(title.lowercased())")
        }
    }

    private func choose(_ option: StageVisual) {
        guard shuffle else {
            backdrop = .visual
            visual = option
            return
        }
        // The saved list as it is now: two quick clicks mustn't undo each other.
        var next = StageVisual.set(from: shuffledVisuals)
        if backdrop != .visual {
            backdrop = .visual
            next.insert(option)
        } else if next.contains(option) {
            if next.count > 1 { next.remove(option) }  // at least one stays in
        } else {
            next.insert(option)
        }
        shuffledVisuals = StageVisual.text(from: next)
    }

    private var backgroundNote: String {
        switch backdrop {
        case .picture: return app.background?.isVideo == true
            ? "Your own video, silent and on a loop, darkened so the words stay readable. It pauses with the song."
            : "Your own picture, darkened so the words stay readable. Drop another on the tile to change it."
        case .album: return "One flat colour from the cover."
        case .black: return "Black, with the album colour on the words being sung."
        case .visual:
            guard shuffle else { return visual.summary }
            let count = StageVisual.set(from: shuffledVisuals).count
            return count == 1 ? "One light ticked: tick more to shuffle between them." : "\(count) lights ticked: each song picks one."
        }
    }

    @ViewBuilder private var lightOptions: some View {
        Section {
            Toggle(isOn: Binding(get: { app.pulse.isOn }, set: { app.pulse.isOn = $0 })) {
                Text("Move to the music")
                Text(pulseNote)
            }
        }
    }

    private var pulseNote: String {
        guard app.pulse.isOn else {
            return "The light keeps time with the words as they're sung. Turn on to follow the drums instead: macOS asks once to let the app hear the player. Nothing is recorded."
        }
        switch app.pulse.status {
        case .listening: return "Keeping time with the drums."
        case .silent, .failed:
            return "Not hearing anything. Allow LyricsVisualizer in System Settings → Privacy & Security → Screen & System Audio Recording."
        case .off, .waiting:
            return app.model.activeKind == .demo ? "The demo has no sound: the light follows its words."
                : "Starts with the next song that plays."
        }
    }

    var body: some View {
        PreviewPage {
            StageCanvas(app: app, replay: replay)
                .onChange(of: [moves.rawValue, movesMixed ? 1 : 0, Int(moveStrength.amount * 100)]) { replay += 1 }
                .allowsHitTesting(false)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Preview of the full screen")
            HStack(alignment: .top, spacing: 12) {
                ForEach(StageLayout.allCases) { option in
                    LayoutOption(option: option, isSelected: layout == option, typeface: typeface,
                                 palette: app.stagePalette(backdrop)) { layout = option }
                }
            }
            .frame(height: 96)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(layout.summary).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Mini Player") { app.show(.mini) }
                    .controlSize(.large)
                    .fixedSize()
                    .help("The same look in a small window above the others")
                Button("Open Full Screen") { app.show(.stage) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .fixedSize()
                    .help("Press Esc to leave")
            }
        } options: {
            Section("Typeface") { TypefaceGrid(selection: $typeface) }
            backgroundSection
            colorsSection
            lightFolders
            if layout == .lines {
                Section("Text") {
                    Picker("Alignment", selection: $alignment) {
                        ForEach(StageAlignment.allCases) { Text($0.title).tag($0) }
                    }
                    Slider(value: $textScale.rounded(to: TextScale.step), in: TextScale.range) {
                        Text("Text size")
                        Text("\(Int((textScale * 100).rounded()))%").monospacedDigit()
                    }
                }
            }
            if backdrop == .visual { lightOptions }
            if layout == .stardust { stardustOptions }
            if layout == .poster || layout == .word { motion }
            Section {
                Toggle(isOn: $keepControlsVisible) {
                    Text("Keep controls visible")
                    Text("Otherwise they hide when the pointer rests.")
                }
            } footer: {
                Text("The Mini Player uses the same look.")
            }
        }
        .fileImporter(isPresented: $choosingPicture, allowedContentTypes: [.image, .movie]) { result in
            if case .success(let url) = result { usePicture(at: url) }
        }
        .alert("That file can't be used", isPresented: $pictureFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose a picture (JPEG, PNG, HEIC) or a video (MOV, MP4).")
        }
    }

    private var stardustOptions: some View {
        Section {
            Toggle(isOn: $stardustPictures) {
                Text("Pictures instead of some words")
                Text("Love drawn as a heart, night as the moon, home as a house: over 100 of them. The line underneath keeps the words.")
            }
            Toggle(isOn: $stardustLine) {
                Text("Whole line underneath")
                Text("Small, so you can read ahead and sing along.")
            }
        } footer: {
            if reduceMotion { Text("Reduce Motion is on in System Settings, so the specks appear in place.") }
        }
    }

    private var motion: some View {
        Section {
            ForEach(StageMoves.choices, id: \.title) { choice in
                Toggle(choice.title, isOn: Binding(
                    get: { moves.contains(choice.move) },
                    set: { if $0 { moves.insert(choice.move) } else { moves.remove(choice.move) } }))
            }
            if !moves.isEmpty {
                Picker("Strength", selection: $moveStrength) {
                    ForEach(MoveStrength.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if moves.list.count > 1 {
                    Toggle(isOn: $movesMixed) {
                        Text("Mix within a line")
                        Text(layout == .word ? "Each word moves differently. Off: one move per line."
                                             : "Each row moves differently. Off: one move per line.")
                    }
                }
                Button("Play Again") { replay += 1 }
            }
        } header: {
            Text(layout == .word ? "How words arrive" : "How lines arrive")
        } footer: {
            Text(reduceMotion ? "Reduce Motion is on in System Settings, so nothing moves."
                 : moves.isEmpty ? "Lines just appear, the calmest choice for singing along."
                 : "If it makes you queasy while you sing, choose Gentle or turn some off.")
        }
        .disabled(reduceMotion)
    }
}

extension Binding<Double> {
    /// Steps without the row of tick marks `Slider(step:)` draws.
    func rounded(to step: Double) -> Binding<Double> {
        Binding(get: { wrappedValue }, set: { wrappedValue = ($0 / step).rounded() * step })
    }
}

/// The names, each in its own face.
/// A small still of the layout, like the appearance choices in System Settings.
private struct LayoutOption: View {
    let option: StageLayout
    let isSelected: Bool
    let typeface: Typeface
    let palette: StagePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                GeometryReader { proxy in
                    still(in: CGSize(width: proxy.size.width - 20, height: proxy.size.height - 16))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                }
                .foregroundStyle(palette.ink.color)
                .background(palette.field.color)
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .padding(-3)
                    }
                }
                Text(option.title).fontWeight(isSelected ? .semibold : .regular)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(option.title): \(option.summary)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func still(in box: CGSize) -> some View {
        switch option {
        case .poster: poster("sing every word of it out loud", box)
        case .word: poster("loud", box)
        case .stardust: StardustStill(text: "DUST", typeface: typeface)
        case .lines:
            VStack(alignment: .leading, spacing: 3) {
                Text("Every word").opacity(palette.upcoming)
                Text("sing it out loud")
                Text("as it comes").opacity(palette.upcoming)
            }
            .font(typeface.font(size: box.height * 0.2))
            .lineLimit(1)
        }
    }

    private func poster(_ text: String, _ box: CGSize) -> some View {
        PosterText(words: TimedWord.still(text), clock: PlaybackClock(), offset: 0, typeface: typeface,
                   palette: palette, motion: StageMotion(), box: box)
    }
}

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

/// A small sample of the part a colour row changes.
private struct ColorChip<Content: View>: View {
    let background: Color
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            background
            content
        }
        .frame(width: 40, height: 30)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}
