import SwiftUI

struct TankView: View {
    let theme: Int
    let clarity: Clarity
    let arrival: UUID?
    let still: Bool
    private let onJoined: (@MainActor (UUID) -> Void)?
    private let photo: Image
    private let water: WaterLayer?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var motion: TankMotion?

    init(species: [Int], theme: Int, clarity: Clarity, still: Bool = false,
         curtained: Bool = false, miniature: Bool = false, silhouette: Bool = false) {
        let samples = species.suffix(30).map { TankMember(recordID: nil, species: $0) }
        self.init(members: samples, theme: theme, clarity: clarity, still: still,
                  curtained: curtained, miniature: miniature, silhouette: silhouette)
    }

    init(members: [TankMember], theme: Int, clarity: Clarity, arrival: UUID? = nil,
         still: Bool = false, curtained: Bool = false, miniature: Bool = false, silhouette: Bool = false,
         onJoined: (@MainActor (UUID) -> Void)? = nil) {
        self.onJoined = onJoined
        let index = (0...5).contains(theme) ? theme : 0
        self.theme = index
        self.clarity = clarity
        self.arrival = arrival
        self.still = still
        photo = Art.image(curtained ? "TankCurtain" : "Tank\(index)", miniature: miniature)
        let ink = (index == 1 || index == 5) ? Color.white.opacity(0.86) : Color(red: 0.06, green: 0.15, blue: 0.23)
        water = curtained ? nil : WaterLayer(members, miniature: miniature, silhouette: silhouette ? ink : nil)
    }

    private var description: String {
        guard let water else { return L("拉上帘子的鱼缸") }
        if water.school.isEmpty { return L("小潜水员") }
        return [themeName(theme), L("游动的伙伴"), String(water.school.count)].joined(separator: " · ")
    }

    var body: some View {
        photo.resizable().aspectRatio(1.6, contentMode: .fit)
            .brightness(scheme == .dark ? -0.10 : 0)
            .overlay {
                if let water { aquarium(water) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: description))
            .accessibilityAddTraits(.isImage)
    }

    @MainActor
    private func aquarium(_ water: WaterLayer) -> some View {
        let input = TankMotion.Input(routes: water.routes, clarity: clarity, arrival: arrival,
                                     still: still, reduced: reduced)
        let current: TankMotion
        if let motion, motion.input == input {
            current = motion
        } else {
            current = TankMotion(input, after: motion, at: Date())
        }
        return Group {
            if input.frozen {
                picture(water, frame: current.frame(at: Date()))
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: scene != .active)) { tick in
                    picture(water, frame: current.frame(at: tick.date))
                }
            }
        }
        .onChange(of: input, initial: true) { _, _ in motion = current }
    }

    @MainActor
    private func picture(_ water: WaterLayer, frame: SwimFrame) -> some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            context.scaleBy(x: size.width / 1600, y: size.height / 1000)
            context.translateBy(x: 128, y: 90)
            context.clip(to: Path(SwimRoute.bounds))
            water.draw(in: context, frame: frame)
        }
        .onChange(of: frame.joined, initial: true) { _, id in
            if let id { onJoined?(id) }
        }
    }
}

private struct WaterLayer {
    let routes: [SwimRoute]
    let school: [Swimmer]
    let diver: Image?
    let plant: Image
    let bubble: Image
    let silhouette: Color?

    init(_ members: [TankMember], miniature: Bool, silhouette: Color?) {
        self.silhouette = silhouette
        diver = members.isEmpty ? Art.image("Diver", miniature: miniature) : nil
        plant = Art.image("WaterPlant", miniature: miniature)
        bubble = Art.image("AirBubble", miniature: miniature)
        routes = SwimRoute.layout(members)
        school = routes.map { Swimmer(route: $0, miniature: miniature, silhouette: silhouette != nil) }
    }

    func draw(in context: GraphicsContext, frame: SwimFrame) {
        let time = frame.time
        WaterPlantArt.draw(plant, in: context, time: time, still: frame.still)

        if let diver {
            var visitor = context
            visitor.translateBy(x: 672, y: 350 + 16 * sin(time * 1.7))
            visitor.rotate(by: .degrees(Double(-7 + 3 * sin(time))))
            visitor.drawSprite(visitor.resolve(diver), length: 320)
        }
        for fish in school {
            fish.draw(in: context, frame: frame, silhouette: silhouette)
        }
        if frame.mist > 0 { haze(in: context, density: frame.mist, time: time) }
        bubbles(in: context, time: time)
        if let age = frame.rippleAge { ripple(in: context, age: age) }
    }

    private func bubbles(in context: GraphicsContext, time: CGFloat) {
        let air = context.resolve(bubble)
        for i in 0..<14 {
            let seed = CGFloat(i)
            let rise = seed * 0.313 + time * (0.072 + 0.003 * seed)
            let p = rise.truncatingRemainder(dividingBy: 1)
            let x = 220 + CGFloat(i % 3) * 423 + 22 * sin(time * 1.4 + seed)
            let size = 8 + 5 * CGFloat(i % 4)
            var stream = context
            stream.opacity = Double(min(1, min(1 - p, p) * 10)) * 0.84
            stream.translateBy(x: x, y: 680 * (1 - p))
            stream.drawSprite(air, length: size)
        }
    }

    private func ripple(in context: GraphicsContext, age: CGFloat) {
        for i in 0..<3 {
            let k = (age - 0.10 - CGFloat(i) * 0.06) / 0.61
            guard k > 0, k < 1 else { continue }
            let radius = 36 + 348 * k
            let box = CGRect(x: 672 - radius, y: 46 - radius * 0.12, width: radius * 2, height: radius * 0.24)
            context.stroke(Path(ellipseIn: box), with: .color(.white.opacity(Double(1 - k))), lineWidth: 4)
        }
    }

    private func haze(in context: GraphicsContext, density: CGFloat, time: CGFloat) {
        let a = Double(density)
        let tint = Gradient(colors: [
            Color(red: 0.73, green: 0.79, blue: 0.69).opacity(a * 0.57),
            Color(red: 0.26, green: 0.35, blue: 0.24).opacity(a * 0.77)
        ])
        let area = Path(SwimRoute.bounds)
        let fade = Gradient(stops: [
            .init(color: .clear, location: 0), .init(color: .white, location: 0.05),
            .init(color: .white, location: 0.95), .init(color: .clear, location: 1)
        ])
        context.drawLayer { layer in
            let bottom = CGPoint(x: 0, y: SwimRoute.bounds.height)
            let right = CGPoint(x: SwimRoute.bounds.width, y: 0)
            layer.fill(area, with: .linearGradient(tint, startPoint: .zero, endPoint: bottom))
            layer.blendMode = .destinationIn
            layer.fill(area, with: .linearGradient(fade, startPoint: .zero, endPoint: bottom))
            layer.fill(area, with: .linearGradient(fade, startPoint: .zero, endPoint: right))
        }
        for i in 0..<42 {
            let x = CGFloat(i * 47 % 103) * 13 + 18 * sin(time + CGFloat(i))
            let p = CGFloat(i * 17 % 47) / 47 + 0.017 * time
            let y = p.truncatingRemainder(dividingBy: 1) * 680
            let d = CGFloat(3 + (i % 4) * 2)
            let particle = CGRect(x: x, y: y, width: d, height: d)
            context.fill(Path(ellipseIn: particle), with: .color(.white.opacity(a * 0.38)))
        }
    }
}

private struct Swimmer {
    let image: Image
    let route: SwimRoute

    init(route: SwimRoute, miniature: Bool, silhouette: Bool) {
        self.route = route
        image = Art.image(creatureAsset(route.member.species), miniature: miniature)
            .renderingMode(silhouette ? .template : .original)
    }

    func draw(in context: GraphicsContext, frame: SwimFrame, silhouette: Color?) {
        let pose = frame.pose(for: route)
        var sprite = context
        sprite.translateBy(x: pose.x, y: pose.y)
        sprite.rotate(by: .degrees(Double(pose.tilt)))
        sprite.scaleBy(x: pose.facing, y: 1)
        sprite.opacity = Double(0.28 + 0.72 * pose.depth)
        var resolved = sprite.resolve(image)
        if let silhouette { resolved.shading = .color(silhouette) }
        sprite.drawSprite(resolved, length: pose.length)
    }
}

private extension GraphicsContext {
    func drawSprite(_ image: ResolvedImage, length: CGFloat) {
        let factor = length / max(1, max(image.size.width, image.size.height))
        let width = image.size.width * factor
        let height = image.size.height * factor
        draw(image, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
    }
}
