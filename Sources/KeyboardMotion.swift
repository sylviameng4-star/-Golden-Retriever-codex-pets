import AppKit
import SwiftUI

struct KeyboardPaws:Shape {
    func path(in r:CGRect)->Path {
        var p=Path()
        // Rear paws, keyboard, head and torso all remain outside these regions.
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:r.minX+x*r.width,y:r.minY+y*r.height)}
        // The envelope includes BOTH the resting and raised foreleg silhouettes,
        // including their outer shoulder edges. Rear paws stay below the notches.
        p.move(to:q(0.17,0.53));p.addLine(to:q(0.44,0.53));p.addLine(to:q(0.44,0.83))
        p.addLine(to:q(0.26,0.83));p.addLine(to:q(0.26,0.75));p.addLine(to:q(0.12,0.75))
        p.addLine(to:q(0.12,0.60));p.closeSubpath()
        p.move(to:q(0.43,0.53));p.addLine(to:q(0.76,0.53));p.addLine(to:q(0.76,0.73))
        p.addLine(to:q(0.66,0.75));p.addLine(to:q(0.66,0.83));p.addLine(to:q(0.43,0.83));p.closeSubpath()
        return p
    }
}
// Blend premultiplied RGBA once, instead of stacking complementary antialiased
// masks. Source-over stacking loses opacity at their shared edges (visible boxes).
@MainActor enum KeyboardFrameCache {
    private static var cache:[ObjectIdentifier:(NSImage,NSImage,NSImage)]=[:]
    static func frame(fixed:NSImage,moving:NSImage)->NSImage {
        let key=ObjectIdentifier(moving)
        if let value=cache[key],value.0 === fixed {return value.2}
        let h=280,w=Int((280*fixed.size.width/fixed.size.height).rounded())
        guard let base=pixels(fixed,w,h),let active=pixels(moving,w,h),let maskContext=context(w,h),let out=context(w,h) else{return fixed}
        maskContext.translateBy(x:0,y:CGFloat(h));maskContext.scaleBy(x:1,y:-1)
        maskContext.addPath(KeyboardPaws().path(in:CGRect(x:0,y:0,width:w,height:h)).cgPath)
        maskContext.setFillColor(CGColor(gray:1,alpha:1));maskContext.fillPath()
        let bytes=maskContext.data!.assumingMemoryBound(to:UInt8.self)
        let mask=(0..<(w*h)).map{Int(bytes[$0*4+3])}
        let feather=softMask(mask,width:w,height:h)
        let output=out.data!.assumingMemoryBound(to:UInt8.self)
        for i in 0..<(w*h) {
            let a=feather[i]
            for channel in 0..<4 {
                let offset=i*4+channel
                output[offset]=UInt8((Int(base[offset])*(255-a)+Int(active[offset])*a+127)/255)
            }
        }
        guard let cg=out.makeImage() else{return fixed}
        let result=NSImage(cgImage:cg,size:CGSize(width:Double(w)/2,height:Double(h)/2))
        cache[key]=(fixed,moving,result);return result
    }
    private static func softMask(_ input:[Int],width:Int,height:Int)->[Int] {
        let radius=3
        var horizontal=input,result=input
        for y in 0..<height {for x in 0..<width {
            var total=0,count=0
            for xx in max(0,x-radius)...min(width-1,x+radius) {total+=input[y*width+xx];count+=1}
            horizontal[y*width+x]=total/count
        }}
        for y in 0..<height {for x in 0..<width {
            var total=0,count=0
            for yy in max(0,y-radius)...min(height-1,y+radius) {total+=horizontal[yy*width+x];count+=1}
            result[y*width+x]=total/count
        }}
        return result
    }
    private static func context(_ w:Int,_ h:Int)->CGContext? {
        CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    private static func pixels(_ image:NSImage,_ w:Int,_ h:Int)->[UInt8]? {
        guard let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil),let c=context(w,h) else{return nil}
        c.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
        return Array(UnsafeBufferPointer(start:c.data!.assumingMemoryBound(to:UInt8.self),count:w*h*4))
    }
}
struct KeyboardMotion:View {
    let fixed:NSImage
    let moving:NSImage
    var body:some View {
        Image(nsImage:KeyboardFrameCache.frame(fixed:fixed,moving:moving)).resizable().scaledToFit().frame(width:140,height:140)
    }
}
