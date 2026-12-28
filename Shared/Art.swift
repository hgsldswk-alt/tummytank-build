import SwiftUI
import UIKit

enum Art {
    static let tanks = (0..<6).map { "Tank\($0)" } + ["TankCurtain"]
    static let creatures = (0..<24).map { "Creature\($0)" }
    static let details = ["Diver", "AirBubble", "WaterPlant"]
    static let tabs = ["TabTank", "TabCalendar", "TabStats", "TabGuide", "TabSettings"]
    static let habits = ["HabitWater", "HabitFood", "HabitMove", "HabitSleep"]
    static let marks = (1...7).map { "Type\($0)" }
    static let textures = ["DeskWood", "CardPaper", "CoralFabric"]
    static let controls = tabs + habits + marks + ["AlarmClock", "Shell", "RecordIcon"]
    static let miniatures = (tanks + creatures + details).map { $0 + "Mini" }
    static let catalog = tanks + creatures + details + controls + textures + miniatures

    private static let isWidget = Bundle.main.bundleURL.pathExtension == "appex"
    private static let loader = DispatchQueue(label: "TummyTank.art", qos: .userInitiated)
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = (isWidget ? 3 : 36) * 1024 * 1024
        return cache
    }()

    static func image(_ name: String, miniature: Bool = false) -> Image {
        let key = resolved(name, miniature: miniature)
        if let ready = cache.object(forKey: key as NSString) { return Image(uiImage: ready) }
        return Image(key, bundle: .main)
    }

    private static func resolved(_ name: String, miniature: Bool) -> String {
        guard miniature || isWidget else { return name }
        let small = name + "Mini"
        return miniatures.contains(small) ? small : name
    }

    static func preloadApp() {
        let first = textures + ["Tank0", "RecordIcon"] + habits + tabs + details
        preload(first + creatures + marks + ["Shell", "AlarmClock"])
    }

    static func preload(_ names: [String]) {
        loader.async {
            for name in names {
                let key = resolved(name, miniature: false)
                guard cache.object(forKey: key as NSString) == nil else { continue }
                autoreleasepool {
                    guard let source = UIImage(named: key, in: .main, compatibleWith: nil) else { return }
                    let ready = source.preparingForDisplay() ?? source
                    let cost = ready.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                    cache.setObject(ready, forKey: key as NSString, cost: cost)
                }
            }
        }
    }
}
