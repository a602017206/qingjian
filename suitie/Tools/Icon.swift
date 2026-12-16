import AppKit

// 直接从随贴的透明原稿为每个系统尺寸采样，保留圆角外的透明区域。
let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let source = URL(fileURLWithPath:"Resources/suitie.png")
guard let image = NSImage(contentsOf:source),image.size.width == image.size.height else {
    fatalError("无法读取随贴图标原稿")
}
for side in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = side * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in:NSRect(x:0,y:0,width:n,height:n),from:.zero,operation:.copy,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(side)x\(side)" + (scale == 1 ? "" : "@2x") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(filename))
    }
}
