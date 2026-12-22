import SwiftUI

extension Binding<Double> {
    /// Steps without the row of tick marks `Slider(step:)` draws.
    func rounded(to step: Double) -> Binding<Double> {
        Binding(get: { wrappedValue }, set: { wrappedValue = ($0 / step).rounded() * step })
    }
}
