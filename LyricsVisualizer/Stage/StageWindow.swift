import AppKit
import SwiftUI

/// The full screen: a window in native full screen, its own Space, so Mission Control, Esc
/// and display changes behave (HIG).
///
/// Made with AppKit, new each time. SwiftUI's `Window` gave back the window it had closed,
/// and macOS ignored every later request to put that one in full screen (14 Dec).
final class StageController: NSObject, NSWindowDelegate {
    /// Closed, by the user (Esc, ⌘W, the green button) or by `hide()`.
    var onClose: () -> Void = {}

    private var window: NSWindow?
    private var isWanted = false
    private var isMoving = false  // entering or leaving: macOS ignores requests meanwhile
    private var content: (() -> NSView)?

    func show(_ content: @escaping () -> NSView) {
        self.content = content
        isWanted = true
        if window == nil { open() } else { window?.makeKeyAndOrderFront(nil) }
    }

    func hide() {
        isWanted = false
        leave()
    }

    private func open() {
        guard let content else { return }
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let frame = screen.map(Self.fullScreenFrame) ?? CGRect(x: 0, y: 0, width: 1200, height: 750)
        let window = StageWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        window.configureForLyrics(title: "Lyrics", content: content())
        window.setFrame(frame, display: false)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        self.window = window
        window.alphaValue = 0  // or it flashes at full size before macOS animates it in
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        enter(attempt: 0)
    }

    /// Where macOS puts a full screen window: all of the screen, below the camera housing.
    private static func fullScreenFrame(_ screen: NSScreen) -> CGRect {
        var frame = screen.frame
        frame.size.height -= screen.safeAreaInsets.top
        return frame
    }

    private func enter(attempt: Int) {
        guard isWanted, let window, !window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
        // Ignored, because another Space change was going on? Ask again.
        Task { [weak self, weak window] in
            try? await Task.sleep(for: .seconds(0.4))
            guard let self, let window, window === self.window, !self.isMoving,
                  !window.styleMask.contains(.fullScreen) else { return }
            guard attempt < 10 else { window.alphaValue = 1; return }
            self.enter(attempt: attempt + 1)
        }
    }

    private func leave() {
        guard let window, !isMoving else { return }  // else done when the move ends
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } else { window.close() }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        isMoving = true
        window?.alphaValue = 1
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        isMoving = false
        appLog.info("stage: in full screen, frame=\(String(describing: self.window?.frame), privacy: .public)")
        if !isWanted { leave() }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        isMoving = false
        appLog.error("stage: macOS refused full screen")
        if isWanted { enter(attempt: 0) } else { leave() }
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        isMoving = true
        isWanted = false  // unless asked for again before it's gone
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        isMoving = false
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
        isMoving = false
        // Asked for again while it was leaving: start over with a new window.
        if isWanted { Task { self.open() } } else { onClose() }
    }
}

/// Starts out at its full screen size, so the move to full screen doesn't stretch the picture.
/// macOS would otherwise shrink it to fit below the menu bar.
private final class StageWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The Mini Player: the same stage in a small window that stays above the others, on every
/// Space, where you left it.
final class MiniPlayerController: NSObject, NSWindowDelegate {
    var onClose: () -> Void = {}
    /// The green button opens the real full screen.
    var onFullScreen: () -> Void = {}

    private var window: NSWindow?
    private static let frameName = "MiniPlayer"

    func show(_ content: () -> NSView) {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let size = CGSize(width: 520, height: 220)
        let area = NSScreen.main?.visibleFrame ?? .zero
        let window = NSWindow(contentRect: CGRect(x: area.maxX - size.width - 20, y: area.minY + 20,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.configureForLyrics(title: "Mini Player", content: content())
        window.contentMinSize = CGSize(width: 360, height: 176)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.setFrameUsingName(Self.frameName)
        window.setFrameAutosaveName(Self.frameName)
        let zoom = window.standardWindowButton(.zoomButton)
        zoom?.target = self
        zoom?.action = #selector(zoomClicked)
        window.delegate = self
        self.window = window
        showButtons(false)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func hide() { window?.close() }

    /// The window buttons show with the pointer, like QuickTime Player.
    func showButtons(_ visible: Bool) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(kind)?.animator().alphaValue = visible ? 1 : 0
        }
    }

    @objc private func zoomClicked(_ sender: Any?) { onFullScreen() }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
        onClose()
    }
}

private extension NSWindow {
    /// The lyrics reach every edge; the title is only for the Window menu and VoiceOver.
    func configureForLyrics(title: String, content: NSView) {
        self.title = title
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = NSColor(AlbumColor.stageBlack.color)
        contentView = content
    }
}
