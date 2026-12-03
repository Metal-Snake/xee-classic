// Writes the colour management test files for XeePNGLoaderTests and XeeJPEGLoaderTests
// into the directory given:
//
//   swift make_colour_files.swift <directory>
//
// Each file holds colour bars and a grey ramp, stored in a colour space other
// than sRGB, with its ICC profile embedded. A viewer that ignores the profile shows the
// colours visibly wrong (duller or shifted), so comparing Xee with ImageIO, both
// converted to sRGB, shows whether Xee uses the profile. The files are written with
// ImageIO; the ones in the repository were made on macOS 27.2.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let directory = URL(fileURLWithPath: CommandLine.arguments[1])

// In the top half bars of pure red, green and blue of the given colour space (outside sRGB,
// so clipped when shown in sRGB) and of three muted colours (inside sRGB, where a lost
// profile shows clearly); in the bottom half a grey ramp from black to white.
func makePicture(colorSpace: CGColorSpace, bitsPerComponent: Int = 8) -> CGImage {
    let width = 192, height = 64
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent,
                            bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let bars: [[CGFloat]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [0.7, 0.4, 0.2], [0.3, 0.6, 0.5], [0.5, 0.3, 0.7]]
    for (index, bar) in bars.enumerated() {
        context.setFillColor(CGColor(colorSpace: colorSpace, components: bar + [1])!)
        context.fill(CGRect(x: index * 32, y: 32, width: 32, height: 32))
    }
    for x in 0..<width {
        let level = CGFloat(x) / CGFloat(width - 1)
        context.setFillColor(CGColor(colorSpace: colorSpace, components: [level, level, level, 1])!)
        context.fill(CGRect(x: x, y: 0, width: 1, height: 32))
    }
    return context.makeImage()!
}

func write(_ image: CGImage, name: String, type: UTType) {
    let url = directory.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    let options: [CFString: Any] = type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.95] : [:]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    precondition(CGImageDestinationFinalize(destination), "could not write \(name)")
}

let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
let adobeRGB = CGColorSpace(name: CGColorSpace.adobeRGB1998)!
write(makePicture(colorSpace: p3), name: "p3.png", type: .png)
write(makePicture(colorSpace: p3, bitsPerComponent: 16), name: "p3_16bit.png", type: .png)
write(makePicture(colorSpace: adobeRGB), name: "adobergb.png", type: .png)
write(makePicture(colorSpace: p3), name: "p3.jpg", type: .jpeg)
write(makePicture(colorSpace: adobeRGB), name: "adobergb.jpg", type: .jpeg)
