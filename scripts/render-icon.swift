// Renders the spec's app icon (spec/brand/icon.svg) into the asset catalog at build time;
// the spec forbids committing renders (spec/brand/README.md).
// macOS draws an icon as given, so the SVG's rounded tile sits inside Apple's icon grid: an
// 824 pt body centred on a transparent 1024 pt canvas, which leaves the margin Finder and the
// Dock expect around every icon.
// https://developer.apple.com/design/human-interface-guidelines/app-icons#macOS
// Usage: swift scripts/render-icon.swift <icon.svg> <AppIcon.appiconset>
import AppKit
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render-icon: \(message)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 3 else { fail("usage: render-icon <icon.svg> <AppIcon.appiconset>") }
guard let svg = NSImage(contentsOfFile: args[1]), svg.isValid else { fail("can't load \(args[1]) as an image") }
let folder = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

// The pixel sizes Contents.json names: 16, 32, 128, 256 and 512 pt at 1x and 2x.
for pixels in [16, 32, 64, 128, 256, 512, 1024] {
    guard
        let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("can't create a bitmap context") }
    let side = Double(pixels)
    let body = side * 824 / 1024
    var rect = NSRect(x: (side - body) / 2, y: (side - body) / 2, width: body, height: body)
    guard let art = svg.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { fail("can't draw \(args[1])") }
    ctx.interpolationQuality = .high
    ctx.draw(art, in: rect)
    let out = folder.appendingPathComponent("icon-\(pixels).png")
    guard let image = ctx.makeImage(),
        let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("can't write \(out.path)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fail("can't write \(out.path)") }
}
