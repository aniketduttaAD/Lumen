import AVFoundation
import AppKit
import SwiftUI

struct PreviewPlayerView: NSViewRepresentable {
    let url: URL
    var isActive: Bool = true

    func makeNSView(context: Context) -> LoopingPlayerView {
        let view = LoopingPlayerView()
        view.load(url)
        if isActive {
            view.play()
        } else {
            view.pause()
        }
        return view
    }

    func updateNSView(_ nsView: LoopingPlayerView, context: Context) {
        nsView.load(url)
        if isActive {
            nsView.play()
        } else {
            nsView.pause()
        }
    }

    static func dismantleNSView(_ nsView: LoopingPlayerView, coordinator: ()) {
        nsView.stop()
    }
}

final class LoopingPlayerView: NSView {
    private let playerLayer = AVPlayerLayer()
    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stop()
    }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }

    func load(_ url: URL) {
        if currentURL == url, queuePlayer != nil {
            return
        }
        currentURL = url
        looper?.disableLooping()
        looper = nil
        queuePlayer?.pause()
        queuePlayer?.replaceCurrentItem(with: nil)
        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer(playerItem: item)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: item)
        queuePlayer = player
        playerLayer.player = player
    }

    func play() {
        queuePlayer?.play()
    }

    func pause() {
        queuePlayer?.pause()
    }

    func stop() {
        queuePlayer?.pause()
        looper?.disableLooping()
        looper = nil
        queuePlayer?.replaceCurrentItem(with: nil)
        queuePlayer = nil
        playerLayer.player = nil
        currentURL = nil
    }
}
