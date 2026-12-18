import Foundation

public struct RateHistory {
    public struct Sample {
        public let time: Double
        public let speed: Double
    }

    public private(set) var samples: [Sample] = []
    public private(set) var peak = 0.0
    public private(set) var scale = 0.0
    private var lastBytes: Int64 = 0
    public static let window = 30.0
    public init() {}

    public mutating func record(bytes: Int64, time: Double) {
        defer { lastBytes = bytes }
        guard let previous = samples.last else {
            samples.append(Sample(time: time, speed: 0))
            return
        }
        let dt = time - previous.time
        guard dt > 0 else { return }
        let rate = Double(max(0, bytes - lastBytes)) / dt
        let alpha = peak == 0 ? 1 : 1 - exp(-dt / 0.45)
        let speed = previous.speed + alpha * (rate - previous.speed)
        peak = max(peak, speed)
        samples.append(Sample(time: time, speed: speed))
        while samples.count > 2 && samples[1].time < time - Self.window - 1 { samples.removeFirst() }
        let visiblePeak = samples.lazy.map(\.speed).max() ?? 0
        scale = max(visiblePeak, scale * exp(-dt / 4))
    }
}
