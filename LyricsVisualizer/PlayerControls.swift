import SwiftUI

/// Previous, Play/Pause and Next for whichever player the app follows.
struct PlayerControls: View {
    let model: PlayerModel

    var body: some View {
        let isPlaying = model.clock.isRunning
        HStack(spacing: 6) {
            button("Previous", "backward.fill", size: 34) { await model.send(.previousTrack) }
            Button { Task { await model.send(.playPause) } } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .background(.quaternary, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(PressableStyle())
            .help(isPlaying ? "Pause" : "Play")
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            button("Next", "forward.fill", size: 34) { await model.send(.nextTrack) }
        }
        .disabled(model.activeKind == nil)
    }

    private func button(_ title: String, _ symbol: String, size: CGFloat, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(PressableStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Dims and gives a little while pressed; the plain style gives no feedback on a symbol.
struct PressableStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Elapsed / total with a bar to move around in the song: click or drag. The song only
/// moves when the mouse is released; while dragging, the time on the left shows where to.
struct SeekBar: View {
    let model: PlayerModel
    let duration: Double
    /// Times on either side of the bar instead of under it (the full screen).
    var isInline = false

    /// Where the user is dragging to, in seconds; nil = follow the song.
    @State private var target: Double?
    @State private var isHovered = false
    @State private var seeking: Task<Void, Never>?
    /// One press of VoiceOver's up/down or the arrow keys.
    private static let step = 5.0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let position = min(max(target ?? model.clock.position(), 0), max(duration, 1))
            let layout = isInline ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 2))
            layout {
                if isInline { time(position, isTarget: target != nil) }
                // Drawn by hand: the system progress view kept redrawing every frame (11 Dec).
                GeometryReader { proxy in
                    let x = proxy.size.width * position / max(duration, 1)
                    let isActive = isHovered || target != nil
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary).frame(height: isActive ? 6 : 4)
                        Capsule().fill(.tint).frame(width: x, height: isActive ? 6 : 4)
                        Circle().fill(.white)
                            .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                            .frame(width: 14, height: 14)
                            .offset(x: min(max(x - 7, 0), proxy.size.width - 14))
                            .opacity(isActive ? 1 : 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { target = Self.seconds(at: $0.location.x, width: proxy.size.width, duration: duration) }
                        .onEnded { seek(to: Self.seconds(at: $0.location.x, width: proxy.size.width, duration: duration)) })
                }
                .frame(height: 18)  // easier to hit than the 4 pt bar
                .onHover { isHovered = $0 }
                if isInline {
                    time(duration)
                } else {
                    HStack {
                        time(position, isTarget: target != nil)
                        Spacer()
                        time(duration)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position in the song")
            .accessibilityValue("\(Self.spoken(position)) of \(Self.spoken(duration))")
            .accessibilityAdjustableAction { direction in
                seek(to: position + (direction == .increment ? Self.step : -Self.step))
            }
        }
        .disabled(model.activeKind == nil)
        .onChange(of: duration) { target = nil }
    }

    private func time(_ seconds: Double, isTarget: Bool = false) -> some View {
        Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond))
            .font(.caption.monospacedDigit())
            .foregroundStyle(isTarget || isInline ? .primary : .secondary)
    }

    nonisolated static func seconds(at x: Double, width: Double, duration: Double) -> Double {
        guard width > 0 else { return 0 }
        // Not the very end: that would skip to the next song.
        return min(max(x / width, 0), 1) * max(duration - 1, 0)
    }

    private func seek(to seconds: Double) {
        let wanted = min(max(seconds, 0), max(duration - 1, 0))
        target = wanted
        seeking?.cancel()
        seeking = Task {
            await model.send(.seek(wanted))
            // The player takes a moment to report the new position: hold the bar until it
            // does (at most 1 s), or it would flick back to the old place.
            for _ in 0..<10 where abs(model.clock.position() - wanted) > 1.5 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            if !Task.isCancelled { target = nil }
        }
    }

    private static func spoken(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}

/// Player volume slider (0–100) with click-to-mute speaker icon.
struct VolumeSlider: View {
    let model: PlayerModel
    var isCompact = false

    @State private var dragged: Double?
    @State private var isHovered = false
    @State private var lastNonZero = 80.0
    @State private var sending: Task<Void, Never>?

    private var level: Double { min(max(dragged ?? model.volume, 0), 100) }

    private var iconName: String {
        switch level {
        case ..<1: "speaker.slash.fill"
        case ..<34: "speaker.wave.1.fill"
        case ..<67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if level > 0 {
                    lastNonZero = level
                    apply(0)
                } else {
                    apply(max(lastNonZero, 20))
                }
            } label: {
                Image(systemName: iconName)
                    .font(.system(size: isCompact ? 13 : 12, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(PressableStyle())
            .help(level > 0 ? "Mute" : "Unmute")
            .accessibilityLabel(level > 0 ? "Mute" : "Unmute")

            GeometryReader { proxy in
                let fraction = level / 100
                let x = proxy.size.width * fraction
                let isActive = isHovered || dragged != nil
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary).frame(height: isActive ? 6 : 4)
                    Capsule().fill(.tint).frame(width: x, height: isActive ? 6 : 4)
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                        .frame(width: 12, height: 12)
                        .offset(x: min(max(x - 6, 0), proxy.size.width - 12))
                        .opacity(isActive ? 1 : 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let v = min(max(value.location.x / max(proxy.size.width, 1), 0), 1) * 100
                        dragged = v
                        apply(v, throttle: true)
                    }
                    .onEnded { value in
                        let v = min(max(value.location.x / max(proxy.size.width, 1), 0), 1) * 100
                        dragged = nil
                        apply(v, throttle: false)
                    })
            }
            .frame(height: 18)
            .onHover { isHovered = $0 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int(level.rounded())) percent")
        .accessibilityAdjustableAction { direction in
            apply(level + (direction == .increment ? 5 : -5))
        }
        .disabled(model.activeKind == nil)
    }

    private func apply(_ value: Double, throttle: Bool = false) {
        let clamped = min(max(value, 0), 100)
        if clamped > 0 { lastNonZero = clamped }
        sending?.cancel()
        sending = Task {
            if throttle { try? await Task.sleep(for: .milliseconds(40)) }
            guard !Task.isCancelled else { return }
            await model.send(.setVolume(Int(clamped.rounded())))
        }
    }
}
