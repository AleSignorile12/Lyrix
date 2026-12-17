import SwiftUI

struct DebugView: View {
    @Bindable var model: PlayerModel
    let lyrics: LyricsStore

    /// False once the window is closed (the view itself stays alive).
    @State private var isOnScreen = false

    var body: some View {
        Form {
            playerSection
            trackSection
            clockSection
            logSection
        }
        .formStyle(.grouped)
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .toolbar { controls }
    }

    private var playerSection: some View {
        Section("Player") {
            Picker("Follow", selection: $model.choice) {
                ForEach(PlayerModel.Choice.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            LabeledContent("Active", value: model.activeKind?.rawValue ?? "none")
            ForEach(PlayerKind.realPlayers) { kind in
                LabeledContent(kind.rawValue) {
                    HStack {
                        Text(statusText(for: kind)).foregroundStyle(.secondary)
                        if model.permission[kind] == .notAsked {
                            Button("Allow Access…") { Task { await model.requestAccess(to: kind) } }
                        }
                        if model.permission[kind] == .denied {
                            Button("Open System Settings") { model.openAutomationSettings() }
                        }
                    }
                }
            }
            if let message = model.message {
                Text(message).foregroundStyle(.red)
            }
        }
    }

    private var trackSection: some View {
        Section("Track") {
            if let track = model.track {
                LabeledContent("Title", value: track.title)
                LabeledContent("Artist", value: track.artist)
                LabeledContent("Album", value: track.album)
                LabeledContent("Duration", value: "\(time(track.duration))  (raw \(track.rawDuration.formatted()))")
                LabeledContent("ID", value: track.id)
                LabeledContent("Track read", value: ms(model.trackReadMs))
                LabeledContent("Lyrics lookup", value: model.track == nil ? "–" : "\(ms(lyrics.lookupMs)) from \(lyrics.source.isEmpty ? "–" : lyrics.source)")
            } else {
                Text("No track").foregroundStyle(.secondary)
            }
        }
    }

    private var clockSection: some View {
        Section("Clock") {
            LabeledContent("State", value: model.lastSample?.state.rawValue ?? "–")
            // Measured 10 Dec: each update re-lays out the whole Form (~14 ms). Every frame
            // (.animation, up to 120 Hz) cost ~42% CPU, 20 Hz still ~18%. 4 Hz is enough to
            // read; exact numbers are in the log. It stops while paused.
            // Also stopped while the window is closed: SwiftUI keeps this view alive after
            // closing, and it kept re-laying out the Form while music played (~15% CPU).
            TimelineView(.animation(minimumInterval: 0.25, paused: !model.clock.isRunning || !isOnScreen)) { _ in
                LabeledContent("Interpolated", value: time(model.clock.position()))
                    .monospacedDigit()
            }
            LabeledContent("Last polled", value: model.lastSample.map { time($0.position) } ?? "–")
                .monospacedDigit()
            LabeledContent("Error at last poll", value: model.lastErrorMs.map { String(format: "%+.1f ms", $0) } ?? "– (snapped)")
                .monospacedDigit()
            LabeledContent("Mean |error| / max", value: String(format: "%.1f / %.1f ms  (%d samples, %d snaps)",
                                                               model.stats.meanAbsErrorMs, model.stats.absErrorMaxMs,
                                                               model.stats.samples, model.stats.snaps))
            LabeledContent("Position call mean / max", value: String(format: "%.2f / %.2f ms",
                                                                     model.stats.meanPositionLatencyMs, model.stats.positionLatencyMaxMs))
            LabeledContent("Full poll mean / max", value: String(format: "%.2f / %.2f ms",
                                                                 model.stats.meanTotalLatencyMs, model.stats.totalLatencyMaxMs))
        }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        ToolbarItemGroup {
            Button("Play/Pause", systemImage: "playpause") { Task { await model.send(.playPause) } }
            Button("Seek +20 s", systemImage: "goforward") { Task { await model.send(.seekForward) } }
            Button("Next Track", systemImage: "forward.end") { Task { await model.send(.nextTrack) } }
            Button("Reset Stats", systemImage: "arrow.counterclockwise") { model.resetStats() }
            Button("Test Lyrics", systemImage: "text.badge.checkmark") {
                if let track = model.track { lyrics.useTestLyrics(for: track) }
            }
        }
    }

    private var logSection: some View {
        Section("Log (newest first)") {
            ForEach(model.log.reversed()) { entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.time, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(entry.text).textSelection(.enabled)
                }
                .font(.callout)
            }
        }
    }

    private func statusText(for kind: PlayerKind) -> String {
        switch model.permission[kind] {
        case .granted: "allowed"
        case .notAsked: "not asked yet"
        case .denied: "denied"
        case .notRunning, nil: "not running"
        case .other(let code): "error \(code)"
        }
    }

    private func time(_ seconds: Double) -> String {
        let s = max(0, seconds)
        return String(format: "%d:%06.3f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
    }

    private func ms(_ value: Double?) -> String {
        value.map { String(format: "%.2f ms", $0) } ?? "–"
    }
}
