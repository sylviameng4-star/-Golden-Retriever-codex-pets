import AppKit
import SwiftUI

// Animate only explicitly masked parts. The bowl and torso share no transform.
struct PetMotionSample {
    let headOffset:Double
    let tailAngle:Double
    let bowlOffset=CGPoint.zero
    init(time:Double,feeding:Bool) {
        headOffset=feeding ? sin(time*8)*0.65:0
        tailAngle=sin(time*7)*9
    }
}
private struct MotionHead:Shape {
    func path(in r:CGRect)->Path {
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:r.minX+x*r.width,y:r.minY+y*r.height)}
        var p=Path();p.move(to:q(0.04,0.44))
        p.addCurve(to:q(0.31,0.27),control1:q(0.03,0.31),control2:q(0.19,0.24))
        p.addCurve(to:q(0.61,0.43),control1:q(0.48,0.24),control2:q(0.63,0.31))
        p.addCurve(to:q(0.48,0.67),control1:q(0.66,0.56),control2:q(0.61,0.62))
        p.addCurve(to:q(0.17,0.69),control1:q(0.42,0.74),control2:q(0.25,0.75))
        p.addCurve(to:q(0.04,0.44),control1:q(0.04,0.65),control2:q(0.01,0.55))
        p.closeSubpath();return p
    }
}
private struct StationaryPet:Shape {
    var feeding:Bool
    func path(in r:CGRect)->Path {
        var p=Path(r)
        if feeding {
            // Slight overlap beneath the moving fur prevents gaps at the neck.
            let inner=r.insetBy(dx:r.width*0.008,dy:r.height*0.008)
            p.addPath(MotionHead().path(in:inner))
        }
        return p
    }
}
struct CompanionMotion:View {
    let image:NSImage
    let feeding:Bool
    let time:Double
    var body:some View {
        let h=140.0,w=h*image.size.width/image.size.height
        let motion=PetMotionSample(time:time,feeding:feeding)
        ZStack {
            Image(nsImage:TailMotionFrames.frame(image:image,feeding:feeding,time:time)).resizable().scaledToFit()
                .mask(StationaryPet(feeding:feeding).fill(style:FillStyle(eoFill:true)))
            if feeding {
                sprite.mask(MotionHead()).offset(y:motion.headOffset)
                // Foreground bowl is copied from the original and NEVER offset,
                // rotated, scaled, or swapped during the eating loop.
                sprite.mask {
                    Path {p in p.addRect(CGRect(x:w*0.13,y:h*0.695,width:w*0.47,height:h*0.16))}.fill(.white)
                }
            }
        }.frame(width:w,height:h).frame(width:140,height:140)
    }
    private var sprite:some View {Image(nsImage:image).resizable().scaledToFit()}
}
