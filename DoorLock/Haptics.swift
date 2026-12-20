import UIKit
import CoreHaptics

enum Haptics {
    static func tap()    { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.8) }
    static func delete() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.5) }
    static func bio()    { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func error()  { UINotificationFeedbackGenerator().notificationOccurred(.error) }

    private static var engine: CHHapticEngine?

    /// Нарастающий пульс + мягкая вибрация, пока идёт зелёное переливание
    static func unlock() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            UINotificationFeedbackGenerator().notificationOccurred(.success); return
        }
        do {
            if engine == nil {
                engine = try CHHapticEngine()
                engine?.resetHandler = { try? Haptics.engine?.start() }
            }
            try engine?.start()
            var events: [CHHapticEvent] = []
            for i in 0..<4 {
                events.append(CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.4 + 0.2 * Float(i)),
                                 CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)],
                    relativeTime: Double(i) * 0.09))
            }
            events.append(CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.5),
                             CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2)],
                relativeTime: 0.4, duration: 0.6))
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine?.makePlayer(with: pattern)
            try player?.start(atTime: 0)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
