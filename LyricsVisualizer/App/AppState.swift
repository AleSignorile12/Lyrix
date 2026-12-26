import SwiftUI
import Observation

/// App-wide state for the control center (brief §2): the page shown, the display mode,
/// the master Lyrics switch, and the overlay panel.
@Observable
final class AppState {
    enum Page: String, CaseIterable, Identifiable {
        case nowPlaying = "Now Playing", fullScreen = "Full Screen", desktop = "Desktop"
        var id: Self { self }
        /// ⌘1–⌘3.
        var shortcut: KeyEquivalent { KeyEquivalent(Character(String(Self.allCases.firstIndex(of: self)! + 1))) }
    }

    /// The ways to show the lyrics outside the main window, one at a time.
    enum DisplayMode: String, CaseIterable, Identifiable {
        case stage, mini, overlay
        var id: Self { self }
        var title: String {
            switch self {
            case .stage: "Full Screen"
            case .mini: "Mini Player"
            case .overlay: "Desktop"
            }
        }
    }

    static let mainWindow = "main"

    let model: PlayerModel
    let lyrics: LyricsStore
    let overlay = OverlayController()
    private let stage = StageController()
    private let mini = MiniPlayerController()
    let voice: VoiceFollower
    let pulse: MusicPulse
    private let widgetSync: WidgetSync

    var page: Page = .nowPlaying
    /// SwiftUI's way to open a window, handed over by the menu commands: the Dock and the Mini
    /// Player (AppKit windows) have none of their own.
    @ObservationIgnored var openMainWindow: () -> Void = {}
    private(set) var displayMode = DisplayMode(rawValue: UserDefaults.standard.string(forKey: "displayMode") ?? "") ?? .stage {
        didSet { UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode") }
    }
    /// The master switch: shows or hides the chosen mode, nothing else.
    private(set) var lyricsOn = false
    /// Lit words on the desktop: the album colour, or plain white.
    var colorSource = ColorSource(rawValue: UserDefaults.standard.string(forKey: Pref.colorSource) ?? "") ?? .album {
        didSet { UserDefaults.standard.set(colorSource.rawValue, forKey: Pref.colorSource) }
    }

    init(model: PlayerModel, lyrics: LyricsStore) {
        self.model = model
        self.lyrics = lyrics
        voice = VoiceFollower(model: model, lyrics: lyrics)
        pulse = MusicPulse(model: model)
        widgetSync = WidgetSync(model: model, lyrics: lyrics)
        makePoster()  // a video saved last time needs its still again
        stage.onClose = { [weak self] in self?.closed(.stage) }
        mini.onClose = { [weak self] in self?.closed(.mini) }
        mini.onFullScreen = { [weak self] in self?.show(.stage) }
        // Polling and lyrics run for the app's whole life, whichever windows are open:
        // the overlay works with every window closed.
        Task { await model.run() }
        Task {
            for await track in Observations({ model.track }) { lyrics.follow(track) }
        }
        Task { [voice] in await voice.run() }
        Task { [pulse] in await pulse.run() }
        Task { [widgetSync] in await widgetSync.run() }
    }

    /// How precise the words are, for the badge: the data's own level, or the voice.
    var syncLabel: String? {
        guard let level = lyrics.words?.level else { return nil }
        return level == .line && voice.status == .listening ? "Following the singer" : level.rawValue
    }

    /// The colour of lit words on the desktop; nil = white. Much lighter than on the stage,
    /// so sung and unsung words differ in brightness too, not only in colour.
    var overlayAccent: Color? {
        guard colorSource == .album, let cover = model.coverColor else { return nil }
        return AlbumColor.guarded(cover, on: OverlayBacking.boxOverWhite, minimum: 8).color
    }

    /// Shuffle: one light per song, picked from the chosen ones, never the same twice running.
    /// Kept out of observation: the stage asks while drawing and the answer never changes for
    /// the same song.
    @ObservationIgnored private var shuffled: (song: String, visual: StageVisual)?
    func shuffledVisual(from chosen: Set<StageVisual>) -> StageVisual {
        let pool = StageVisual.allCases.filter { chosen.isEmpty || chosen.contains($0) }
        let song = model.track?.id ?? ""
        if let shuffled, shuffled.song == song, pool.contains(shuffled.visual) { return shuffled.visual }
        let fresh = pool.count > 1 ? pool.filter { $0 != shuffled?.visual } : pool
        let pick = fresh.randomElement() ?? .silk
        shuffled = (song, pick)
        return pick
    }

    func stagePalette(_ backdrop: Backdrop) -> StagePalette {
        // A colour picked for the background leads: words left alone are worked out from it
        // (light on dark, dark on light), as they would be from the cover.
        let base: StagePalette = switch backdrop {
        case .album: .album(colors.background ?? model.coverColor)
        case .black: .black(model.albumColor)
        case .visual: .visual(colors.light ?? model.coverColor)
        case .picture: .picture(model.coverColor)
        }
        return base.applying(colors, backdrop: backdrop)
    }

    /// The two colours the moving lights are drawn in: the cover's, or the one picked.
    var visualColors: (AlbumColor.RGB, AlbumColor.RGB) {
        StagePalette.visualColors(model.coverColor, light: colors.light, second: colors.lightSecond)
    }

    /// Colours picked by hand; the rest follow the album cover.
    var colors = CustomColors.load() {
        didSet { colors.save() }
    }

    /// The user's own background picture or video, if one was chosen.
    var background: BackgroundMedia? = BackgroundStore.load() {
        didSet { makePoster() }
    }

    /// A video's tile needs a still of it, made in the background.
    func makePoster() {
        guard case .video(let url, nil) = background else { return }
        Task {
            guard let poster = await BackgroundStore.poster(of: url),
                  case .video(url, nil) = background else { return }
            background = .video(url, poster: poster)
        }
    }

    /// Shows that mode right away, switching from the other one.
    func show(_ mode: DisplayMode) {
        displayMode = mode
        setLyrics(true)
    }

    func setLyrics(_ on: Bool) {
        lyricsOn = on
        if !isShowing(.mini) { mini.hide() }
        if !isShowing(.stage) { stage.hide() }
        if !isShowing(.overlay) { overlay.hide() }
        guard on else { return }
        switch displayMode {
        case .stage: stage.show { NSHostingView(rootView: StageView(app: self)) }
        case .mini: mini.show { NSHostingView(rootView: StageView(app: self, isMini: true)) }
        case .overlay: overlay.show(model: model, lyrics: lyrics, app: self)
        }
    }

    func isShowing(_ mode: DisplayMode) -> Bool { lyricsOn && displayMode == mode }

    /// Brings the main window back on Now Playing: closed, in the Dock or behind other windows.
    func showNowPlaying() {
        page = .nowPlaying
        reopenMainWindow()
    }

    /// The same, on the page it was left on.
    func reopenMainWindow() {
        NSApp.activate()
        openMainWindow()
    }

    func showMiniButtons(_ visible: Bool) { mini.showButtons(visible) }

    /// "Move on Screen…": shows the overlay (switching to it) and unlocks it.
    func editOverlayPosition() {
        show(.overlay)
        overlay.setEditing(true)
    }

    /// Closed, maybe by the user (Esc, ⌘W, a window button): the switch follows.
    private func closed(_ mode: DisplayMode) {
        if displayMode == mode { lyricsOn = false }
    }
}
