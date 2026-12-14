import MediaPlayer
import SwiftUI

/// Stops narration after a set time so the phone goes quiet once the kid is asleep.
enum SleepTimer: Int, CaseIterable, Identifiable {
    case off = 0
    case tenMinutes = 10
    case twentyMinutes = 20
    case thirtyMinutes = 30

    var id: Int { rawValue }
    var duration: Duration? { self == .off ? nil : .seconds(rawValue * 60) }
    var label: String { self == .off ? "Off" : "\(rawValue) Min" }
}

/// Lock screen and Control Center show the story and can pause or resume the reading.
@MainActor
final class NowPlaying {
    private var targets: [(MPRemoteCommand, Any)] = []

    nonisolated static func info(title: String, page: Int, pageCount: Int, isPlaying: Bool) -> [String: Any] {
        [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Page \(page + 1) of \(pageCount)",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
    }

    func attach(play: @escaping () -> Void, pause: @escaping () -> Void, toggle: @escaping () -> Void) {
        let center = MPRemoteCommandCenter.shared()
        let handlers: [(MPRemoteCommand, () -> Void)] = [
            (center.playCommand, play), (center.pauseCommand, pause), (center.togglePlayPauseCommand, toggle),
        ]
        for (command, action) in handlers {
            command.isEnabled = true
            let target = command.addTarget { _ in
                action()
                return .success
            }
            targets.append((command, target))
        }
    }

    func update(title: String, page: Int, pageCount: Int, isPlaying: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = Self.info(title: title, page: page, pageCount: pageCount, isPlaying: isPlaying)
        center.playbackState = isPlaying ? .playing : .paused
    }

    func detach() {
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}

/// A black screen for a dark bedroom. Narration keeps going; a tap brings the page back.
struct LightsOffView: View {
    let isPlaying: Bool
    let wake: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: Space.m) {
                Image(systemName: isPlaying ? "moon.zzz.fill" : "moon.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Palette.haze.opacity(0.35))
                Text("Tap to Wake")
                    .font(Typeface.ui(.footnote, weight: .medium))
                    .foregroundStyle(Palette.haze.opacity(0.35))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: wake)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lights Off")
        .accessibilityHint("Double-tap to show the page.")
        .accessibilityAddTraits(.isButton)
    }
}
