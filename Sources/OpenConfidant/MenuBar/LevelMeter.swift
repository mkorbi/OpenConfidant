import SwiftUI

/// A simple horizontal input-level meter (0...1).
struct LevelMeter: View {
    var level: Double
    var active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(active ? Color.accentColor : Color.secondary)
                    .frame(width: max(2, geo.size.width * clamped))
                    .animation(.linear(duration: 0.05), value: clamped)
            }
        }
        .frame(height: 6)
        .accessibilityLabel("Input level")
    }

    private var clamped: Double { min(1, max(0, level)) }
}
