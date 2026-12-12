import Foundation

// Shared geometry contract. Normalized anchors stay attached to the artwork on resize.
enum CustomImageLayout {
    static func rect(viewW:Double,viewH:Double,imageW:Double,imageH:Double,scale:Double)->[Double]? {
        guard [viewW,viewH,imageW,imageH,scale].allSatisfy({$0.isFinite && $0>0}), (0.2...0.85).contains(scale) else{return nil}
        let fit=min(viewW*scale/imageW,viewH*scale/imageH)
        let w=imageW*fit,h=imageH*fit
        return [(viewW-w)/2,(viewH-h)/2,w,h]
    }
    static func anchor(_ rect:[Double],u:Double,v:Double)->[Double]? {
        guard rect.count==4,rect.allSatisfy({$0.isFinite}),rect[2]>0,rect[3]>0,u.isFinite,v.isFinite,(0...1).contains(u),(0...1).contains(v) else{return nil}
        return [rect[0]+rect[2]*u,rect[1]+rect[3]*v]
    }
    static func uv(_ rect:[Double],x:Double,y:Double)->[Double]? {
        guard rect.count==4,rect.allSatisfy({$0.isFinite}),rect[2]>0,rect[3]>0,x.isFinite,y.isFinite else{return nil}
        let u=(x-rect[0])/rect[2],v=(y-rect[1])/rect[3]
        guard (0...1).contains(u),(0...1).contains(v) else{return nil}
        return [u,v]
    }
}
