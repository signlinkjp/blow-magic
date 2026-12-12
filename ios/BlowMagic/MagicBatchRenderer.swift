import Foundation
import UIKit
import Metal
import simd

// Debug qualification path. A single instanced draw to a bounded RGBA texture;
// the exact same immutable image can be composited into preview and media.
final class MagicBatchRenderer {
    struct Particle {
        let x:Float, y:Float, extent:Float, kind:Float, phase:Float, opacity:Float
    }
    private struct Instance { var rect:SIMD4<Float>; var params:SIMD4<Float> }
    private let device:MTLDevice, queue:MTLCommandQueue, pipeline:MTLRenderPipelineState
    private var target:MTLTexture?
    private var frameCount=0
    init?() {
        guard let d=MTLCreateSystemDefaultDevice(),let q=d.makeCommandQueue(),let lib=d.makeDefaultLibrary(),
              let v=lib.makeFunction(name:"magicBatchVertex"),let f=lib.makeFunction(name:"magicBatchFragment") else{return nil}
        let desc=MTLRenderPipelineDescriptor();desc.vertexFunction=v;desc.fragmentFunction=f
        let a=desc.colorAttachments[0]!;a.pixelFormat = .rgba8Unorm;a.isBlendingEnabled=true
        a.sourceRGBBlendFactor = .one;a.destinationRGBBlendFactor = .oneMinusSourceAlpha
        a.sourceAlphaBlendFactor = .one;a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let p=try? d.makeRenderPipelineState(descriptor:desc) else{return nil}
        device=d;queue=q;pipeline=p
    }
    func render(_ particles:[Particle],size:CGSize)->UIImage? {
        guard size.width.isFinite,size.height.isFinite,size.width>1,size.height>1,particles.count<=160,
              particles.allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.extent.isFinite && $0.extent>0 && $0.extent<=4096 && $0.kind.isFinite && $0.kind>=0 && $0.kind<=5 && $0.phase.isFinite && $0.opacity.isFinite}) else{return nil}
        let scale=min(1,960/max(size.width,size.height))
        let w=max(1,Int((size.width*scale).rounded())),h=max(1,Int((size.height*scale).rounded()))
        if target?.width != w || target?.height != h {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)
            desc.usage=[.renderTarget];desc.storageMode = .shared;target=device.makeTexture(descriptor:desc)
        }
        guard let tex=target,let command=queue.makeCommandBuffer() else{return nil}
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=tex;pass.colorAttachments[0].loadAction = .clear;pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0)
        guard let enc=command.makeRenderCommandEncoder(descriptor:pass) else{return nil}
        enc.setRenderPipelineState(pipeline)
        if !particles.isEmpty {
            let instances=particles.map { p in Instance(rect:SIMD4(2*p.x/Float(size.width)-1,1-2*p.y/Float(size.height),2*p.extent/Float(size.width),2*p.extent/Float(size.height)),params:SIMD4(p.kind,p.phase,min(1,max(0,p.opacity)),0)) }
            let buffer=instances.withUnsafeBytes { raw -> MTLBuffer? in
                guard let ptr=raw.baseAddress else{return nil}
                return device.makeBuffer(bytes:ptr,length:raw.count,options:.storageModeShared)
            }
            guard let buffer else{enc.endEncoding();return nil}
            enc.setVertexBuffer(buffer,offset:0,index:0)
            enc.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:instances.count)
        }
        enc.endEncoding();command.commit();command.waitUntilCompleted()
        guard command.status == .completed else{return nil}
        var bytes=Data(count:w*h*4)
        bytes.withUnsafeMutableBytes { raw in
            if let ptr=raw.baseAddress {tex.getBytes(ptr,bytesPerRow:w*4,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)}
        }
        guard let provider=CGDataProvider(data:bytes as CFData),let color=CGColorSpace(name:CGColorSpace.sRGB),
              let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:color,
               bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return nil}
        frameCount+=1
        if frameCount==1 || frameCount%120==0 {NSLog("MAGIC_BATCH_FRAME backend=metal n=%d particles=%d size=%dx%d",frameCount,particles.count,w,h)}
        return UIImage(cgImage:image)
    }
}
