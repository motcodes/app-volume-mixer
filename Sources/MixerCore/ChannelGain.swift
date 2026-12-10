import Synchronization

/// Lock-free gain target shared between the UI/engine and the IO thread.
public final class ChannelGain: @unchecked Sendable {
    private let target = Atomic<UInt32>(Float(1).bitPattern)

    public init() {}

    public func setTarget(_ f: Float) {
        target.store(f.bitPattern, ordering: .relaxed)
    }

    public func targetValue() -> Float {
        Float(bitPattern: target.load(ordering: .relaxed))
    }

    /// Slider position (0...1) to linear gain; squared taper.
    public static func gain(forSlider v: Float) -> Float {
        let c = min(max(v, 0), 1)
        return c * c
    }
}
