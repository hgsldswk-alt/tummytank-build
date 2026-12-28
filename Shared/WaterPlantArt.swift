import SwiftUI

struct WaterPlantArt {
    let frame: CGRect
    let root: CGPoint
    let shadow: CGRect
    let tilt: CGFloat

    var leafClip: CGRect {
        let margin = max(frame.width, frame.height) * 0.1
        var area = frame.insetBy(dx: -margin, dy: -margin)
        area.size.height = root.y - area.minY
        return area
    }

    init(ratio: CGFloat, side: CGFloat, time: CGFloat, still: Bool) {
        let height = min(side > 0 ? 182 : 226, 220 / max(0.1, ratio))
        let width = height * ratio
        frame = CGRect(x: -width / 2, y: -height, width: width, height: height)
        let pivotX = width * 0.02
        root = CGPoint(x: pivotX, y: -height * 0.12)
        shadow = CGRect(x: pivotX - width * 0.31, y: -height * 0.06,
                        width: width * 0.62, height: height * 0.068)
        tilt = still ? 0 : side * 3.8 * sin(time * 0.83 + side)
    }

    static func draw(_ plant: Image, in context: GraphicsContext, time: CGFloat, still: Bool) {
        let image = context.resolve(plant)
        let ratio = image.size.width / max(1, image.size.height)
        for side in [CGFloat(-1), CGFloat(1)] {
            let pose = WaterPlantArt(ratio: ratio, side: side, time: time, still: still)
            var base = context
            base.translateBy(x: 672 + side * 486, y: 678)
            base.scaleBy(x: side, y: 1)
            pose.drawShadow(in: base)
            if still {
                base.draw(image, in: pose.frame)
                continue
            }

            var leaves = base
            let cut = CGRect(x: pose.frame.minX, y: pose.root.y,
                             width: pose.frame.width, height: -pose.root.y)
            let edge = FillStyle(antialiased: false)
            base.clip(to: Path(cut), style: edge)
            base.draw(image, in: pose.frame)
            leaves.clip(to: Path(pose.leafClip), style: edge)
            leaves.translateBy(x: pose.root.x, y: pose.root.y)
            leaves.rotate(by: .degrees(Double(pose.tilt)))
            leaves.translateBy(x: -pose.root.x, y: -pose.root.y)
            leaves.draw(image, in: pose.frame)
        }
    }

    private func drawShadow(in context: GraphicsContext) {
        var sand = context
        sand.translateBy(x: shadow.midX, y: shadow.midY)
        sand.scaleBy(x: shadow.width / 2, y: shadow.height / 2)
        let tint = Color(red: 0.12, green: 0.09, blue: 0.06)
        let fade = Gradient(colors: [tint.opacity(0.45), tint.opacity(0.32), tint.opacity(0)])
        sand.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                  with: .radialGradient(fade, center: .zero, startRadius: 0, endRadius: 1))
    }
}
