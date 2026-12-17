import AppKit
import SwiftUI

/// Mode B, the desktop overlay (brief §4): borderless, never takes focus, lets clicks
/// through, on every Space and over full-screen apps. "Edit position" makes it
/// draggable until Return.
@Observable
final class OverlayController {
    private(set) var isVisible = false
    private(set) var isEditing = false
    /// Placed in the lower half of the screen.
    private(set) var isLow = false
    /// The widest the lyrics may be on this screen.
    private(set) var maxWidth = 1200.0
    @ObservationIgnored private var panel: OverlayPanel?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isPlacing = false

    private static let positionsKey = "overlayPositions"

    func show(model: PlayerModel, lyrics: LyricsStore, app: AppState) {
        let panel = panel ?? makePanel(model: model, lyrics: lyrics, app: app)
        isVisible = true
        panel.orderFrontRegardless()
        place()
        spikeLog.info("overlay shown: visible=\(panel.isVisible) onActiveSpace=\(panel.isOnActiveSpace) behavior=\(panel.collectionBehavior.rawValue) frame=\(String(describing: panel.frame), privacy: .public)")
    }

    func hide() {
        setEditing(false)
        isVisible = false
        panel?.orderOut(nil)
    }

    /// Edit position: shows the resize/alignment frame and lets Return or Esc lock it.
    func setEditing(_ on: Bool) {
        guard let panel, isEditing != on else { return }
        isEditing = on
        panel.allowKey = on
        if on {
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        } else {
            savePosition()
            panel.resignKey()
        }
    }

    func resetPosition() {
        var positions = UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: [Double]] ?? [:]
        if let screen = panel?.screen ?? NSScreen.main { positions[screen.key] = nil }
        UserDefaults.standard.set(positions, forKey: Self.positionsKey)
        place()
    }

    private func makePanel(model: PlayerModel, lyrics: LyricsStore, app: AppState) -> OverlayPanel {
        // The view reports its own size (`contentSize`), and the panel is set to it here.
        // Letting the hosting view resize the window itself looped with `place()`.
        let host = NSHostingView(rootView: OverlayView(app: app, controller: self))
        host.sizingOptions = []
        let panel = OverlayPanel(contentView: host)
        panel.onKey = { [weak self] key in self?.handle(key) ?? false }
        self.panel = panel
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            })
        // Switching Spaces (or into another app's full screen): bring it along again.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.followSpace() }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.panelDidMove() }
            })
        return panel
    }

    /// Called by the view when its size changes (text size, editing hint): resize the
    /// panel around the saved centre.
    func contentSize(_ size: CGSize) {
        guard let panel, size.width > 1, size.height > 1 else { return }
        let current = panel.frame
        guard abs(current.width - size.width) > 0.5 || abs(current.height - size.height) > 0.5 else { return }
        isPlacing = true
        panel.setContentSize(size)
        if isEditing {  // keep it where it's being dragged; the position is saved on lock
            panel.setFrameOrigin(CGPoint(x: current.midX - size.width / 2, y: current.midY - size.height / 2))
        } else {
            place()
        }
        isPlacing = false
    }

    private func panelDidMove() {
        guard !isPlacing, isVisible, let panel, let screen = panel.screen else { return }
        let area = screen.visibleFrame
        let low = panel.frame.midY < area.midY
        if isLow != low { isLow = low }
        savePosition()
    }

    private func followSpace() {
        guard isVisible, let panel else { return }
        panel.orderFrontRegardless()
        place()
        spikeLog.info("overlay after Space change: visible=\(panel.isVisible) onActiveSpace=\(panel.isOnActiveSpace) frame=\(String(describing: panel.frame), privacy: .public)")
    }

    private func handle(_ key: OverlayPanel.Key) -> Bool {
        guard isEditing else { return false }
        let defaults = UserDefaults.standard
        let size = defaults.object(forKey: Pref.overlaySize) as? Double ?? Pref.overlaySizeDefault
        switch key {
        case .lock: setEditing(false)
        case .bigger: defaults.set(min(size + 2, Pref.overlaySizeRange.upperBound), forKey: Pref.overlaySize)
        case .smaller: defaults.set(max(size - 2, Pref.overlaySizeRange.lowerBound), forKey: Pref.overlaySize)
        }
        return true
    }

    /// Positions are stored per display as the panel's centre, 0…1 inside the visible
    /// frame, so it never covers the menu bar or the Dock (brief §4). Default: top centre.
    private func place() {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let size = panel.frame.size
        let saved = (UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: [Double]])?[screen.key]
        var center = CGPoint(x: area.midX, y: area.maxY - 12 - size.height / 2)
        if let saved, saved.count == 2 {
            center = CGPoint(x: area.minX + area.width * saved[0], y: area.minY + area.height * saved[1])
        }
        if isLow != (center.y < area.midY) { isLow.toggle() }
        if maxWidth != area.width - 40 { maxWidth = area.width - 40 }
        var origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        origin.x = min(max(origin.x, area.minX), area.maxX - size.width)
        origin.y = min(max(origin.y, area.minY), area.maxY - size.height)
        isPlacing = true
        panel.setFrameOrigin(origin)
        isPlacing = false
    }

    private func savePosition() {
        guard let panel, let screen = panel.screen else { return }
        let area = screen.visibleFrame
        let frame = panel.frame
        var positions = UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: [Double]] ?? [:]
        positions[screen.key] = [(frame.midX - area.minX) / area.width, (frame.midY - area.minY) / area.height]
        UserDefaults.standard.set(positions, forKey: Self.positionsKey)
    }
}

private extension NSScreen {
    /// The display's ID, steady while it stays connected.
    var key: String {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? localizedName
    }
}

final class OverlayPanel: NSPanel {
    enum Key { case lock, bigger, smaller }
    var onKey: ((Key) -> Bool)?
    /// Only true while editing position, so dragging the lyrics never steals focus.
    var allowKey = false

    init(contentView: NSView) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 600, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.contentView = contentView
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = false
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    /// Only so Return/+/- work while editing; normal press-and-drag never steals focus.
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        let key: Key? = switch event.keyCode {
        case 36, 76, 53: .lock  // Return, Enter, Esc
        default: switch event.charactersIgnoringModifiers {
            case "+", "=": .bigger
            case "-": .smaller
            default: nil
            }
        }
        if let key, onKey?(key) == true { return }
        super.keyDown(with: event)
    }
}

/// The floating panel: the lines, plus the outline and hint while it's being placed.
struct OverlayView: View {
    let app: AppState
    let controller: OverlayController

    @AppStorage(Pref.overlaySize) private var fontSize = Pref.overlaySizeDefault

    var body: some View {
        VStack(spacing: 10) {
            OverlayLines(app: app, fontSize: fontSize, width: min(fontSize * 26, controller.maxWidth),
                         isLow: controller.isLow, isPlacing: controller.isEditing, isDraggable: true)
                .overlay {
                    if controller.isEditing {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(.black, lineWidth: 2))
                    }
                }
            if controller.isEditing {
                Text("Drag to move · + or − to resize · Return to lock")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.85), in: .capsule)
            }
        }
        .padding(8)
        // Edit position: drag anywhere in the frame; normally only the lyrics box itself catches drags.
        .contentShape(.rect, eoFill: false)
        .allowsHitTesting(true)
        .gesture(WindowDragGesture(), isEnabled: controller.isEditing)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { controller.contentSize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Like good subtitles: the line being sung, filling word by word, and a smaller second
/// line. Long lines wrap instead of shrinking. Also the Desktop page's preview.
struct OverlayLines: View {
    let app: AppState
    let fontSize: Double
    let width: Double
    /// In the lower half of the screen the lines sit at the bottom of their space, so a
    /// short line doesn't float above where the long ones end.
    var isLow = false
    var isPlacing = false
    var isDraggable = false

    @AppStorage(Pref.overlayContext) private var context = ContextLine.previous
    @AppStorage(Pref.overlayBacking) private var backing = OverlayBacking.box
    @AppStorage(Pref.overlayScrim) private var scrim = 0.6
    @AppStorage(Pref.overlayTypeface) private var typeface = Typeface.helvetica
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var lineIndex: Int?

    private var model: PlayerModel { app.model }
    private var lyrics: LyricsStore { app.lyrics }
    /// Increase Contrast and Reduce Transparency always get the solid box.
    private var usedBacking: OverlayBacking { contrast == .increased || reduceTransparency ? .box : backing }
    private var outline: CGFloat { usedBacking == .box ? 0 : fontSize * 0.05 }

    var body: some View {
        let hasContext = context != .none
        lines
            .padding(.horizontal, fontSize * 0.5)
            .padding(.vertical, fontSize * 0.28)
            .background { background }
            .contentShape(RoundedRectangle(cornerRadius: fontSize * 0.28, style: .continuous))
            .gesture(WindowDragGesture(), isEnabled: isDraggable)
            // Room for two wrapped lines and the second line, always: the panel stays put.
            .frame(width: width, height: fontSize * (hasContext ? 4.1 : 3.1), alignment: isLow ? .bottom : .top)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .followCues(lyrics.words?.lines.map(\.start) ?? [], clock: model.clock,
                        offset: lyrics.totalOffset + WordTiming.leadIn, current: $lineIndex)
    }

    @ViewBuilder
    private var background: some View {
        if isPlacing || activeLine != nil {
            switch usedBacking {
            case .box:
                RoundedRectangle(cornerRadius: fontSize * 0.28, style: .continuous)
                    .fill(.black.opacity(contrast == .increased || reduceTransparency ? 1 : OverlayBacking.boxOpacity))
            case .shade:
                RoundedRectangle(cornerRadius: fontSize * 0.6, style: .continuous)
                    .fill(.black.opacity(scrim))
                    .padding(-fontSize * 0.1)
                    .blur(radius: fontSize * 0.2)
            case .none:
                EmptyView()
            }
        }
    }

    private func line(_ index: Int) -> WordLine? {
        guard let lines = lyrics.words?.lines, lines.indices.contains(index), !lines[index].words.isEmpty else { return nil }
        return lines[index]
    }
    private var activeLine: WordLine? { line(lineIndex ?? 0) }

    @ViewBuilder
    private var lines: some View {
        let index = lineIndex ?? 0
        VStack(spacing: fontSize * 0.12) {
            if context == .previous, lineIndex != nil { contextLine(line(index - 1)) }
            if let activeLine {
                KaraokeText(words: activeLine.words, clock: model.clock, offset: lyrics.totalOffset,
                            lit: app.overlayAccent, upcomingOpacity: KaraokeStyle.overlayUpcoming, outline: outline)
                    .font(typeface.font(size: fontSize))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .id(index)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else if isPlacing {
                Text("Lyrics appear here").font(typeface.font(size: fontSize))
                    .textRenderer(StaticRenderer(opacity: 1, outline: outline))
            }
            if context == .next { contextLine(line(index + 1)) }
        }
        .animation(.easeOut(duration: 0.18), value: index)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func contextLine(_ line: WordLine?) -> some View {
        if let line, activeLine != nil {
            Text(line.words.map(\.text).joined(separator: " "))
                .font(typeface.font(size: fontSize * 0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .textRenderer(StaticRenderer(
                    opacity: contrast == .increased ? KaraokeStyle.contextIncreased : KaraokeStyle.context,
                    outline: outline * 0.7))
        }
    }
}
