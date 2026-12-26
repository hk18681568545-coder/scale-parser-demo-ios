import Foundation

/// Optional callback interface for ScaleParser.
/// All methods have default empty implementations, so you only implement what you need.
/// Callbacks run on the thread that called `feed()` / `parseFrame()`; no queue switching is performed.
public protocol ScaleParseListener: AnyObject {
    /// Called for every complete frame (including invalid ones).
    func scaleParser(_ parser: ScaleParser, didParse frame: ScaleFrame)
    /// Called for a valid 0x80 live-weight frame.
    func scaleParser(_ parser: ScaleParser, didReceiveLiveWeight frame: ScaleFrame, kg: Double, lb: Double, stable: Bool)
    /// Called for a valid 0x82 final-result frame (overload frames excluded).
    func scaleParser(_ parser: ScaleParser, didReceiveMeasurement frame: ScaleFrame, kg: Double, lb: Double)
    /// Called when a complete frame fails the length or checksum check.
    func scaleParser(_ parser: ScaleParser, didReceiveInvalidFrame frame: ScaleFrame)
}

public extension ScaleParseListener {
    func scaleParser(_ parser: ScaleParser, didParse frame: ScaleFrame) {}
    func scaleParser(_ parser: ScaleParser, didReceiveLiveWeight frame: ScaleFrame, kg: Double, lb: Double, stable: Bool) {}
    func scaleParser(_ parser: ScaleParser, didReceiveMeasurement frame: ScaleFrame, kg: Double, lb: Double) {}
    func scaleParser(_ parser: ScaleParser, didReceiveInvalidFrame frame: ScaleFrame) {}
}
