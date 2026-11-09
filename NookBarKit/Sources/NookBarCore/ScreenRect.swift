/// A rectangle in screen points. NookBarCore keeps to Foundation, so it has its own instead of CoreGraphics' `CGRect`;
/// the adapters convert at the edge.
public struct ScreenRect: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let zero = ScreenRect(x: 0, y: 0, width: 0, height: 0)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    /// Whether every value is a finite number.
    public var isFinite: Bool {
        [x, y, width, height].allSatisfy(\.isFinite)
    }

    /// Whether the two rectangles share some area.
    public func intersects(_ other: ScreenRect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }
}

/// A point in screen points, in the coordinates the type that holds it names.
public struct ScreenPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}
