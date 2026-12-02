// Writes the JPEG test files for XeeJPEGLoaderTests into the directory given:
//
//   swift make_test_jpegs.swift <directory>
//
// All files show the same picture: coloured shapes on a gradient, with sharp edges and
// an asymmetric layout, so that a wrong rotation, flip or crop shows up in the pixels.
// They are written with ImageIO, so their exact bytes depend on the macOS version; the
// files in the repository were made on macOS 27.2 and the tests only need them to be
// valid JPEGs.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let directory = URL(fileURLWithPath: CommandLine.arguments[1])

// Draws the test picture into a context of the given size and colour space.
func makePicture(width: Int, height: Int, colorSpace: CGColorSpace, alphaInfo: CGImageAlphaInfo) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: alphaInfo.rawValue)!
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    func colour(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(colorSpace: rgb, components: [r, g, b, 1])!.converted(to: colorSpace, intent: .defaultIntent, options: nil)!
    }
    // Background: a horizontal gradient from dark blue to light yellow.
    let gradient = CGGradient(colorsSpace: rgb, colors: [colour(0.1, 0.1, 0.4), colour(0.95, 0.9, 0.6)] as CFArray,
                              locations: [0, 1])!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: 0), options: [])
    let w = CGFloat(width), h = CGFloat(height)
    // A red square near the top left (CoreGraphics has its origin at the bottom left).
    context.setFillColor(colour(0.9, 0.1, 0.1))
    context.fill(CGRect(x: w * 0.06, y: h * 0.6, width: w * 0.25, height: h * 0.3))
    // A green circle near the bottom right.
    context.setFillColor(colour(0.1, 0.75, 0.2))
    context.fillEllipse(in: CGRect(x: w * 0.6, y: h * 0.08, width: w * 0.3, height: w * 0.3))
    // A white bar along the left edge, a black one along the bottom.
    context.setFillColor(colour(1, 1, 1))
    context.fill(CGRect(x: 0, y: 0, width: w * 0.04, height: h))
    context.setFillColor(colour(0, 0, 0))
    context.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.05))
    return context.makeImage()!
}

func write(_ image: CGImage, name: String, properties: [CFString: Any] = [:]) {
    let url = directory.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    var options = properties
    options[kCGImageDestinationLossyCompressionQuality] = 0.9
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    precondition(CGImageDestinationFinalize(destination), "could not write \(name)")
}

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
let picture = makePicture(width: 256, height: 192, colorSpace: srgb, alphaInfo: .noneSkipLast)

// Width and height are multiples of 16, so every lossless transformation keeps every block.
write(picture, name: "aligned.jpg", properties: [
    kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Xee test"],
    kCGImageDestinationEmbedThumbnail: true,
])

// Odd size: lossless rotations have to drop the partial blocks at the edges.
write(makePicture(width: 333, height: 197, colorSpace: srgb, alphaInfo: .noneSkipLast), name: "odd_size.jpg")

write(picture, name: "progressive.jpg", properties: [
    kCGImagePropertyJFIFDictionary: [kCGImagePropertyJFIFIsProgressive: true],
])

write(makePicture(width: 256, height: 192, colorSpace: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!,
                  alphaInfo: .none), name: "grayscale.jpg")

write(makePicture(width: 256, height: 192, colorSpace: CGColorSpace(name: CGColorSpace.genericCMYK)!,
                  alphaInfo: .none), name: "cmyk.jpg")

// The same pixels with every EXIF orientation; only the tag differs.
for orientation in 1...8 {
    write(picture, name: "orientation_\(orientation).jpg", properties: [kCGImagePropertyOrientation: orientation])
}
