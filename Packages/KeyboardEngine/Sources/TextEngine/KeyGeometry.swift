import Foundation

/// Where a typed key was touched, relative to that key's center, in key
/// pitches (1.0 = one key width horizontally / one row vertically).
public struct TouchOffset: Equatable, Sendable {
    public var dx: Double
    public var dy: Double
    public init(dx: Double, dy: Double) { self.dx = dx; self.dy = dy }
    public static let zero = TouchOffset(dx: 0, dy: 0)
}

/// One keystroke of the word being composed.
public struct TypedKey: Equatable, Sendable {
    public var text: String
    public var touch: TouchOffset?
    public init(_ text: String, touch: TouchOffset? = nil) { self.text = text; self.touch = touch }
}

/// Key centers of a layout in key-pitch units, used by the spatial
/// autocorrect model. Independent of the on-screen size so the same model
/// works on iPhone, iPad, Duo and in landscape.
public struct KeyGeometry: Sendable {
    public struct Point: Sendable { public var x: Double; public var y: Double }
    private var centers: [UInt8: Point]
    /// Horizontal extent of the space bar's center line, on the row below the letters.
    public var spaceBar: ClosedRange<Double>?
    private var spaceBarY: Double

    public init(rows: [(keys: String, xOffset: Double)], spaceBar: ClosedRange<Double>? = nil) {
        var c: [UInt8: Point] = [:]
        for (rowIndex, row) in rows.enumerated() {
            for (i, ch) in row.keys.utf8.enumerated() {
                c[ch] = Point(x: row.xOffset + Double(i) + 0.5, y: Double(rowIndex) + 0.5)
            }
        }
        centers = c
        self.spaceBar = spaceBar
        spaceBarY = Double(rows.count) + 0.5
    }

    public func center(of byte: UInt8) -> Point? { centers[byte] }

    /// Squared distance (in key pitches) from a touch on `byte` to the space
    /// bar, or nil when the layout has no space bar or the key is unknown.
    public func squaredDistanceToSpace(from byte: UInt8, touch: TouchOffset) -> Double? {
        guard let spaceBar, let c = centers[byte] else { return nil }
        let x = c.x + touch.dx, y = c.y + touch.dy
        let dx = x < spaceBar.lowerBound ? spaceBar.lowerBound - x : (x > spaceBar.upperBound ? x - spaceBar.upperBound : 0)
        let dy = max(0, spaceBarY - y)
        return dx * dx + dy * dy
    }

    /// The reference QWERTY layout: row 2 is indented half a key, row 3
    /// starts after a 1.25-wide shift key plus a 0.25 spacer, and the space
    /// bar sits under "c" through "n".
    public static let qwerty = KeyGeometry(rows: [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)], spaceBar: 3.5 ... 7.5)
}
