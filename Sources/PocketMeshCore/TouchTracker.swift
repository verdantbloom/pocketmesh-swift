/// Turns fingers on the glass into taps and drags. Knows nothing of what they do.
public struct TouchTracker: Sendable {
    public enum Gesture: Equatable, Sendable {
        /// Fingers that came and went without moving. `at` is where the first one was.
        case tap(fingers: Int, at: Vec2)
        /// One or two fingers moved, from where they were to where they are.
        case drag(from: [Vec2], to: [Vec2])
    }

    /// How far a finger may slide, in points, and still be tapping.
    static let slop = 10.0
    /// Longer than this, in seconds, is not a tap.
    static let longestTap = 0.5

    private struct Finger {
        let id: Int
        let start: Vec2
        var at: Vec2
    }

    private var fingers: [Finger] = []
    private var isDragging = false
    private var most = 0
    private var firstPlace = Vec2.zero
    private var firstTime = 0.0

    public init() {}

    public mutating func began(_ id: Int, at place: Vec2, time: Double) {
        if fingers.isEmpty {
            isDragging = false
            most = 0
            firstPlace = place
            firstTime = time
        }
        fingers.append(Finger(id: id, start: place, at: place))
        most = max(most, fingers.count)
    }

    /// All fingers that moved at once belong in one call.
    public mutating func moved(_ places: [Int: Vec2]) -> Gesture? {
        let old = fingers.prefix(2).map(\.at)
        for i in fingers.indices {
            guard let place = places[fingers[i].id] else { continue }
            fingers[i].at = place
            if (place - fingers[i].start).length > TouchTracker.slop { isDragging = true }
        }
        let new = fingers.prefix(2).map(\.at)
        return isDragging && old != new ? .drag(from: old, to: new) : nil
    }

    public mutating func ended(_ id: Int, time: Double) -> Gesture? {
        guard let i = fingers.firstIndex(where: { $0.id == id }) else { return nil }
        fingers.remove(at: i)
        guard fingers.isEmpty, !isDragging, time - firstTime <= TouchTracker.longestTap else { return nil }
        return .tap(fingers: most, at: firstPlace)
    }

    public mutating func cancelled() {
        fingers = []
        isDragging = true
    }
}
