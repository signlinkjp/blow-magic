from pathlib import Path
r=Path('blow-magic-no004')
p=r/'ios/BlowMagic/BreathDetector.swift';s=p.read_text();s=s.replace('let source=kind==1 ? dragon : trexFrames[Int(time * 6.4) % trexFrames.count]','let source=pose(kind:kind,time:time)')
insert='''
    static func pose(kind:Int,time:Double)->[Face] {
        guard kind==2 else { return kind==1 ? dragon : [] }
        let phase=max(0,time)*6.4, i=Int(phase)%trexFrames.count, f=phase-floor(phase)
        let a=trexFrames[i], b=trexFrames[(i+1)%trexFrames.count]
        func mix(_ a:V,_ b:V)->V { V(x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f,z:a.z+(b.z-a.z)*f) }
        return a.indices.map { n in Face(color:a[n].color,part:trexFrames[0][n].part,a:mix(a[n].a,b[n].a),b:mix(a[n].b,b[n].b),c:mix(a[n].c,b[n].c)) }
    }
    static func muzzle(kind:Int,flip:Bool,time:Double,power:Double)->Projected {
        guard kind==2 else { return project(V(x:0.96,y:0.41,z:0),flip:flip,time:time,power:power) }
        let vertices=pose(kind:kind,time:time).flatMap { [$0.a,$0.b,$0.c] }
        let tip=vertices.map{$0.x}.max() ?? 1.12
        let band=vertices.filter{$0.x > tip-0.12}
        let upper=band.max(by:{$0.y<$1.y}) ?? V(x:tip,y:0.45,z:0)
        let lower=band.min(by:{$0.y<$1.y}) ?? V(x:tip,y:0.3,z:0)
        let a=project(V(x:tip,y:upper.y,z:0),flip:flip,time:time,power:power)
        let b=project(V(x:tip,y:lower.y,z:0),part:1,flip:flip,time:time,power:power)
        return Projected(x:(a.x+b.x)/2,y:(a.y+b.y)/2,z:(a.z+b.z)/2)
    }
'''
s=s.replace('    static func frame(',insert+'    static func frame(',1);p.write_text(s)
p=r/'android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt';s=p.read_text().replace('(if(kind==1)dragon else trexFrames[(time * 6.4).toInt() % trexFrames.size])','pose(kind,time)');insert='''
 fun pose(kind:Int,time:Double):List<Face>{
  if(kind!=2)return if(kind==1)dragon else emptyList()
  val phase=max(0.0,time)*6.4;val i=phase.toInt()%trexFrames.size;val f=phase-floor(phase)
  val a=trexFrames[i];val b=trexFrames[(i+1)%trexFrames.size]
  fun mix(a:V,b:V)=V(a.x+(b.x-a.x)*f,a.y+(b.y-a.y)*f,a.z+(b.z-a.z)*f)
  return a.indices.map{n->Face(a[n].color,trexFrames[0][n].part,mix(a[n].a,b[n].a),mix(a[n].b,b[n].b),mix(a[n].c,b[n].c))}
 }
 fun muzzle(kind:Int,flip:Boolean,time:Double,power:Double):Projected{
  if(kind!=2)return project(V(.96,.41,0.0),flip=flip,time=time,power=power)
  val vertices=pose(kind,time).flatMap{listOf(it.a,it.b,it.c)};val tip=vertices.maxOf{it.x}
  val band=vertices.filter{it.x>tip-.12};val upper=band.maxBy{it.y};val lower=band.minBy{it.y}
  val a=project(V(tip,upper.y,0.0),flip=flip,time=time,power=power)
  val b=project(V(tip,lower.y,0.0),part=1,flip=flip,time=time,power=power)
  return Projected((a.x+b.x)/2,(a.y+b.y)/2,(a.z+b.z)/2)
 }
''';s=s.replace(' fun frame(',insert+' fun frame(',1);p.write_text(s)
p=r/'ios/BlowMagic/MagicScreen.swift';s=p.read_text().replace('CreatureMesh.project(.init(x:creature == 2 ? 1.12 : 0.96,y:creature == 2 ? 0.39 : 0.41,z:0),flip:layout.flip,time:t,power:Double(power))','CreatureMesh.muzzle(kind:creature,flip:layout.flip,time:t,power:Double(power))');p.write_text(s)
p=r/'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt';s=p.read_text().replace('CreatureMesh.project(CreatureMesh.V(if(creature==2)1.12 else .96,if(creature==2).39 else .41,0.0),flip=flip,time=time,power=power.toDouble())','CreatureMesh.muzzle(kind=creature,flip=flip,time=time,power=power.toDouble())');p.write_text(s)
