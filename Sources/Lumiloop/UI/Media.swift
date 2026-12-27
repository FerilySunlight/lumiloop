import AVFoundation
import SwiftUI

struct Cover: View {
    let item: Wallpaper
    let file: URL?
    @State private var image: CGImage?

    var body: some View {
        Color.white.opacity(0.05)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                }
            }
            .clipped()
            .task(id: item.id) {
                let loaded = await Thumbnails.shared.image(id: item.id, file: file, remote: item.thumbURL)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
    }
}

/// Беззвучное зацикленное превью.
struct LoopingVideo: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }
    func updateNSView(_ view: PlayerView, context: Context) {}
    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?

        init(url: URL) {
            super.init(frame: .zero)
            let video = AVPlayerLayer(player: player)
            video.videoGravity = .resizeAspectFill
            layer = video
            wantsLayer = true
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }

        required init?(coder: NSCoder) { nil }
        // Клики достаются карточке, а не видео.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        func stop() { looper?.disableLooping(); player.pause(); player.removeAllItems() }
    }
}
