// Builds the small in-app mark (sidebar + start page) from the composed app
// icon, so the glyph in the window always matches the one in the Dock.
//
// The icon's light tile is keyed out and only the blue artwork survives, in a
// light and a dark-appearance variant.
//
// Usage: swiftc -O Tools/make-mark.swift -o .build/make-mark
//        .build/make-mark AppIcon.icns Resources

import AppKit

let args = CommandLine.arguments
let iconPath = args.count > 1 ? args[1] : "AppIcon.icns"
let outDir = args.count > 2 ? args[2] : "Resources"

guard let icon = NSImage(contentsOfFile: iconPath) else {
    FileHandle.standardError.write(Data("can't read \(iconPath)\n".utf8))
    exit(1)
}
let reps = icon.representations.compactMap { $0 as? NSBitmapImageRep }
guard let biggest = reps.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
      let source = biggest.cgImage else {
    FileHandle.standardError.write(Data("no bitmap inside \(iconPath)\n".utf8))
    exit(1)
}

let width = source.width
let height = source.height
let space = CGColorSpace(name: CGColorSpace.sRGB)!

var raster = [UInt8](repeating: 0, count: width * height * 4)
let rasterContext = CGContext(data: &raster, width: width, height: height,
                              bitsPerComponent: 8, bytesPerRow: width * 4,
                              space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
rasterContext.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

/// Straight-alpha copy of the artwork with the tile keyed out.
func extract() -> (pixels: [UInt8], width: Int, height: Int) {
    var out = [UInt8](repeating: 0, count: width * height * 4)
    for i in stride(from: 0, to: raster.count, by: 4) {
        let alpha = Double(raster[i + 3]) / 255
        guard alpha > 0 else { continue }
        let r = min(1, Double(raster[i]) / 255 / alpha)
        let g = min(1, Double(raster[i + 1]) / 255 / alpha)
        let b = min(1, Double(raster[i + 2]) / 255 / alpha)
        // The tile and background are neutral; the artwork is strongly blue.
        let key = min(1, max(0, ((b - r) - 0.02) / 0.08))
        guard key > 0.004 else { continue }
        out[i] = UInt8(r * 255)
        out[i + 1] = UInt8(g * 255)
        out[i + 2] = UInt8(b * 255)
        out[i + 3] = UInt8(key * 255)
    }
    return (out, width, height)
}

func trimmed(_ pixels: [UInt8], _ w: Int, _ h: Int) -> (image: CGImage, rect: CGRect)? {
    var minX = w, minY = h, maxX = -1, maxY = -1
    for y in 0..<h {
        for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 20 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    guard maxX > minX, maxY > minY else { return nil }
    // Square the box around the glyph centre so it never distorts.
    let side = max(maxX - minX, maxY - minY) + 1
    let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
    let x0 = max(0, min(w - side, cx - side / 2))
    let y0 = max(0, min(h - side, cy - side / 2))
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: w * 4, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true,
                           intent: .defaultIntent),
          let cropped = cg.cropping(to: CGRect(x: x0, y: y0, width: side, height: side)) else {
        return nil
    }
    return (cropped, CGRect(x: x0, y: y0, width: side, height: side))
}

func resized(_ image: CGImage, to size: Int) -> CGImage? {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: size * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()
}

/// Recolours the mark so it reads on a dark sidebar: navy -> light blue.
func brightened(_ image: CGImage) -> CGImage? {
    let w = image.width, h = image.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: w * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    let globe = (r: 0.56, g: 0.72, b: 0.95)   // #8FB8F2
    let orbit = (r: 0.72, g: 0.84, b: 0.99)   // #B7D6FD
    for i in stride(from: 0, to: pixels.count, by: 4) {
        let alpha = Double(pixels[i + 3]) / 255
        guard alpha > 0 else { continue }
        let r = Double(pixels[i]) / 255 / alpha
        let g = Double(pixels[i + 1]) / 255 / alpha
        let b = Double(pixels[i + 2]) / 255 / alpha
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let target = lum < 0.52 ? globe : orbit
        pixels[i] = UInt8(target.r * alpha * 255)
        pixels[i + 1] = UInt8(target.g * alpha * 255)
        pixels[i + 2] = UInt8(target.b * alpha * 255)
    }
    return context.makeImage()
}

let (pixels, pw, ph) = extract()
guard let (glyph, _) = trimmed(pixels, pw, ph) else {
    FileHandle.standardError.write(Data("no artwork found in the icon\n".utf8))
    exit(1)
}
guard let dark = brightened(glyph) else { exit(1) }

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let jobs: [(String, CGImage, Int)] = [
    ("Mark.png", glyph, 256), ("Mark@2x.png", glyph, 512),
    ("MarkDark.png", dark, 256), ("MarkDark@2x.png", dark, 512),
]
for (name, image, size) in jobs {
    guard let scaled = resized(image, to: size),
          let png = NSBitmapImageRep(cgImage: scaled).representation(using: .png, properties: [:]) else { continue }
    try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    print("wrote \(outDir)/\(name) @ \(size)px")
}
