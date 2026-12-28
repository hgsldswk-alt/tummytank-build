import CoreGraphics
import Foundation

private extension Clarity {
    var mist: CGFloat {
        switch self {
        case .clear: return 0
        case .hazy: return 0.52
        case .murky: return 1
        }
    }

    var pace: CGFloat { 1 - mist * 0.68 }
}

private func smooth(_ x: CGFloat) -> CGFloat {
    let v = min(1, max(0, x))
    return v * v * (3 - 2 * v)
}

private struct SwimSlot {
    let x: CGFloat
    let y: CGFloat
    let diameter: CGFloat

    init(_ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat) {
        self.x = x * SwimRoute.bounds.width
        self.y = y * SwimRoute.bounds.height
        self.diameter = diameter
    }

    static func layout(for count: Int) -> [SwimSlot] {
        switch count {
        case 0: return []
        case 1: return [SwimSlot(0.50, 0.49, 344)]
        case 2: return [SwimSlot(0.65, 0.56, 244), SwimSlot(0.31, 0.35, 218)]
        default: return full
        }
    }

    private static let full: [SwimSlot] = {
        var slots = [
            SwimSlot(0.613, 0.610, 171), SwimSlot(0.243, 0.278, 180),
            SwimSlot(0.820, 0.260, 198), SwimSlot(0.375, 0.480, 131),
            SwimSlot(0.567, 0.280, 132), SwimSlot(0.180, 0.490, 119),
            SwimSlot(0.436, 0.800, 104)
        ]
        var i = 0
        while slots.count < 30 {
            i += 1
            let u = (CGFloat(i) * 0.7548776662).truncatingRemainder(dividingBy: 1)
            let v = (CGFloat(i) * 0.5698402910).truncatingRemainder(dividingBy: 1)
            let next = SwimSlot(0.08 + 0.84 * u, 0.08 + 0.84 * v, CGFloat(54 + i * 11 % 29))
            let free = slots.allSatisfy { other in
                let distance = hypot(next.x - other.x, next.y - other.y)
                return distance > (next.diameter + other.diameter) * 0.53 + 14
            }
            if free { slots.append(next) }
        }
        return slots
    }()
}

struct SwimRoute: Equatable {
    static let bounds = CGRect(x: 0, y: 0, width: 1344, height: 680)
    let member: TankMember
    private let depth: CGFloat
    private let seed: CGFloat
    private let initial: CGPoint
    private let diameter: CGFloat
    private let direction: CGFloat

    static func layout(_ members: [TankMember]) -> [SwimRoute] {
        var order = Array(members.suffix(30).reversed())
        for (slot, kind) in [(1, 8), (2, 1), (5, 9)] where slot < order.count {
            if let i = order[1...].firstIndex(where: { $0.species == kind }) {
                order.swapAt(slot, i)
            }
        }
        let slots = SwimSlot.layout(for: order.count)
        return order.indices.reversed().map { index in
            SwimRoute(slot: slots[index], index: index, member: order[index])
        }
    }

    private init(slot: SwimSlot, index: Int, member: TankMember) {
        self.member = member
        seed = CGFloat((index * 7 + member.species * 3) % 19)
        depth = index < 7 ? 1 : 0.20 + 0.36 * seed / 18
        direction = slot.x < 672 ? 1 : -1
        diameter = slot.diameter
        initial = CGPoint(x: slot.x, y: slot.y)
    }

    func cruising(at time: CGFloat) -> SwimPose {
        let t = time * (0.84 + seed * 0.022)
        let edge = diameter * 0.55
        let span = Self.bounds.width - 2 * edge
        let start = min(1, max(0, (initial.x - edge) / span))
        let distance = start + direction * (0.065 + 0.023 * depth) * t
        let travel = distance - 2 * (distance / 2).rounded(.down)
        let u = 1 - abs(1 - travel)
        let turn = smooth(min(u, 1 - u) / 0.058)
        let facing = (travel > 1 ? direction : -direction) * (0.28 + 0.72 * turn)
        let x = edge + span * u
        let wave = sin(t * 1.1 + seed)
        let y = min(680 - edge, max(edge, initial.y + (wave - sin(seed)) * 20))
        return SwimPose(x: x, y: y, facing: facing, tilt: wave * 4, length: diameter, depth: depth)
    }
}

struct SwimPose: Equatable {
    let x: CGFloat
    let y: CGFloat
    let facing: CGFloat
    let tilt: CGFloat
    let length: CGFloat
    let depth: CGFloat

    private static func turn(_ value: CGFloat) -> CGFloat {
        value < 0 ? min(-0.25, value) : max(0.25, value)
    }

    private func toward(_ target: Self, progress: CGFloat, lift: CGFloat = 0) -> Self {
        if progress <= 0 { return self }
        if progress >= 1 { return target }
        func blend(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return Self(x: blend(x, target.x), y: blend(y, target.y) - lift,
                    facing: Self.turn(blend(facing, target.facing)), tilt: blend(tilt, target.tilt),
                    length: blend(length, target.length), depth: blend(depth, target.depth))
    }

    func swimming(to target: Self, age: CGFloat) -> Self {
        let progress = smooth(age / SwimFrame.duration)
        if progress == 0 { return self }
        if progress == 1 { return target }
        let arc = sin(.pi * progress)
        let room = max(0, min(y - length * 0.55, target.y - target.length * 0.55))
        let lift = min(room, 32, hypot(x - target.x, y - target.y) * 0.15) * arc
        let pose = toward(target, progress: progress, lift: lift)
        let direction = max(-1, min(1, (x - target.x) / 60))
        let bank = direction * 8 * sin(2 * CGFloat.pi * progress)
        return Self(x: pose.x, y: pose.y, facing: pose.facing, tilt: pose.tilt + bank,
                    length: pose.length, depth: pose.depth)
    }

    func entering(at age: CGFloat) -> Self {
        let drop = smooth(age / 0.25)
        let loop = smooth((age - 0.25) / 0.54) * 2 * CGFloat.pi
        let join = smooth((age - 0.79) / (SwimFrame.duration - 0.79))
        let entry = Self(x: 672 + sin(loop) * 212, y: -144 + drop * 410 + (1 - cos(loop)) * 89,
                         facing: Self.turn(-cos(loop)), tilt: 18 * sin(loop) - 15 * (1 - drop),
                         length: 288, depth: 1)
        return entry.toward(self, progress: join)
    }
}

struct SwimFrame {
    static let duration: CGFloat = 1.16
    let time: CGFloat
    let mist: CGFloat
    let age: CGFloat
    let arrival: UUID?
    let origins: [UUID: SwimPose]
    let still: Bool

    var joined: UUID? { age >= Self.duration ? arrival : nil }
    var rippleAge: CGFloat? {
        guard let arrival, origins[arrival] == nil, age < 1 else { return nil }
        return age
    }

    func pose(for route: SwimRoute) -> SwimPose {
        let target = route.cruising(at: time)
        guard age < Self.duration, let id = route.member.recordID else { return target }
        if let origin = origins[id] { return origin.swimming(to: target, age: age) }
        return id == arrival ? target.entering(at: age) : target
    }
}

struct TankMotion {
    struct Input: Equatable {
        let routes: [SwimRoute]
        let clarity: Clarity
        let arrival: UUID?
        let still: Bool
        let reduced: Bool

        var frozen: Bool { reduced || (still && arrival == nil) }
    }

    let input: Input
    private let start: Date
    private let swimStart: Date
    private let phase: CGFloat
    private let startMist: CGFloat
    private let origins: [UUID: SwimPose]

    init(_ input: Input, after previous: Self?, at date: Date) {
        self.input = input
        start = date
        let old = previous?.frame(at: date)
        phase = old?.time ?? 0
        startMist = old?.mist ?? input.clarity.mist
        if let previous, !input.frozen, !previous.input.frozen,
           previous.input.routes == input.routes, previous.input.arrival == input.arrival {
            swimStart = previous.swimStart
            origins = previous.origins
            return
        }
        swimStart = date
        var poses: [UUID: SwimPose] = [:]
        if !input.frozen, let previous, let old,
           previous.input.routes != input.routes || input.arrival != nil {
            for route in previous.input.routes {
                if let id = route.member.recordID { poses[id] = old.pose(for: route) }
            }
        }
        origins = poses
    }

    func frame(at date: Date) -> SwimFrame {
        let elapsed = max(0, CGFloat(date.timeIntervalSince(start)))
        let age = input.frozen ? SwimFrame.duration : max(0, CGFloat(date.timeIntervalSince(swimStart)))
        let still = input.still || input.reduced
        let time = still ? 0 : phase + elapsed * input.clarity.pace
        let density = input.clarity.mist
        let mist = input.frozen ? density : startMist + (density - startMist) * smooth(elapsed)
        return SwimFrame(time: time, mist: mist, age: age,
                         arrival: input.arrival, origins: origins, still: still)
    }
}
