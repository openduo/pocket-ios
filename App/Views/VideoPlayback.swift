// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

import AVKit
import UIKit

/// Plays a video full screen with the system's player: its own controls, close button and swipe.
@MainActor
enum VideoPlayback {
    static func play(_ file: URL, ambient: Bool) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let vc = AVPlayerViewController()
        vc.player = AVPlayer(url: file)
        vc.allowsPictureInPicturePlayback = false
        vc.delegate = Session.shared
        if !ambient { Session.shared.begin() }
        top.present(vc, animated: true) { vc.player?.play() }
    }

    /// The audio session while a video plays: heard with the ring switch off, as in other apps, and
    /// other audio comes back at the end. Ambient mode owns the session; then the video plays into it.
    @MainActor
    private final class Session: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        static let shared = Session()
        private var active = false

        func begin() {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .moviePlayback)
            active = (try? s.setActive(true)) != nil
        }

        func playerViewController(_ vc: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator c: UIViewControllerTransitionCoordinator) {
            c.animate(alongsideTransition: nil) { [self] context in
                guard !context.isCancelled else { return }
                vc.player?.pause()
                vc.player = nil
                if active { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
                active = false
                AppLog.shared.log("video_closed")
            }
        }
    }
}
