#!/usr/bin/env swift
// Draws the Freefall cursor icon (white filled arrow) for the overlay badge.
//
//   swift scripts/make_cursor.swift <output.png>

import CoreGraphics
import Foundation
import ImageIO

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift make_cursor.swift <output.png>\n".utf8))
    exit(2)
}
let outputURL = URL(fileURLWithPath: arguments[1])

guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
    FileHandle.standardError.write(Data("error: sRGB color space unavailable\n".utf8))
    exit(1)
}

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

// Classic macOS arrow cursor outline (tip at 0,0 in design space)
let pointerOutline: [CGPoint] = [
    CGPoint(x: 0, y: 0),           // tip
    CGPoint(x: 0, y: 16),          // down
    CGPoint(x: 3.8, y: 12.4),      // right edge
    CGPoint(x: 6.6, y: 18.6),      // bottom right
    CGPoint(x: 8.9, y: 17.6),      // bottom
    CGPoint(x: 6.1, y: 11.5),      // left of bottom
    CGPoint(x: 11.4, y: 11.5),     // right
]
let pointerScale: CGFloat = 2.0  // 32x32 points at @2x = 64x64 pixels
let pointerTip = CGPoint(x: 8, y: 8)  // 32x32 canvas, tip at (8,8)

func pointerPoint(_ p: CGPoint) -> CGPoint {
    CGPoint(x: pointerTip.x + p.x * pointerScale, y: pointerTip.y + p.y * pointerScale)
}

func pointerPath() -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: pointerOutline.map(pointerPoint))
    path.closeSubpath()
    return path
}

let pixels = 64
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                              bytesPerRow: 0, space: colorSpace, bitmapInfo: bitmapInfo) else {
    FileHandle.standardError.write(Data("error: could not create bitmap context\n".utf8))
    exit(1)
}

context.translateBy(x: 0, y: CGFloat(pixels))
context.scaleBy(x: 1, y: -1)
context.setShouldAntialias(true)
context.interpolationQuality = .high

// Draw white filled cursor
let pointer = pointerPath()
context.addPath(pointer)
context.setFillColor(color(0xFFFFFF))
context.fillPath()

// Subtle edge highlight
context.addPath(pointer)
context.setLineJoin(.round)
context.setStrokeColor(color(0xFFFFFF, alpha: 0.5))
context.setLineWidth(2)
context.strokePath()

guard let image = context.makeImage() else {
    FileHandle.standardError.write(Data("error: could not render image\n".utf8))
    exit(1)
}

guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.png" as CFString, 1, nil) else {
    FileHandle.standardError.write(Data("error: could not create destination\n".utf8))
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("error: could not write image\n".utf8))
    exit(1)
}

print("Wrote cursor icon to \(outputURL.path)")
