// Generated from tools/studio-motion/timing.json with node timing.mjs.
import SwiftUI

enum StudioTiming {
    static let press = 110 / 1000.0
    static let settle = 220 / 1000.0
    static let page = 185 / 1000.0
    static let confirm = 380 / 1000.0
    static let count = 145 / 1000.0
    static let reveal = 340 / 1000.0
    static let stagger = 45 / 1000.0
    static let step = 160 / 1000.0
    static let magnet: CGFloat = 4
    static let pageLift: CGFloat = 6
    static let countLift: CGFloat = 5
    static let reach: CGFloat = 11
    static let pressScale: CGFloat = 0.972
    static let bounce: Double = 0.09
    static var spring: Animation { .spring(duration: settle, bounce: bounce) }
    static func out(_ duration: Double) -> Animation {
        .timingCurve(0.18, 0.77, 0.24, 1, duration: duration)
    }
}
