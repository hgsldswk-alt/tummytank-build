import SwiftUI
import UIKit

func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

func F(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: arguments)
}

extension Color {
    private static func pair(_ day: UInt32, _ night: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
    static let ocean = pair(0x234F7B, 0xA7D6FF)
    static let coral = pair(0xBE4934, 0xFFA58E)
    static let recordFill = pair(0xBE4934, 0xB44434)
    static let lagoon = pair(0xEFD6BB, 0x101B2A)
    static let foam = pair(0xFFF8EF, 0x1B2C3D)
    static let currentBlue = pair(0x2C5884, 0x315F89)
    static let abyss = pair(0x1F4268, 0xF5F6FA)
    static let blueInk = pair(0x506D87, 0xBDD3E7)
    static let tabInk = pair(0x786457, 0xCFBFB0)
    static let tabSelection = pair(0xDBE7ED, 0x2A4662)
    static let paperShadow = pair(0x67391F, 0x00070D)
}

struct DeskBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.lagoon.overlay {
            Art.image("DeskWood").resizable().scaledToFill()
                .opacity(scheme == .dark ? 0.075 : 0.88)
        }
        .clipped().ignoresSafeArea()
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PaperSurface: View {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let edge = RoundedRectangle(cornerRadius: radius, style: .continuous)
        edge.fill(Color.foam)
            .overlay {
                Art.image("CardPaper").resizable().scaledToFill()
                    .opacity(scheme == .dark ? 0.055 : 0.84)
            }
            .clipShape(edge)
            .overlay {
                edge.strokeBorder(Color.white.opacity(scheme == .dark ? 0.14 : 0.78), lineWidth: 0.9)
            }
            .shadow(color: Color.paperShadow.opacity(0.16), radius: 6, y: 4)
            .shadow(color: Color.paperShadow.opacity(0.08), radius: 1, y: 1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    func tankCard() -> some View {
        padding(16).background { PaperSurface(radius: 22) }
    }

    func tankPage() -> some View {
        scrollContentBackground(.hidden)
            .background { DeskBackground() }
            .toolbarBackground(Color.foam, for: .navigationBar)
    }
}

struct OceanButton: ButtonStyle {
    var prominent = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.33), radius: 1.4, y: 1.4)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: prominent ? 48 : 50)
            .background {
                Capsule().fill(Color(red: 0.93, green: 0.38, blue: 0.3))
                    .overlay { Art.image("CoralFabric").resizable().scaledToFill() }
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .white.opacity(0.32), location: 0),
                            .init(color: .white.opacity(0.035), location: 0.17),
                            .init(color: .black.opacity(0.035), location: 0.72),
                            .init(color: .black.opacity(0.25), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .overlay(Color.black.opacity(contrast == .increased ? 0.36 : (prominent ? 0.10 : 0.24)))
                    .clipShape(Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8) }
                    .shadow(color: Color(red: 0.55, green: 0.16, blue: 0.09).opacity(0.32),
                            radius: 5, y: configuration.isPressed ? 1 : 5)
                    .accessibilityHidden(true)
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.87 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

func themeName(_ index: Int) -> String {
    let names = [L("热带珊瑚"), L("深海"), L("和风金鱼池"), L("冰海"), L("红树林"), L("夜光")]
    return names.indices.contains(index) ? names[index] : names[0]
}

func elapsed(_ last: Date?, now: Date, calendar: Calendar) -> String {
    guard let last else { return "—" }
    let minutes = max(0, Int(now.timeIntervalSince(last) / 60))
    if minutes < 1 { return L("刚刚") }
    if minutes < 60 { return F("%d 分钟", minutes) }
    let days = calendar.dateComponents([.day], from: last, to: now).day ?? 0
    if days == 1 { return L("1 天") }
    return days > 0 ? F("%d 天", days) : F("%d 小时", minutes / 60)
}
