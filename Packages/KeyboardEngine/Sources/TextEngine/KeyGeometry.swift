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

    public init(rows: [(keys: String, xOffset: Double)]) {
        var c: [UInt8: Point] = [:]
        for (rowIndex, row) in rows.enumerated() {
            for (i, ch) in row.keys.utf8.enumerated() {
                c[ch] = Point(x: row.xOffset + Double(i) + 0.5, y: Double(rowIndex) + 0.5)
            }
        }
        centers = c
    }

    public func center(of byte: UInt8) -> Point? { centers[byte] }

    /// The reference QWERTY layout: row 2 is indented half a key and row 3
    /// starts after a 1.25-wide shift key plus a 0.25 spacer.
    public static let qwerty = KeyGeometry(rows: [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)])
}
