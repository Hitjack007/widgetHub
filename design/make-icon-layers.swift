#!/usr/bin/env swift
//
//  make-icon-layers.swift
//
//  Draws the layer PNGs for widgetHub/AppIcon.icon (an Icon Composer document).
//  The background gradient, glass, shadows and translucency are applied by Icon Composer
//  from icon.json; these layers are just flat white shapes on a 1024×1024 transparent canvas.
//
//  Usage: swift design/make-icon-layers.swift widgetHub/AppIcon.icon/Assets
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let canvas = 1024
let tile: CGFloat = 300
let gap: CGFloat = 64
let radius: CGFloat = 80
let origin = (CGFloat(canvas) - (tile * 2 + gap)) / 2

/// Tile rects in a 2×2 grid. CoreGraphics' origin is bottom-left, so row 0 is the top row.
func tileRect(row: Int, column: Int) -> CGRect {
    CGRect(
        x: origin + CGFloat(column) * (tile + gap),
        y: CGFloat(canvas) - origin - tile - CGFloat(row) * (tile + gap),
        width: tile,
        height: tile
    )
}

func makeLayer(named name: String, draw: (CGContext) -> Void) throws {
    let context = CGContext(
        data: nil, width: canvas, height: canvas, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    draw(context)

    let url = outputDirectory.appending(path: name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(name)") }
    print("Wrote \(url.path)")
}

// Front: the top-left tile, solid, with a rounded "play" triangle cut out of it.
try makeLayer(named: "PlayTile.png") { context in
    let rect = tileRect(row: 0, column: 0)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()

    // Triangle pointing right, optically centred (nudged right of the geometric centre).
    let size: CGFloat = 120
    let center = CGPoint(x: rect.midX + 12, y: rect.midY)
    let triangle = CGMutablePath()
    triangle.move(to: CGPoint(x: center.x - size * 0.45, y: center.y + size * 0.55))
    triangle.addLine(to: CGPoint(x: center.x + size * 0.6, y: center.y))
    triangle.addLine(to: CGPoint(x: center.x - size * 0.45, y: center.y - size * 0.55))
    triangle.closeSubpath()

    context.setBlendMode(.clear)
    context.setLineJoin(.round)
    context.setLineWidth(28)
    context.addPath(triangle)
    context.drawPath(using: .fillStroke)
}

// Back: the other three tiles, rendered as translucent glass by Icon Composer.
try makeLayer(named: "Tiles.png") { context in
    for (row, column) in [(0, 1), (1, 0), (1, 1)] {
        context.addPath(CGPath(roundedRect: tileRect(row: row, column: column), cornerWidth: radius, cornerHeight: radius, transform: nil))
    }
    context.fillPath()
}
