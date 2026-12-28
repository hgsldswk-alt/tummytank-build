import CoreGraphics
import XCTest
@testable import TummyTank

final class WaterPlantArtTests: XCTestCase {
    func testLeavesSwingThroughBothExtremesWhileRootsAndShadowsStayPut() {
        for side in [CGFloat(-1), CGFloat(1)] {
            func plant(_ phase: CGFloat) -> WaterPlantArt {
                WaterPlantArt(ratio: 287.0 / 384, side: side, time: (phase - side) / 0.83, still: false)
            }
            let neutral = plant(.pi)
            let first = plant(.pi / 2)
            let middle = plant(.pi * 0.75)
            let last = plant(.pi * 1.5)
            XCTAssertEqual(first.tilt, side * 3.8, accuracy: 0.001)
            XCTAssertEqual(last.tilt, -side * 3.8, accuracy: 0.001)
            XCTAssertEqual(neutral.tilt, 0, accuracy: 0.001)
            XCTAssertGreaterThan(abs(middle.tilt), 0)
            XCTAssertLessThan(abs(middle.tilt), abs(first.tilt))
            for pose in [first, middle, last] {
                XCTAssertEqual(pose.frame, neutral.frame)
                XCTAssertEqual(pose.root, neutral.root)
                XCTAssertEqual(pose.shadow, neutral.shadow)
                XCTAssertEqual(pose.leafClip.maxY, pose.root.y, accuracy: 0.001)
                XCTAssertLessThan(pose.leafClip.minY, pose.frame.minY)
                let turn = CGAffineTransform(rotationAngle: pose.tilt * .pi / 180)
                for x in [CGFloat(84), CGFloat(218)] {
                    let dx = pose.frame.minX + pose.frame.width * x / 287 - pose.root.x
                    let dy = pose.frame.minY + pose.frame.height * 344 / 384 - pose.root.y
                    XCTAssertGreaterThan(CGPoint(x: dx, y: dy).applying(turn).y, 0)
                }
            }
        }
    }

    func testStillPlantKeepsContactShadowForBothImageSizes() {
        for ratio in [CGFloat(287) / 384, CGFloat(84) / 112] {
            let still = WaterPlantArt(ratio: ratio, side: -1, time: 5, still: true)
            let moving = WaterPlantArt(ratio: ratio, side: -1, time: 5, still: false)
            XCTAssertEqual(still.tilt, 0)
            XCTAssertEqual(still.shadow, moving.shadow)
            XCTAssertTrue(still.shadow.contains(CGPoint(x: still.root.x, y: still.frame.maxY)))
            XCTAssertLessThanOrEqual(678 + still.shadow.maxY, 680)
        }
    }
}
