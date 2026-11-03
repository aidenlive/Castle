@preconcurrency import MediaPlayer
import CastleKit

/// Now Playing info and remote commands while a session is active (spec F4).
///
/// iOS shows these on the Lock Screen and in Control Center for the app that most recently played
/// audio. During AirPlay the app's own AVPlayer qualifies; for Castle-channel, Google Cast and DLNA
/// sessions the phone plays nothing itself, so iOS may not surface them. Castle sets them anyway so
/// they appear whenever the system does show them.
@MainActor
final class NowPlayingCenter {
    private weak var session: CastSession?
    private var targets: [(MPRemoteCommand, Any)] = []

    func attach(_ session: CastSession) {
        detach()
        self.session = session
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { s in await s.play() }
        add(center.pauseCommand) { s in await s.pause() }
        add(center.togglePlayPauseCommand) { s in await s.togglePlay() }
        add(center.nextTrackCommand) { s in await s.next() }
        add(center.previousTrackCommand) { s in await s.previous() }
        add(center.stopCommand) { s in await s.stop() }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.preferredIntervals = [30]
        add(center.skipBackwardCommand) { s in await s.skip(by: -10_000) }
        add(center.skipForwardCommand) { s in await s.skip(by: 30_000) }
        let seekTarget = center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let ms = Int(e.positionTime * 1000)
            Task { @MainActor in await self?.session?.seek(to: ms) }
            return .success
        }
        targets.append((center.changePlaybackPositionCommand, seekTarget))
        update(session)
    }

    func detach() {
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        session = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func update(_ session: CastSession) {
        guard session === self.session else { return }
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = session.hasNext
        center.previousTrackCommand.isEnabled = session.hasPrevious
        let canSeek = session.capabilities.seek && !(session.currentItem?.isLive ?? false)
        center.changePlaybackPositionCommand.isEnabled = canSeek
        center.skipForwardCommand.isEnabled = canSeek
        center.skipBackwardCommand.isEnabled = canSeek

        guard let item = session.currentItem else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(session.position()) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: session.state == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: item.isLive,
            MPNowPlayingInfoPropertyMediaType: item.kind == .audio ? MPNowPlayingInfoMediaType.audio.rawValue : MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if let subtitle = item.subtitle { info[MPMediaItemPropertyArtist] = subtitle }
        if let d = session.status?.durationMs ?? item.durationMs { info[MPMediaItemPropertyPlaybackDuration] = Double(d) / 1000 }
        if let i = session.status?.index { info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = i }
        info[MPNowPlayingInfoPropertyPlaybackQueueCount] = session.queue.count
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @Sendable @MainActor (CastSession) async -> Void) {
        let target = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in
                guard let s = self?.session else { return }
                await action(s)
            }
            return .success
        }
        targets.append((command, target))
    }
}
