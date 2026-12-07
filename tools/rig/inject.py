"""Inject the No.007 rig runtime + re-baked frames into the Swift and Kotlin cores."""
import json, pathlib, re

ROOT = pathlib.Path(__file__).resolve().parents[2]
SUMMARY = json.load(open(ROOT / 'assets/rig-summary.json'))


def frames_of(name):
    return (ROOT / 'assets' / (name + '-frames.txt')).read_text().split('\n===\n')


def fnum(x):
    return ('%g' % x) if isinstance(x, float) else str(x)


def tuple2(p):
    return '(%.4f,%.4f)' % (p[0], p[1])


def rig_literal(name, lang):
    c = SUMMARY[name]['constants']
    for key in ('Shoulder.L', 'Shoulder.R', 'Wing1.L', 'Wing1.R'):
        c.setdefault(key, c['head'])
    c.setdefault('Tail3', c['Tail2'])
    if lang == 'swift':
        eyes = ','.join('(%.4f,%.4f,%.4f)' % tuple(e) for e in c['eye'])
        tail = ','.join(tuple2(t) for t in [c['Tail1'], c['Tail2'], c.get('Tail3', c['Tail2'])])
        return ('Rig(hinge:%s,lip:%s,jawMax:%.4f,restOpen:%.4f,lipZ:%.4f,cavity:%.4f,eyes:[%s],eyeR:%.4f,'
                'head:%s,neck:%s,wingL:%s,wingR:%s,wingTipL:%s,wingTipR:%s,tail:[%s])'
                % (tuple2(c['hinge']), tuple2(c['lip']), c['jaw_max'], c['rest_open'], c['lip_z'], c['cavity'],
                   eyes, c['eye_r'], tuple2(c['head']), tuple2(c['neck']),
                   tuple2(c['Shoulder.L']), tuple2(c['Shoulder.R']), tuple2(c['Wing1.L']), tuple2(c['Wing1.R']), tail))
    eyes = 'listOf(' + ','.join('Triple(%.4f,%.4f,%.4f)' % tuple(e) for e in c['eye']) + ')'
    tail = 'listOf(' + ','.join('Pair(%.4f,%.4f)' % (t[0], t[1]) for t in [c['Tail1'], c['Tail2'], c.get('Tail3', c['Tail2'])]) + ')'
    return ('Rig(Pair(%.4f,%.4f),Pair(%.4f,%.4f),%.4f,%.4f,%.4f,%.4f,%s,%.4f,'
            'Pair(%.4f,%.4f),Pair(%.4f,%.4f),Pair(%.4f,%.4f),Pair(%.4f,%.4f),Pair(%.4f,%.4f),Pair(%.4f,%.4f),%s)'
            % (c['hinge'][0], c['hinge'][1], c['lip'][0], c['lip'][1], c['jaw_max'], c['rest_open'], c['lip_z'],
               c['cavity'], eyes, c['eye_r'], c['head'][0], c['head'][1], c['neck'][0], c['neck'][1],
               c['Shoulder.L'][0], c['Shoulder.L'][1], c['Shoulder.R'][0], c['Shoulder.R'][1],
               c['Wing1.L'][0], c['Wing1.L'][1], c['Wing1.R'][0], c['Wing1.R'][1], tail))


SWIFT = r'''struct CreatureMesh {
    struct V { let x:Double; let y:Double; let z:Double }
    struct Face { let color:Int; let part:Int; let jaw:Double; let a:V; let b:V; let c:V }
    struct Projected { let x:Double; let y:Double; let z:Double }
    struct DrawFace { let color:Int; let shade:Double; let a:Projected; let b:Projected; let c:Projected; var depth:Double { (a.z+b.z+c.z)/3 } }
    // Bone rig derived from the source skeleton; the Jaw joint is added in assets/*-rigged.glb.
    // Groups: 0 body 1 head(+jaw blend) 2 wingL 3 wingTipL 4..6 tail 7 neck 8 legs 9 eye 10 wingR 11 wingTipR
    struct Rig {
        let hinge:(Double,Double); let lip:(Double,Double); let jawMax:Double; let restOpen:Double
        let lipZ:Double; let cavity:Double; let eyes:[(Double,Double,Double)]; let eyeR:Double
        let head:(Double,Double); let neck:(Double,Double); let wingL:(Double,Double); let wingR:(Double,Double)
        let wingTipL:(Double,Double); let wingTipR:(Double,Double); let tail:[(Double,Double)]
    }
    static let dragonRig=RIG_DRAGON
    static let trexRig=RIG_TREX
    static func rig(_ kind:Int)->Rig { kind == 1 ? dragonRig : trexRig }
    static func clamp(_ v:Double,_ a:Double,_ b:Double)->Double { min(b,max(a,v)) }
    static func pulse(_ x:Double,_ start:Double,_ dur:Double)->Double { let u=(x-start)/dur; guard u>0 && u<1 else { return 0 }; return pow(sin(Double.pi*u),1.5) }
    static func blink(_ t:Double)->Double { let ph=t.truncatingRemainder(dividingBy:4.4); return max(pulse(ph,3.02,0.14),0.85*pulse(ph,3.32,0.12)) }
    static func ease(_ p:Double)->Double { pow(clamp(p,0,1),1.35) }
    static func rot(_ p:V,_ pivot:(Double,Double),_ a:Double)->V { let c=cos(a),s=sin(a); let dx=p.x-pivot.0,dy=p.y-pivot.1; return V(x:pivot.0+dx*c-dy*s,y:pivot.1+dx*s+dy*c,z:p.z) }
    static func rotY(_ p:V,_ pivot:(Double,Double),_ a:Double)->V { let c=cos(a),s=sin(a); let dx=p.x-pivot.0,dz=p.z-pivot.1; return V(x:pivot.0+dx*c+dz*s,y:p.y,z:pivot.1-dx*s+dz*c) }
    static func jawAngle(_ kind:Int,_ t:Double,_ power:Double,_ afterglow:Double)->Double {
        let r=rig(kind); let breath=clamp(power,0,1)
        return -r.restOpen+(r.jawMax+r.restOpen)*ease(breath)+0.008*(0.5+0.5*sin(t*2.3))*breath+afterglow*0.05
    }
    static func transform(_ kind:Int,_ p:V,_ part:Int,_ jawW:Double,_ t:Double,_ power:Double,_ afterglow:Double)->V {
        let r=rig(kind); let breath=clamp(power,0,1)
        if part==0 || part==8 { return p }
        if part==1 {
            let neck=sin(t*1.15)*0.020+breath*0.045+afterglow*0.02
            let head = -sin(t*1.15)*0.012-breath*0.030-afterglow*0.03
            let yaw = sin(t*0.80)*0.030
            var q=rot(p,r.neck,neck); q=rotY(q,r.head,yaw); q=rot(q,r.head,head)
            if jawW>0 { q=rot(q,r.hinge,-jawAngle(kind,t,power,afterglow)*jawW) }
            return q
        }
        if part==7 { return rot(p,r.neck,(sin(t*1.15)*0.020+breath*0.045+afterglow*0.02)*0.7) }
        if part==2 || part==3 || part==10 || part==11 {
            let left = part==2 || part==3
            let base = left ? r.wingL : r.wingR, tip = left ? r.wingTipL : r.wingTipR
            let flap = sin(t*2.0)*0.16+breath*0.10, flap2 = sin(t*2.0-0.5)*0.22+breath*0.12
            var q=rot(p,base,left ? -flap : flap)
            if part==3 || part==11 { q=rot(q,tip,left ? -flap2 : flap2) }
            return q
        }
        if part>=4 && part<=6 {
            var q=p; let idx=part-4
            for k in 0...idx { q=rot(q,r.tail[min(k,r.tail.count-1)],sin(t*1.4-Double(k)*0.6)*(0.045+0.015*Double(k))) }
            return q
        }
        if part==9 {
            let b=blink(t)
            var best=r.eyes[0]; var bd=Double.greatestFiniteMagnitude
            for e in r.eyes { let d=(p.x-e.0)*(p.x-e.0)+(p.z-e.2)*(p.z-e.2); if d<bd { bd=d; best=e } }
            let k=1-0.90*b
            return V(x:best.0+(p.x-best.0)*(1-0.35*b),y:best.1+(p.y-best.1)*k,z:p.z)
        }
        return p
    }
    static func project(_ v:V, part:Int=0, flip:Bool, time:Double, power:Double, jaw:Double=1, afterglow:Double=0)->Projected {
        projectKind(1,v,part,jaw,flip,time,power,afterglow)
    }
    static func projectKind(_ kind:Int,_ v:V,_ part:Int,_ jaw:Double,_ flip:Bool,_ time:Double,_ power:Double,_ afterglow:Double)->Projected {
        let p=transform(kind,v,part,jaw,time,power,afterglow)
        let angle=0.24+sin(time*1.5)*0.07
        let xx=p.x*cos(angle)+p.z*sin(angle), zz = -p.x*sin(angle)+p.z*cos(angle)
        let f=4/max(0.5,4-zz)
        return Projected(x:(flip ? -xx:xx)*f,y:-(p.y+sin(time*2)*0.035)*f,z:zz)
    }
    static func pose(kind:Int,time:Double)->[Face] {
        guard kind==1 || kind==2 else { return [] }
        let frames=kind==1 ? dragonFrames : trexFrames
        let phase=max(0,time)*(kind==1 ? 9.365853440683564 : 6.4), i=Int(phase)%frames.count, f=phase-floor(phase)
        let a=frames[i], b=frames[(i+1)%frames.count]
        func mix(_ x:Double,_ y:Double)->Double { x+(y-x)*f }
        return a.indices.map { n in Face(color:a[n].color,part:a[n].part,jaw:mix(a[n].jaw,b[n].jaw),
            a:V(x:mix(a[n].a.x,b[n].a.x),y:mix(a[n].a.y,b[n].a.y),z:mix(a[n].a.z,b[n].a.z)),
            b:V(x:mix(a[n].b.x,b[n].b.x),y:mix(a[n].b.y,b[n].b.y),z:mix(a[n].b.z,b[n].b.z)),
            c:V(x:mix(a[n].c.x,b[n].c.x),y:mix(a[n].c.y,b[n].c.y),z:mix(a[n].c.z,b[n].c.z))) }
    }
    // Mouth interior is only generated while the jaw is open, so the closed silhouette is unchanged.
    static func mouth(_ kind:Int,time:Double,power:Double,afterglow:Double)->[Face] {
        let r=rig(kind); let openAmount=ease(power)+0.5*afterglow
        guard openAmount>0.02 else { return [] }
        let roof=kind==1 ? 0x3c0f16 : 0x4a1118, throat=0x2b070b, floor=kind==1 ? 0x410f18 : 0x50131b, tongue=kind==1 ? 0xc4586e : 0xd05a6e
        let hx=r.hinge.0, ly=r.lip.1, z=r.lipZ, fx=r.lip.0-0.075
        func P(_ x:Double,_ y:Double,_ zz:Double)->V { V(x:x,y:y,z:zz) }
        let upL=P(fx,ly+0.004,z*0.50), upR=P(fx,ly+0.004,-z*0.50)
        let ubL=P(hx+0.05,ly+0.010,z*0.34), ubR=P(hx+0.05,ly+0.010,-z*0.34)
        let loL=P(fx,ly-0.004,z*0.44), loR=P(fx,ly-0.004,-z*0.44)
        let lbL=P(hx+0.05,ly-0.028,z*0.30), lbR=P(hx+0.05,ly-0.028,-z*0.30)
        let tgL=P(fx-z*0.22,ly-0.002,z*0.22), tgR=P(fx-z*0.22,ly-0.002,-z*0.22)
        let back=P(hx+0.02,ly-0.004,0)
        return [Face(color:roof,part:1,jaw:0,a:upL,b:upR,c:ubR),Face(color:roof,part:1,jaw:0,a:upL,b:ubR,c:ubL),
                Face(color:throat,part:1,jaw:0.5,a:ubL,b:ubR,c:lbR),Face(color:throat,part:1,jaw:0.5,a:ubL,b:lbR,c:lbL),
                Face(color:floor,part:1,jaw:1,a:loL,b:lbL,c:lbR),Face(color:floor,part:1,jaw:1,a:loL,b:lbR,c:loR),
                Face(color:tongue,part:1,jaw:1,a:tgL,b:tgR,c:back)]
    }
    static func eyelids(_ kind:Int,time:Double)->[Face] {
        let b=blink(time); guard b>0.01 else { return [] }
        let r=rig(kind); var out:[Face]=[]
        for e in r.eyes {
            let color=kind==1 ? 0x5a1a1f : 0x6f7452
            let top=e.1+r.eyeR*0.95, bottom=top-2.0*r.eyeR*b, surf=e.2*1.36
            let l=V(x:e.0-r.eyeR*1.15,y:top,z:surf), rr=V(x:e.0+r.eyeR*1.15,y:top,z:surf)
            let bl=V(x:e.0-r.eyeR*1.15,y:bottom,z:surf), br=V(x:e.0+r.eyeR*1.15,y:bottom,z:surf)
            out.append(Face(color:color,part:12,jaw:0,a:l,b:rr,c:br)); out.append(Face(color:color,part:12,jaw:0,a:l,b:br,c:bl))
        }
        return out
    }
    static func frame(kind:Int,flip:Bool,time:Double,power:Double,afterglow:Double=0,overlay:Bool=false)->[DrawFace] {
        guard kind==1 || kind==2 else { return [] }
        var rows=pose(kind:kind,time:time)
        if overlay {
            rows.append(contentsOf: mouth(kind,time:time,power:power,afterglow:afterglow))
            rows.append(contentsOf: eyelids(kind,time:time))
        }
        return rows.map { face in
            let a=projectKind(kind,face.a,face.part,face.jaw,flip,time,power,afterglow)
            let b=projectKind(kind,face.b,face.part,face.jaw,flip,time,power,afterglow)
            let c=projectKind(kind,face.c,face.part,face.jaw,flip,time,power,afterglow)
            let ux=b.x-a.x,uy=b.y-a.y,uz=b.z-a.z,vx=c.x-a.x,vy=c.y-a.y,vz=c.z-a.z
            let nx=uy*vz-uz*vy,ny=uz*vx-ux*vz,nz=ux*vy-uy*vx
            let len=max(0.00001,sqrt(nx*nx+ny*ny+nz*nz))
            let shade=0.58+0.42*abs((nx*0.3-ny*0.6+nz*0.74)/len)
            return DrawFace(color:face.color,shade:shade,a:a,b:b,c:c)
        }.sorted{$0.depth<$1.depth}
    }
    // Emission point: between the upper and lower lip, just inside the mouth.
    static func muzzleLocal(kind:Int,time:Double,power:Double,afterglow:Double=0)->V {
        let r=rig(kind); let lip=r.lip
        let up=transform(kind,V(x:lip.0,y:lip.1+0.018,z:0),1,0,time,power,afterglow)
        let lo=transform(kind,V(x:lip.0,y:lip.1-0.018,z:0),1,1,time,power,afterglow)
        return V(x:(up.x+lo.x)/2-r.cavity*0.06,y:(up.y+lo.y)/2,z:(up.z+lo.z)/2)
    }
    static func muzzle(kind:Int,flip:Bool,time:Double,power:Double,afterglow:Double=0)->Projected {
        guard kind==1 || kind==2 else { return Projected(x:0,y:0,z:0) }
        let m=muzzleLocal(kind:kind,time:time,power:power,afterglow:afterglow)
        return projectKind(kind,m,0,0,flip,time,power,afterglow)
    }
    static func parse(_ s:String)->[Face] { s.split(separator:"\n").compactMap { line in
        let n=line.split(separator:" ").compactMap{Double($0)}; guard n.count==12 else{return nil}
        return Face(color:Int(n[0]),part:Int(n[1]),jaw:n[2]/9,
                    a:V(x:n[3],y:n[4],z:n[5]),b:V(x:n[6],y:n[7],z:n[8]),c:V(x:n[9],y:n[10],z:n[11]))
    }}
FRAMES_SWIFT
}
'''

KOTLIN = r'''internal object CreatureMesh {
 data class V(val x:Double,val y:Double,val z:Double)
 data class Face(val color:Int,val part:Int,val jaw:Double,val a:V,val b:V,val c:V)
 data class Projected(val x:Double,val y:Double,val z:Double)
 data class DrawFace(val color:Int,val shade:Double,val a:Projected,val b:Projected,val c:Projected){val depth get()=(a.z+b.z+c.z)/3}
 data class Rig(val hinge:Pair<Double,Double>,val lip:Pair<Double,Double>,val jawMax:Double,val restOpen:Double,val lipZ:Double,val cavity:Double,val eyes:List<Triple<Double,Double,Double>>,val eyeR:Double,val head:Pair<Double,Double>,val neck:Pair<Double,Double>,val wingL:Pair<Double,Double>,val wingR:Pair<Double,Double>,val wingTipL:Pair<Double,Double>,val wingTipR:Pair<Double,Double>,val tail:List<Pair<Double,Double>>)
 private val dragonRig=RIG_DRAGON
 private val trexRig=RIG_TREX
 private fun rig(kind:Int)=if(kind==1)dragonRig else trexRig
 private fun clamp(v:Double,a:Double,b:Double)=min(b,max(a,v))
 private fun pulse(x:Double,start:Double,dur:Double):Double{val u=(x-start)/dur;return if(u<=0||u>=1)0.0 else sin(PI*u).pow(1.5)}
 fun blink(t:Double):Double{val ph=t%4.4;return max(pulse(ph,3.02,0.14),0.85*pulse(ph,3.32,0.12))}
 private fun ease(p:Double)=clamp(p,0.0,1.0).pow(1.35)
 private fun rot(p:V,pivot:Pair<Double,Double>,a:Double):V{val c=cos(a);val s=sin(a);val dx=p.x-pivot.first;val dy=p.y-pivot.second;return V(pivot.first+dx*c-dy*s,pivot.second+dx*s+dy*c,p.z)}
 private fun rotY(p:V,pivot:Pair<Double,Double>,a:Double):V{val c=cos(a);val s=sin(a);val dx=p.x-pivot.first;val dz=p.z-pivot.second;return V(pivot.first+dx*c+dz*s,p.y,pivot.second-dx*s+dz*c)}
 fun jawAngle(kind:Int,t:Double,power:Double,afterglow:Double):Double{val r=rig(kind);val breath=clamp(power,0.0,1.0);return -r.restOpen+(r.jawMax+r.restOpen)*ease(breath)+0.008*(0.5+0.5*sin(t*2.3))*breath+afterglow*0.05}
 fun transform(kind:Int,p:V,part:Int,jawW:Double,t:Double,power:Double,afterglow:Double):V{
  val r=rig(kind);val breath=clamp(power,0.0,1.0)
  if(part==0||part==8)return p
  if(part==1){val neck=sin(t*1.15)*0.020+breath*0.045+afterglow*0.02;val head=-sin(t*1.15)*0.012-breath*0.030-afterglow*0.03;val yaw=sin(t*0.80)*0.030
   var q=rot(p,r.neck,neck);q=rotY(q,r.head,yaw);q=rot(q,r.head,head)
   if(jawW>0)q=rot(q,r.hinge,-jawAngle(kind,t,power,afterglow)*jawW);return q}
  if(part==7)return rot(p,r.neck,(sin(t*1.15)*0.020+breath*0.045+afterglow*0.02)*0.7)
  if(part==2||part==3||part==10||part==11){val left=part==2||part==3;val base=if(left)r.wingL else r.wingR;val tip=if(left)r.wingTipL else r.wingTipR
   val flap=sin(t*2.0)*0.16+breath*0.10;val flap2=sin(t*2.0-0.5)*0.22+breath*0.12
   var q=rot(p,base,if(left)-flap else flap);if(part==3||part==11)q=rot(q,tip,if(left)-flap2 else flap2);return q}
  if(part in 4..6){var q=p;val idx=part-4;for(k in 0..idx)q=rot(q,r.tail[min(k,r.tail.size-1)],sin(t*1.4-k*0.6)*(0.045+0.015*k));return q}
  if(part==9){val b=blink(t);var best=r.eyes[0];var bd=Double.MAX_VALUE
   for(e in r.eyes){val d=(p.x-e.first)*(p.x-e.first)+(p.z-e.third)*(p.z-e.third);if(d<bd){bd=d;best=e}}
   val k=1-0.90*b;return V(best.first+(p.x-best.first)*(1-0.35*b),best.second+(p.y-best.second)*k,p.z)}
  return p
 }
 fun project(v:V,part:Int=0,flip:Boolean,time:Double,power:Double,jaw:Double=1.0,afterglow:Double=0.0):Projected{
  val p=transform(1,v,part,jaw,time,power,afterglow)
  val angle=.24+sin(time*1.5)*.07;val xx=p.x*cos(angle)+p.z*sin(angle);val zz=-p.x*sin(angle)+p.z*cos(angle);val f=4/max(.5,4-zz)
  return Projected((if(flip)-xx else xx)*f,-(p.y+sin(time*2)*.035)*f,zz)
 }
 fun projectKind(kind:Int,v:V,part:Int,jaw:Double,flip:Boolean,time:Double,power:Double,afterglow:Double):Projected{
  val p=transform(kind,v,part,jaw,time,power,afterglow)
  val angle=.24+sin(time*1.5)*.07;val xx=p.x*cos(angle)+p.z*sin(angle);val zz=-p.x*sin(angle)+p.z*cos(angle);val f=4/max(.5,4-zz)
  return Projected((if(flip)-xx else xx)*f,-(p.y+sin(time*2)*.035)*f,zz)
 }
 fun pose(kind:Int,time:Double):List<Face>{
  if(kind !in 1..2)return emptyList()
  val frames=if(kind==1)dragonFrames else trexFrames
  val phase=max(0.0,time)*(if(kind==1)9.365853440683564 else 6.4);val i=phase.toInt()%frames.size;val f=phase-floor(phase)
  val a=frames[i];val b=frames[(i+1)%frames.size]
  fun mix(x:Double,y:Double)=x+(y-x)*f
  return a.indices.map{n->Face(a[n].color,a[n].part,mix(a[n].jaw,b[n].jaw),V(mix(a[n].a.x,b[n].a.x),mix(a[n].a.y,b[n].a.y),mix(a[n].a.z,b[n].a.z)),V(mix(a[n].b.x,b[n].b.x),mix(a[n].b.y,b[n].b.y),mix(a[n].b.z,b[n].b.z)),V(mix(a[n].c.x,b[n].c.x),mix(a[n].c.y,b[n].c.y),mix(a[n].c.z,b[n].c.z)))}
 }
 fun mouth(kind:Int,time:Double,power:Double,afterglow:Double):List<Face>{
  val r=rig(kind);val openAmount=ease(power)+0.5*afterglow;if(openAmount<=0.02)return emptyList()
  val roof=if(kind==1)0x3c0f16 else 0x4a1118;val throat=0x2b070b;val floor=if(kind==1)0x410f18 else 0x50131b;val tongue=if(kind==1)0xc4586e else 0xd05a6e
  val hx=r.hinge.first;val ly=r.lip.second;val z=r.lipZ;val fx=r.lip.first-0.075
  val upL=V(fx,ly+0.004,z*0.50);val upR=V(fx,ly+0.004,-z*0.50)
  val ubL=V(hx+0.05,ly+0.010,z*0.34);val ubR=V(hx+0.05,ly+0.010,-z*0.34)
  val loL=V(fx,ly-0.004,z*0.44);val loR=V(fx,ly-0.004,-z*0.44)
  val lbL=V(hx+0.05,ly-0.028,z*0.30);val lbR=V(hx+0.05,ly-0.028,-z*0.30)
  val tgL=V(fx-z*0.22,ly-0.002,z*0.22);val tgR=V(fx-z*0.22,ly-0.002,-z*0.22)
  val back=V(hx+0.02,ly-0.004,0.0)
  return listOf(Face(roof,1,0.0,upL,upR,ubR),Face(roof,1,0.0,upL,ubR,ubL),Face(throat,1,0.5,ubL,ubR,lbR),Face(throat,1,0.5,ubL,lbR,lbL),Face(floor,1,1.0,loL,lbL,lbR),Face(floor,1,1.0,loL,lbR,loR),Face(tongue,1,1.0,tgL,tgR,back))
 }
 fun eyelids(kind:Int,time:Double):List<Face>{
  val b=blink(time);if(b<=0.01)return emptyList();val r=rig(kind);val out=mutableListOf<Face>()
  for(e in r.eyes){val color=if(kind==1)0x5a1a1f else 0x6f7452;val top=e.second+r.eyeR*0.95;val bottom=top-2.0*r.eyeR*b;val surf=e.third*1.36
   val l=V(e.first-r.eyeR*1.15,top,surf);val rr=V(e.first+r.eyeR*1.15,top,surf);val bl=V(e.first-r.eyeR*1.15,bottom,surf);val br=V(e.first+r.eyeR*1.15,bottom,surf)
   out.add(Face(color,12,0.0,l,rr,br));out.add(Face(color,12,0.0,l,br,bl))}
  return out
 }
 fun frame(kind:Int,flip:Boolean,time:Double,power:Double,afterglow:Double=0.0,overlay:Boolean=false):List<DrawFace>{
  if(kind !in 1..2)return emptyList()
  val rows=pose(kind,time)+(if(overlay) mouth(kind,time,power,afterglow)+eyelids(kind,time) else emptyList())
  return rows.map{face->val a=projectKind(kind,face.a,face.part,face.jaw,flip,time,power,afterglow);val b=projectKind(kind,face.b,face.part,face.jaw,flip,time,power,afterglow);val c=projectKind(kind,face.c,face.part,face.jaw,flip,time,power,afterglow)
   val ux=b.x-a.x;val uy=b.y-a.y;val uz=b.z-a.z;val vx=c.x-a.x;val vy=c.y-a.y;val vz=c.z-a.z
   val nx=uy*vz-uz*vy;val ny=uz*vx-ux*vz;val nz=ux*vy-uy*vx;val len=max(.00001,sqrt(nx*nx+ny*ny+nz*nz));val shade=.58+.42*abs((nx*.3-ny*.6+nz*.74)/len)
   DrawFace(face.color,shade,a,b,c)}.sortedBy{it.depth}
 }
 fun muzzleLocal(kind:Int,time:Double,power:Double,afterglow:Double=0.0):V{
  val r=rig(kind);val lip=r.lip
  val up=transform(kind,V(lip.first,lip.second+0.018,0.0),1,0.0,time,power,afterglow)
  val lo=transform(kind,V(lip.first,lip.second-0.018,0.0),1,1.0,time,power,afterglow)
  return V((up.x+lo.x)/2-r.cavity*0.06,(up.y+lo.y)/2,(up.z+lo.z)/2)
 }
 fun muzzle(kind:Int,flip:Boolean,time:Double,power:Double,afterglow:Double=0.0):Projected{
  if(kind !in 1..2)return Projected(0.0,0.0,0.0)
  return projectKind(kind,muzzleLocal(kind,time,power,afterglow),0,0.0,flip,time,power,afterglow)
 }
 private fun parse(s:String)=s.trim().lines().filter{it.isNotBlank()}.map{line->val n=line.split(" ").map(String::toDouble);Face(n[0].toInt(),n[1].toInt(),n[2]/9,V(n[3],n[4],n[5]),V(n[6],n[7],n[8]),V(n[9],n[10],n[11]))}
 private val trexFrames by lazy { listOf(KT_TREX) }
 private val dragonFrames by lazy { listOf(KT_DRAGON) }
}
'''


def swift_frames(name):
    blocks = frames_of(name)
    key = 'trexFrames' if name == 'Trex' else 'dragonFrames'
    return ('    static let %s: [[Face]] = [\n' % key) + \
        ',\n'.join('parse("""\n' + b.strip() + '\n""")' for b in blocks) + '\n    ]\n'


def kt_frames(name):
    out = []
    for block in frames_of(name):
        lines = block.strip().splitlines()
        chunks = ['"""\n' + '\n'.join(lines[i:i + 150]) + '\n"""' for i in range(0, len(lines), 150)]
        out.append('parse(listOf(' + ','.join(chunks) + ').joinToString("\\n"))')
    return ','.join(out)


def replace_swift(path):
    s = path.read_text()
    start = s.index('struct CreatureMesh {')
    end = s.index('struct MediaMath {')
    body = SWIFT.replace('RIG_DRAGON', rig_literal('Dragon', 'swift')).replace('RIG_TREX', rig_literal('Trex', 'swift'))
    body = body.replace('FRAMES_SWIFT', swift_frames('Trex') + swift_frames('Dragon'))
    path.write_text(s[:start] + body + '\n\n' + s[end:])


def replace_kotlin(path):
    s = path.read_text()
    start = s.index('internal object CreatureMesh {')
    end = s.index('internal object MediaMath {')
    body = KOTLIN.replace('RIG_DRAGON', rig_literal('Dragon', 'kotlin')).replace('RIG_TREX', rig_literal('Trex', 'kotlin'))
    body = body.replace('KT_TREX', kt_frames('Trex')).replace('KT_DRAGON', kt_frames('Dragon'))
    path.write_text(s[:start] + body + '\n\n' + s[end:])


if __name__ == '__main__':
    replace_swift(ROOT / 'ios/BlowMagic/BreathDetector.swift')
    replace_kotlin(ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt')
    print('injected')
