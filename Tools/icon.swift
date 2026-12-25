// Draws the app icons: the dotted ring over the rising light, by night and by day.
// Run from the repository root: swift Tools/icon.swift
import AppKit
import SwiftUI

extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

enum Look { case dark, light, tinted }

struct Icon: View {
    let look: Look
    // Same colours as PortalLight.blue, night and day.
    private var ground: [Color] { look == .light ? [Color(0xFFFFFF), Color(0xE9EEF8)] : [Color(0x05070D), Color(0x080C18)] }
    private var base: Color { look == .light ? Color(0xE2E59C) : Color(0xD9DD8A) }
    private var low: Color { look == .light ? Color(0x8FD6E2) : Color(0x7FC3C9) }
    private var mid: Color { look == .light ? Color(0x5C92FA) : Color(0x2F6DF0) }
    private var deep: Color { look == .light ? Color(0xA3BEFC) : Color(0x1238B4) }
    private var ink: Color { look == .light ? Color(0x0B1020) : .white }

    // Left edge, width and height of each curtain.
    private let curtains: [(x: CGFloat, width: CGFloat, height: CGFloat)] = [
        (-60, 190, 640), (190, 120, 900), (370, 110, 520), (520, 100, 740), (690, 130, 960), (880, 200, 600),
    ]
    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: ground, startPoint: .top, endPoint: .bottom)
            fade([(mid, 0), (deep.opacity(0.9), 0.45), (deep.opacity(0), 1)]).frame(height: 520)
            ForEach(curtains.indices, id: \.self) { i in
                fade([(low, 0), (mid, 0.28), (deep.opacity(0.9), 0.62), (deep.opacity(0), 1)])
                    .frame(width: curtains[i].width, height: curtains[i].height)
                    .blur(radius: 34).opacity(0.8)
                    .offset(x: curtains[i].x + curtains[i].width / 2 - 512)
            }
            fade([(base, 0), (low.opacity(0.85), 0.4), (low.opacity(0.25), 0.74), (low.opacity(0), 1)]).frame(height: 170)
            ring
        }
        .frame(width: 1024, height: 1024).clipped()
    }
    // Fewer, larger dots than in the app, so they still read at 60 points.
    private var ring: some View {
        Canvas { context, size in
            let count = 20, head = 14, radius: CGFloat = 306
            for i in 0..<count {
                let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                let center = CGPoint(x: size.width / 2 + radius * cos(angle), y: size.height / 2 + radius * sin(angle))
                func disc(_ r: CGFloat, _ opacity: Double) {
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(ink.opacity(opacity)))
                }
                if i == head {
                    disc(96, 0.18); disc(54, 1)
                } else {
                    disc(i < head ? 29 : 18, i < head ? 1 : 0.42)
                }
            }
        }
    }
    private func fade(_ stops: [(Color, CGFloat)]) -> LinearGradient {
        LinearGradient(stops: stops.map { .init(color: $0.0, location: $0.1) }, startPoint: .bottom, endPoint: .top)
    }
}

@MainActor func png(_ look: Look) -> Data {
    let picture = ImageRenderer(content: Icon(look: look)).cgImage!
    // App icons must be opaque; iOS colours the tinted one itself, from a grey picture.
    let grey = look == .tinted
    let context = CGContext(
        data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: grey ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB)!,
        bitmapInfo: (grey ? CGImageAlphaInfo.none : .noneSkipLast).rawValue)!
    context.draw(picture, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

/// The main icon follows the iPhone; the other two stay as chosen in Portal, whatever the Home Screen does.
let sets: [(name: String, any: Look, dark: Look)] = [
    ("AppIcon", .light, .dark), ("AppIconLight", .light, .light), ("AppIconDark", .dark, .dark),
]
for set in sets {
    let folder = URL(filePath: "Portal/Resources/Assets.xcassets/\(set.name).appiconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var images: [[String: Any]] = []
    for (file, look, appearance) in [("Any", set.any, nil), ("Dark", set.dark, "dark"), ("Tinted", Look.tinted, "tinted")] {
        try MainActor.assumeIsolated { png(look) }.write(to: folder.appending(path: "\(file).png"))
        var image: [String: Any] = ["filename": "\(file).png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]
        if let appearance { image["appearances"] = [["appearance": "luminosity", "value": appearance]] }
        images.append(image)
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        .write(to: folder.appending(path: "Contents.json"))
    print("written \(set.name)")
}
