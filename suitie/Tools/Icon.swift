import AppKit

// 以同一套矢量图形导出各个原生图标尺寸，避免小尺寸重复缩放。
let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed:CGFloat(hex >> 16)/255,green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius)
}
func draw(_ n:Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    let c = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(n)/1024
    c.scaleBy(x:scale,y:scale)
    let badge = rect(95,95,834,834,194)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-17*scale),blur:27*scale,color:rgb(0x102751).withAlphaComponent(0.31).cgColor)
    rgb(0x1050bb).setFill()
    badge.fill()
    c.restoreGState()
    NSGradient(colors:[rgb(0x2644c3),rgb(0x1969ed),rgb(0x50b9fe)])!.draw(in:badge,angle:69)
    c.saveGState()
    c.translateBy(x:512,y:497)
    c.rotate(by:0.14)
    c.setShadow(offset:CGSize(width:0,height:-19*scale),blur:33*scale,color:rgb(0x00255b).withAlphaComponent(0.35).cgColor)
    rgb(0x83f3d8).setFill()
    rect(-244,-243,450,513,68).fill()
    c.restoreGState()
    c.saveGState()
    c.translateBy(x:533,y:496)
    c.rotate(by:-0.085)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-12*scale),blur:28*scale,color:rgb(0x012b8a).withAlphaComponent(0.3).cgColor)
    NSColor.white.setFill()
    rect(-214,-263,454,527,66).fill()
    c.restoreGState()
    rgb(0x2359ca).setFill()
    rect(-98,193,222,107,41).fill()
    NSColor.white.setFill()
    rect(-46,237,118,22,11).fill()
    for (i,w) in [267,267,171].enumerated() {
        rgb(i == 2 ? 0x50b8e8 : 0x3976e3).setFill()
        rect(-121,62-CGFloat(i)*94,CGFloat(w),40,20).fill()
    }
    c.restoreGState()
    c.flush()
    return bitmap
}
for side in [16,32,128,256,512] {
    for scale in [1,2] {
        let data = draw(side*scale).representation(using:.png,properties:[:])!
        let filename = "icon_\(side)x\(side)" + (scale == 1 ? "" : "@2x") + ".png"
        try data.write(to:output.appendingPathComponent(filename))
    }
}
