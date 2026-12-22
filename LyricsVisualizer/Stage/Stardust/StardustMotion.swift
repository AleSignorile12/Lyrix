import Foundation
import simd

/// Each picture keeps moving in its own way once drawn: the heart beats, the sun turns, the
/// sea rolls. Moves the strokes' targets, so the strokes keep their hand-drawn wobble on top.
enum StardustMotion: Equatable {
    case none, beat, turn, rock, sway, flicker, roll, bounce, drift, twinkle, fall, drip, breathe

    static func of(_ symbol: String) -> StardustMotion {
        switch symbol {
        case "heart.fill", "heart.slash.fill": .beat
        case "sun.max.fill": .turn
        case "moon.fill", "moon.stars.fill", "moon.zzz.fill", "bed.double.fill", "hand.wave.fill", "key.fill", "lock.fill",
             "globe.europe.africa.fill", "clock.fill": .rock
        case "figure.dance", "leaf.fill", "camera.macro", "person.2.fill", "wineglass.fill", "guitars.fill", "music.mic": .sway
        case "flame.fill": .flicker
        case "water.waves", "road.lanes", "rainbow": .roll
        case "music.note", "party.popper.fill", "gift.fill", "headphones", "figure.run", "pawprint.fill",
             "gamecontroller.fill", "face.smiling", "dollarsign.circle.fill": .bounce
        case "airplane", "car.fill", "bird.fill", "cloud.fill", "envelope.fill", "phone.fill", "crown.fill": .drift
        case "star.fill", "sparkles", "bolt.fill", "snowflake", "diamond.fill": .twinkle
        case "cloud.rain.fill", "cloud.bolt.rain.fill": .fall
        case "drop.fill": .drip
        case "lightbulb.fill", "trophy.fill", "burst.fill": .twinkle
        case "tram.fill", "bus.fill", "bicycle", "sailboat.fill": .drift
        case "beach.umbrella.fill", "flag.fill", "figure.2.arms.open", "smoke.fill": .sway
        case "umbrella.fill", "bell.fill", "hand.raised.fill", "eyeglasses": .rock
        case "wind", "figure.pool.swim": .roll
        case "birthday.cake.fill", "figure.walk", "soccerball", "radio.fill": .bounce
        case "mouth.fill", "megaphone.fill", "ear.fill": .beat
        case "dice.fill": .turn
        case "teddybear.fill", "tree.fill", "pencil": .sway
        case "cloud.sun.fill", "tortoise.fill": .drift
        case "moon.haze.fill", "ticket.fill", "scissors", "paintpalette.fill", "hourglass": .rock
        case "battery.100.bolt": .twinkle
        case "message.fill", "bag.fill", "hare.fill": .bounce
        case "fish.fill": .roll
        default: .breathe
        }
    }

    /// Where a target point is `time` seconds after the picture was drawn. `phase` is the
    /// stroke's own number in 0..<1, for moves where each stroke goes its own way.
    func apply(_ point: SIMD2<Float>, in size: CGSize, time t: Float, phase: Float) -> SIMD2<Float> {
        let w = Float(size.width), h = Float(size.height)
        let c = SIMD2(w, h) / 2
        var d = point - c
        func rotated(_ a: Float) -> SIMD2<Float> { SIMD2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)) }
        // Starts from rest, so the strokes land on the still picture and the move grows in.
        let ease = min(t / 0.5, 1)
        switch self {
        case .none:
            return point
        case .beat:  // lub-dub, about 70 a minute
            let k = (t * 1.15).truncatingRemainder(dividingBy: 1)
            let lub = exp(-k * 9) * 0.14
            let dub = k > 0.28 ? exp(-(k - 0.28) * 14) * 0.09 : 0
            d *= 1 + (lub + dub) * ease
        case .turn:
            d = rotated(t * 0.5 * ease)
        case .rock:
            d = rotated(0.16 * sin(t * 1.7) * ease)
        case .sway:
            d = rotated(0.13 * sin(t * 3.2) * ease)
            d.x += 0.02 * h * sin(t * 3.2) * ease
        case .flicker:
            let up = max(0, -d.y) / (h * 0.4)  // the tips move most
            d.x += h * 0.025 * up * sin(t * 9 + d.y * 0.05 + phase * 2) * ease
            d.y *= 1 + 0.07 * sin(t * 11 + phase * 6) * ease
        case .roll:
            d.y += h * 0.05 * sin(d.x / w * 14 + t * 3.5) * ease
        case .bounce:
            let hop = abs(sin(t * 3.4))
            d.y -= h * 0.06 * hop * ease
            d.x *= 1 + 0.04 * (1 - hop) * ease
            d.y *= 1 - 0.04 * (1 - hop) * ease
        case .drift:
            d.x += w * 0.04 * sin(t * 1.3) * ease
            d.y += h * 0.02 * sin(t * 2.6) * ease
        case .twinkle:
            d *= 1 + 0.08 * sin(t * 4.5) * ease
            d = rotated(0.12 * sin(t * 2.2) * ease)
        case .fall:  // the lower half keeps falling, a little further each stroke
            d.y += h * 0.02 * sin(t * 2) * ease  // the whole picture bobs
            // Only the rain under the cloud falls, each streak at its own point in the fall.
            if d.y > h * 0.06 { d.y += h * 0.1 * (t * 0.9 + phase).truncatingRemainder(dividingBy: 1) * ease }
        case .drip:  // a tear sliding down and back
            d.y += h * 0.05 * (0.5 - 0.5 * cos(t * 1.8)) * ease
            d *= 1 + 0.03 * sin(t * 3.6) * ease
        case .breathe:
            d *= 1 + 0.04 * sin(t * 2.4) * ease
        }
        return c + d
    }
}
