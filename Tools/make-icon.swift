// Composes AppIcon.icns from a source artwork PNG.
//
// The artwork is expected to be a rounded-square mark on a flat background
// colour (usually black or white). This tool trims that background, rebuilds
// the mark as a proper macOS squircle (transparent corners, baked shadow) and
// writes every size in the iconset.
//
// Usage: swiftc -O Tools/make-icon.swift -o .build/make-icon
//        .build/make-icon new-icon.png AppIcon.iconset

import AppKit

let args = CommandLine.arguments
let sourcePath = args.count > 1 ? args[1] : "new-icon.png"
let outputDir = args.count > 2 ? args[2] : "AppIcon.iconset"

func srgbContext(_ width: Int, _ height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
              bytesPerRow: width * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func rasterize(_ image: CGImage) -> (w: Int, h: Int, data: [UInt8]) {
    let ctx = srgbContext(image.width, image.height)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let count = image.width * image.height * 4
    let ptr = ctx.data!.bindMemory(to: UInt8.self, capacity: count)
    return (image.width, image.height, Array(UnsafeBufferPointer(start: ptr, count: count)))
}

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: sourcePath) as CFURL, nil),
      let art = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    FileHandle.standardError.write(Data("can't read \(sourcePath)\n".utf8))
    exit(1)
}

let (w, h, px) = rasterize(art)

func rgbAt(_ x: Int, _ y: Int, _ data: [UInt8], _ width: Int) -> (Double, Double, Double) {
    let i = (y * width + x) * 4
    return (Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
}

// The background colour is whatever the corner holds.
let (br, bg, bb) = rgbAt(2, 2, px, w)
func isBackground(_ x: Int, _ y: Int) -> Bool {
    let (r, g, b) = rgbAt(x, y, px, w)
    return abs(r - br) < 0.02 && abs(g - bg) < 0.02 && abs(b - bb) < 0.02
}

// Trim the flat border by walking in along the centre lines.
var left = 0
while left < w, isBackground(left, h / 2) { left += 1 }
var right = w - 1
while right > left, isBackground(right, h / 2) { right -= 1 }
var bottom = 0
while bottom < h, isBackground(w / 2, bottom) { bottom += 1 }
var top = h - 1
while top > bottom, isBackground(w / 2, top) { top -= 1 }

// Square crop centred on the mark. Raster y runs bottom-up, CGImage.cropping
// wants a top-left origin, hence the flip.
let side = min(right - left + 1, top - bottom + 1)
let centreX = Double(left + right) / 2
let centreY = Double(bottom + top) / 2
// Step just inside the mark: its outermost pixels are blended with the border
// colour and would otherwise read as an opaque dark hairline.
let trim = (Double(side) * 0.02).rounded()
let cropRect = CGRect(x: (centreX - Double(side) / 2 + trim).rounded(),
                      y: (Double(h) - centreY - Double(side) / 2 + trim).rounded(),
                      width: Double(side) - trim * 2, height: Double(side) - trim * 2)

guard side > 16, let cropped = art.cropping(to: cropRect) else {
    FileHandle.standardError.write(Data("bad artwork geometry\n".utf8))
    exit(1)
}

print("artwork \(w)x\(h) · mark \(side)px at (\(Int(cropRect.minX)),\(Int(cropRect.minY)))")

// The mark's own background, sampled just inside its left edge.
let (cr, cg, cb) = rgbAt(left + 12, h / 2, px, w)
let bodyColor = CGColor(srgbRed: cr, green: cg, blue: cb, alpha: 1)

// Turn the flat border colour into transparency so the mark can be dropped
// onto any background without a dark fringe.
let artBuffer = rasterize(cropped)
var masked = [UInt8](repeating: 0, count: artBuffer.data.count)
for i in stride(from: 0, to: artBuffer.data.count, by: 4) {
    let r = Double(artBuffer.data[i]) / 255
    let g = Double(artBuffer.data[i + 1]) / 255
    let b = Double(artBuffer.data[i + 2]) / 255
    // Distance from the flat border colour decides opacity. The ramp is narrow
    // so solid artwork stays solid and only the border drops out.
    let delta = max(abs(r - br), max(abs(g - bg), abs(b - bb)))
    let alpha = min(1, max(0, (delta - 0.015) / 0.03))
    masked[i] = UInt8(Double(artBuffer.data[i]) * alpha)
    masked[i + 1] = UInt8(Double(artBuffer.data[i + 1]) * alpha)
    masked[i + 2] = UInt8(Double(artBuffer.data[i + 2]) * alpha)
    masked[i + 3] = UInt8(alpha * 255)
}

let maskContext = srgbContext(artBuffer.w, artBuffer.h)
masked.withUnsafeMutableBytes { buffer in
    maskContext.data!.copyMemory(from: buffer.baseAddress!, byteCount: buffer.count)
}
guard let maskedArt = maskContext.makeImage() else { exit(1) }

func renderIcon(size: CGFloat) -> Data? {
    let pxSize = Int(size)
    let ctx = srgbContext(pxSize, pxSize)
    ctx.interpolationQuality = .high

    let margin = size * 0.0975
    let body = CGRect(x: margin, y: margin, width: size - margin * 2, height: size - margin * 2)
    let radius = body.width * 0.2237
    let squircle = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Baked shadow, the way macOS icons carry it.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.012),
                  blur: size * 0.022,
                  color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
    ctx.addPath(squircle)
    ctx.setFillColor(bodyColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    ctx.draw(maskedArt, in: body)
    ctx.restoreGState()

    guard let cg = ctx.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}

try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

let variants: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

for (name, size) in variants {
    guard let png = renderIcon(size: size) else {
        FileHandle.standardError.write(Data("failed to render \(name)\n".utf8))
        exit(1)
    }
    try? png.write(to: URL(fileURLWithPath: outputDir).appendingPathComponent(name))
    print("rendered \(name) @ \(Int(size))px")
}
