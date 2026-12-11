import CoreGraphics
import Foundation

public enum DeviceClass: Sendable, Equatable { case phone, pad }

/// Size tokens for one device/orientation. Phone portrait values come from
/// the reference screenshots (iPhone Duo, 1398 px @3x). iOS 27 insets the
/// keyboard container ~7 pt per side, so the keyboard view is 452 pt wide;
/// inside it: side margin 4 pt (0.9%), key 39 pt, gap 6 pt (1.33%), key 45 pt
/// tall, 11 pt row gap, 56 pt toolbar. See docs/design-spec.md.
public struct LayoutMetrics: Equatable, Sendable {
    public var sideMargin: CGFloat
    public var keyGap: CGFloat
    public var rowGap: CGFloat
    public var keyHeight: CGFloat
    public var toolbarHeight: CGFloat
    public var topPadding: CGFloat
    public var bottomPadding: CGFloat
    public var cornerRadius: CGFloat
    public var letterFontSize: CGFloat
    public var functionFontSize: CGFloat

    public static func standard(width: CGFloat, device: DeviceClass, landscape: Bool) -> LayoutMetrics {
        switch (device, landscape) {
        case (.phone, false):
            return LayoutMetrics(
                sideMargin: max(3, (width * 0.009).rounded()), keyGap: max(5, (width * 0.0133).rounded()),
                rowGap: 11, keyHeight: width < 380 ? 42 : 45, toolbarHeight: width < 380 ? 50 : 56,
                topPadding: 0, bottomPadding: 6, cornerRadius: 5,
                letterFontSize: 24, functionFontSize: 16)
        case (.phone, true):
            return LayoutMetrics(
                sideMargin: (width * 0.02).rounded(), keyGap: 6,
                rowGap: 5, keyHeight: 33, toolbarHeight: 38,
                topPadding: 0, bottomPadding: 4, cornerRadius: 5,
                letterFontSize: 20, functionFontSize: 15)
        case (.pad, false):
            return LayoutMetrics(
                sideMargin: (width * 0.012).rounded(), keyGap: 10,
                rowGap: 10, keyHeight: 58, toolbarHeight: 52,
                topPadding: 2, bottomPadding: 8, cornerRadius: 7,
                letterFontSize: 26, functionFontSize: 18)
        case (.pad, true):
            return LayoutMetrics(
                sideMargin: (width * 0.01).rounded(), keyGap: 12,
                rowGap: 11, keyHeight: 72, toolbarHeight: 54,
                topPadding: 2, bottomPadding: 8, cornerRadius: 8,
                letterFontSize: 28, functionFontSize: 19)
        }
    }

    /// Height of the key area for `rows` rows (excluding the toolbar).
    public func keysHeight(rows: Int) -> CGFloat {
        topPadding + CGFloat(rows) * keyHeight + CGFloat(max(0, rows - 1)) * rowGap + bottomPadding
    }

    public func totalHeight(rows: Int) -> CGFloat { toolbarHeight + keysHeight(rows: rows) }
}

public struct PlacedKey: Equatable, Sendable {
    public var key: KeySpec
    /// Visible key frame.
    public var frame: CGRect
    /// Touch target: the frame grown to fill gaps, spacers and edges so
    /// every point in the keyboard maps to exactly one key.
    public var hitFrame: CGRect
    public var row: Int
}

public struct ComputedLayout: Equatable, Sendable {
    public var keys: [PlacedKey]
    public var size: CGSize
    /// Width of one key pitch in points (key width + gap).
    public var pitch: CGFloat
    public var rowPitch: CGFloat

    public init(keys: [PlacedKey], size: CGSize, pitch: CGFloat, rowPitch: CGFloat) {
        self.keys = keys; self.size = size; self.pitch = pitch; self.rowPitch = rowPitch
    }

    public static let empty = ComputedLayout(keys: [], size: .zero, pitch: 1, rowPitch: 1)
    /// The key under `point`, falling back to the nearest key center.
    public func key(at point: CGPoint) -> PlacedKey? {
        if let hit = keys.first(where: { $0.hitFrame.contains(point) }) { return hit }
        return keys.min { distance($0.frame, point) < distance($1.frame, point) }
    }

    /// Offset from a key's center in pitch units, for the spatial autocorrect model.
    public func touchOffset(_ point: CGPoint, in key: PlacedKey) -> (dx: Double, dy: Double) {
        let dx = Double((point.x - key.frame.midX) / max(pitch, 1))
        let dy = Double((point.y - key.frame.midY) / max(rowPitch, 1))
        return (max(-1.5, min(1.5, dx)), max(-1.5, min(1.5, dy)))
    }

    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = r.midX - p.x, dy = r.midY - p.y
        return dx * dx + dy * dy
    }
}

public enum LayoutEngine {
    public static func layout(rows: [KeyboardRow], width: CGFloat, metrics m: LayoutMetrics, rowUnits: Double = 10) -> ComputedLayout {
        let usable = width - 2 * m.sideMargin + m.keyGap
        let pitch = usable / CGFloat(rowUnits)
        let rowPitch = m.keyHeight + m.rowGap
        var placed: [PlacedKey] = []
        let height = m.keysHeight(rows: rows.count)

        for (r, row) in rows.enumerated() {
            let y = m.topPadding + CGFloat(r) * rowPitch
            let total = row.items.reduce(0) { $0 + $1.width }
            // Rows narrower than the grid are centered.
            var x = m.sideMargin + CGFloat(max(0, rowUnits - total)) * pitch / 2
            let rowStart = placed.count
            for item in row.items {
                let w = CGFloat(item.width) * pitch
                if case .key(let key) = item {
                    let frame = CGRect(x: x, y: y, width: w - m.keyGap, height: m.keyHeight).integralIfNeeded
                    placed.append(PlacedKey(key: key, frame: frame, hitFrame: frame, row: r))
                }
                x += w
            }
            // Horizontal hit areas: split gaps/spacers at their midpoint, extend edges to the bounds.
            let rowKeys = rowStart ..< placed.count
            for i in rowKeys {
                let left = i == rowKeys.lowerBound ? 0 : (placed[i - 1].frame.maxX + placed[i].frame.minX) / 2
                let right = i == rowKeys.upperBound - 1 ? width : (placed[i].frame.maxX + placed[i + 1].frame.minX) / 2
                let top = r == 0 ? 0 : y - m.rowGap / 2
                let bottom = r == rows.count - 1 ? height : y + m.keyHeight + m.rowGap / 2
                placed[i].hitFrame = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            }
        }
        return ComputedLayout(keys: placed, size: CGSize(width: width, height: height), pitch: pitch, rowPitch: rowPitch)
    }
}

extension CGRect {
    /// Snap to half points to keep key edges crisp without drifting.
    var integralIfNeeded: CGRect {
        CGRect(x: (minX * 2).rounded() / 2, y: (minY * 2).rounded() / 2, width: (width * 2).rounded() / 2, height: (height * 2).rounded() / 2)
    }
}
