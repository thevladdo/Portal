// README images. Rounds the corners of the frames exported from shots.so, and draws the README icons with the iOS mask.
//
// Usage, from the repository root: swift Tools/images.swift <folder of PNG exports> docs/images
// The frames: screenshots from testScreenshots in an iPhone 18 Pro (Black, Spread shadow 50), 1560 px tall, over the custom
// gradient linear-gradient(135deg,#dbe8ff,#5f92ff,#2547d0,#f0c877) with noise 25. Export as PNG 1x.
// The test cannot drive or lock the phone: 12-measuring, 12b-measuring-light and 13-lock are taken by hand from a simulator in
// English, launched with --fresh-store --sample-data and moved with "simctl location start" (points at most 250 m apart).
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("usage: swift Tools/images.swift <exports> <output>") }
let output = URL(fileURLWithPath: arguments[2])

func round(_ source: URL, width: Int? = nil, corner: CGFloat, to name: String) throws {
    let image = NSImage(contentsOf: source)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let w = width ?? image.width, h = image.height * w / image.width
    let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let rect = CGRect(x: 0, y: 0, width: w, height: h), radius = CGFloat(min(w, h)) * corner
    c.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    c.clip()
    c.interpolationQuality = .high
    c.draw(image, in: rect)
    if width == nil {
        // Six bits a channel: the grain hides the difference and the file is half the size.
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(w * h * 4) where i % 4 != 3 && bytes[i | 3] == 255 { bytes[i] = bytes[i] & 0xFC | bytes[i] >> 6 }
    }
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
    print("written \(name) \(w)×\(h)")
}

let exports = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: arguments[1]), includingPropertiesForKeys: nil)
for file in exports where file.pathExtension == "png" { try round(file, corner: 0.045, to: file.lastPathComponent) }
for (set, name) in [("AppIconDark", "icon.png"), ("AppIconLight", "icon-light.png")] {
    let any = URL(fileURLWithPath: "Portal/Resources/Assets.xcassets/\(set).appiconset/Any.png")
    try round(any, width: 512, corner: 0.2237, to: name)
}
