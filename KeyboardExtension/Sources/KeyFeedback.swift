import AudioToolbox
import UIKit

/// Key click and haptic feedback.
///
/// Sounds use system sound IDs (no Full Access needed, respects the ring/silent
/// switch). Haptics may require Full Access on some iOS versions; failures are
/// silent, so typing is never affected.
final class KeyFeedback {
    enum Kind { case character, delete, modifier }

    var soundEnabled = false
    var hapticsEnabled = true
    private lazy var generator = UIImpactFeedbackGenerator(style: .light)

    func prepare() {
        if hapticsEnabled { generator.prepare() }
    }

    func play(_ kind: Kind) {
        if soundEnabled {
            switch kind {
            case .character: AudioServicesPlaySystemSound(1104)
            case .delete: AudioServicesPlaySystemSound(1155)
            case .modifier: AudioServicesPlaySystemSound(1156)
            }
        }
        if hapticsEnabled {
            generator.impactOccurred(intensity: kind == .character ? 0.55 : 0.7)
            generator.prepare()
        }
    }
}
