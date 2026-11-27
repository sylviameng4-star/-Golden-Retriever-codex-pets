import AppKit

// A continuous deformation of the original bitmap, rather than cutting off and
// rotating the tail. Shared mesh vertices keep the root joined at every phase.
struct TailDeformation {
    static func point(_ p:CGPoint,width:CGFloat,height:CGFloat,angle:Double)->CGPoint {
        let root=width*0.80
        guard p.x>root else{return p}
        let u=min(1,max(0,(p.x-root)/(width*0.20)))
        let y=1-p.y/height
        let edge=min(1,max(0,(y-0.44)/0.10))*min(1,max(0,(0.89-y)/0.10))
        let weight=u*u*(3-2*u)*edge
        return CGPoint(x:p.x,y:p.y+CGFloat(angle/9)*5.4*weight)
    }
}
@MainActor enum TailMotionFrames {
    private static var cache:[Bool:[NSImage]]=[:]
    static func frame(image:NSImage,feeding:Bool,time:Double)->NSImage {
        if cache[feeding] == nil {cache[feeding]=make(image)}
        let frames=cache[feeding]!
        let index=max(0,Int(time*7/(2*Double.pi)*Double(frames.count)))%frames.count
        return frames[index]
    }
    private static func make(_ image:NSImage)->[NSImage] {
        let height=280,width=Int((280*image.size.width/image.size.height).rounded())
        guard let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil),let baseContext=context(width,height) else{return [image]}
        baseContext.draw(cg,in:CGRect(x:0,y:0,width:width,height:height))
        guard let base=baseContext.makeImage() else{return [image]}
        let w=CGFloat(width),h=CGFloat(height)
        let left=floor(w*0.77),top=floor(h*0.08),bottom=ceil(h*0.58)
        let rect=CGRect(x:left,y:top,width:w-left,height:bottom-top)
        var result:[NSImage]=[]
        for i in 0..<12 {
            guard let c=context(width,height) else{continue}
            c.draw(base,in:CGRect(x:0,y:0,width:w,height:h));c.clear(rect)
            c.setShouldAntialias(false);c.interpolationQuality = .high
            let angle=sin(Double(i)*2*Double.pi/12)*9
            var y=top
            while y<bottom {
                let y2=min(bottom,y+8);var x=left
                while x<w {
                    let x2=min(w,x+8)
                    let a=CGPoint(x:x,y:y),b=CGPoint(x:x2,y:y),d=CGPoint(x:x,y:y2),e=CGPoint(x:x2,y:y2)
                    triangle(c,base,[a,b,d],width:w,height:h,angle:angle)
                    triangle(c,base,[b,e,d],width:w,height:h,angle:angle)
                    x=x2
                }
                y=y2
            }
            if let cg=c.makeImage() {result.append(NSImage(cgImage:cg,size:CGSize(width:w/2,height:h/2)))}
        }
        return result.isEmpty ? [image]:result
    }
    private static func context(_ w:Int,_ h:Int)->CGContext? {
        CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    private static func triangle(_ c:CGContext,_ image:CGImage,_ s:[CGPoint],width:CGFloat,height:CGFloat,angle:Double) {
        let d=s.map{TailDeformation.point($0,width:width,height:height,angle:angle)}
        let u=s[1].x-s[0].x,v=s[1].y-s[0].y,p=s[2].x-s[0].x,q=s[2].y-s[0].y,det=u*q-p*v
        guard abs(det)>0.0001 else{return}
        let ux=d[1].x-d[0].x,uy=d[1].y-d[0].y,vx=d[2].x-d[0].x,vy=d[2].y-d[0].y
        let a=(ux*q-vx*v)/det,cc=(vx*u-ux*p)/det,b=(uy*q-vy*v)/det,dd=(vy*u-uy*p)/det
        let t=CGAffineTransform(a:a,b:b,c:cc,d:dd,tx:d[0].x-a*s[0].x-cc*s[0].y,ty:d[0].y-b*s[0].x-dd*s[0].y)
        c.saveGState();c.beginPath();c.move(to:d[0]);c.addLine(to:d[1]);c.addLine(to:d[2]);c.closePath();c.clip();c.concatenate(t)
        c.draw(image,in:CGRect(x:0,y:0,width:width,height:height));c.restoreGState()
    }
}
