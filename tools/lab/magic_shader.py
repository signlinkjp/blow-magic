#!/usr/bin/env python3
"""One canonical six-effect particle body, emitted into the three native copies.

The shipping app carries the same fragment body in three languages:
  * ios/BlowMagic/MagicParticles.metal          (SwiftUI stitchable + Metal batch)
  * android/.../MagicGpuParticles.kt             (AGSL RuntimeShader preview)
  * android/.../MagicBatchRenderer.kt            (OpenGL ES 3.0 batch fragment)

No.023-F replaces the hand-copied bodies with one source of truth. Edit BODY here,
run `python3 tools/lab/magic_shader.py --write`, and `--check` proves the committed
files still match (CI/tests/run-no023f.sh does the same).

Only two syntax differences exist between the three dialects:
  * ATAN2(y, x)  ->  atan2(y, x) on Metal, atan(y, x) in GLSL/AGSL
  * the caller supplies the final return/colour statement.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
METAL = ROOT / 'ios/BlowMagic/MagicParticles.metal'
AGSL = ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/MagicGpuParticles.kt'
GLSL = ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/MagicBatchRenderer.kt'

BEGIN = '// >>> MAGIC-BODY'
END = '// <<< MAGIC-BODY'
HBEGIN = '// >>> MAGIC-HELPERS'
HEND = '// <<< MAGIC-HELPERS'


def indent(text, spaces):
    pad = ' ' * spaces
    return '\n'.join(pad + line if line.strip() else line for line in text.splitlines())


HELPERS = '''// No.023-F shared helpers. Value noise + fBm give every effect a broken,
// volumetric silhouette instead of a flat sprite.
float mhash(float2 q){ return fract(sin(dot(q,float2(127.1,311.7)))*43758.5453123); }
float mnoise(float2 q){
 float2 i=floor(q); float2 f=fract(q); float2 u=f*f*(3.0-2.0*f);
 float a=mhash(i), b=mhash(i+float2(1.0,0.0)), c=mhash(i+float2(0.0,1.0)), d=mhash(i+float2(1.0,1.0));
 return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}
float mfbm(float2 q){
 return 0.56*mnoise(q)+0.28*mnoise(q*2.03+float2(5.1,1.7))+0.16*mnoise(q*4.11+float2(2.3,9.2));
}'''

BODY = '''// kind: 0 wind, 1 bubble, 2 fire, 3 ice, 4 water, 5 petals.
float r=length(p);
float angle=ATAN2(p.y,p.x);
float age=clamp(1.0-opacity,0.0,1.0);
float alpha=0.0; float3 rgb=float3(1.0);
if(kind<0.5){
 // WIND: three tapered strands plus a thin haze so the ribbon reads as moving air.
 float wav=0.26*sin(p.x*4.6-phase*1.7)+0.10*sin(p.x*10.0+phase*2.4);
 float s1=exp(-70.0*pow(abs(p.y-wav),2.0));
 float s2=exp(-95.0*pow(abs(p.y-wav-0.30),2.0))*0.62;
 float s3=exp(-130.0*pow(abs(p.y-wav+0.27),2.0))*0.40;
 float taper=1.0-smoothstep(0.55,1.0,abs(p.x));
 float haze=exp(-1.5*p.x*p.x)*exp(-3.2*p.y*p.y)*0.10;
 float fil=pow(max(0.0,sin(p.x*24.0+p.y*11.0+phase*3.0)),10.0)*exp(-2.4*p.y*p.y)*0.30;
 float flutter=0.78+0.22*sin(p.x*9.0-phase*2.0);
 float fine=exp(-160.0*pow(abs(p.y-wav-0.10),2.0))*taper;
 // No.026-D: a faint leading edge marks where the gust is going; the strand cores carry less
 // alpha so the air stays see-through instead of turning into a white band.
 float lead=exp(-5.0*pow(p.x-0.68,2.0))*taper*0.16;
 alpha=(s1*0.60+s2*0.38+s3*0.26+haze+fil*0.46+lead)*taper*flutter+fine*0.10;
 rgb=mix(float3(0.45,0.85,1.0),float3(0.92,0.99,1.0),clamp(s1*0.95+s3*0.5,0.0,1.0));
}else if(kind<1.5){
 // BUBBLE: thin film, iridescent rim, twin highlights, faint transmission of the camera.
 float rim=exp(-150.0*pow(abs(r-0.86),2.0));
 float fres=pow(clamp(r/0.90,0.0,1.0),5.0)*(1.0-smoothstep(0.84,0.92,r));
 float hi=exp(-26.0*length((p-float2(-0.32,-0.38))*float2(0.85,2.2)));
 float hi2=exp(-42.0*length(p-float2(0.44,0.36)));
 float arc=exp(-160.0*pow(abs(r-0.74),2.0))*pow(max(0.0,cos(angle+1.9)),10.0);
 float body=1.0-smoothstep(0.72,0.90,r);
 float3 film=0.5+0.5*cos(float3(0.0,2.1,4.2)+angle*2.0+phase*0.6+r*5.0);
 rgb=mix(film,float3(1.0),clamp(hi*3.0+hi2*1.6+arc*0.9,0.0,1.0));
 // No.026-D: less fill and a lower secondary arc keep the film transparent, with a caustic
 // where the lens of the bubble would collect light.
 rgb=mix(rgb,float3(0.78,0.94,1.0),body*0.15);
 float inner=exp(-110.0*pow(abs(r-0.66),2.0))*pow(max(0.0,cos(angle-2.6)),6.0);
 float caustic=exp(-46.0*length(p-float2(0.16,0.44)))*0.30;
 float burst=smoothstep(0.82,0.96,age);
 float pop=exp(-230.0*pow(abs(r-(0.82+0.14*burst)),2.0))*burst;
 pop*=0.48+0.52*pow(max(0.0,cos(angle*5.0+phase)),4.0);
 alpha=(rim*0.82+fres*0.48+body*0.04+hi+hi2*0.62+arc*0.32+inner*0.20+caustic)*(1.0-burst*0.8)+pop*0.65;
}else if(kind<2.5){
 // FIRE: a tapered turbulent flame body with a hot base and a torn tip.
 // NOTE: p.y points DOWN (screen space in all three dialects), so up=1 is the tip.
 float up=clamp((0.95-p.y)/1.90,0.0,1.0);
 float lean=0.22*sin(phase*1.1+up*3.0);
 float wprof=(0.58*pow(1.0-up,0.50)+0.14)*(0.82+0.18*smoothstep(0.0,0.28,up));
 float dx=(p.x-lean*(0.22+0.78*up))/wprof;
 float n1=mfbm(float2(dx*1.25+phase*0.5,up*2.5-phase*1.9));
 float n2=mnoise(float2(dx*3.2-phase*0.8,up*6.0-phase*3.3));
 float body=1.0-smoothstep(0.30,1.02,abs(dx));
 float tear=smoothstep(0.08,0.60,0.86*n1+0.30*(1.0-abs(dx))+0.10*n2);
 float tipTop=0.58+0.36*(n1-0.5);
 float tip=1.0-smoothstep(tipTop-0.10,tipTop+0.16,up);
 // Two offset noise samples approximate layered optical depth, not true volume raymarching.
 float back=mnoise(float2(dx*2.1+0.62,up*4.2-phase*2.1));
 float frontLayer=body*tear*tip*smoothstep(-0.03,0.09,up);
 float backLayer=body*tip*smoothstep(0.15,0.72,back)*smoothstep(0.02,0.14,up)*0.50;
 float density=1.0-(1.0-frontLayer)*(1.0-backLayer);
 // Thin hot filaments across the thicker core; use existing noise to avoid another fBm.
 float filament=pow(max(0.0,cos(dx*10.0+up*13.0-phase*4.0+n2*5.0)),8.0)*frontLayer*(1.0-up);
 float heat=clamp(density*(1.15-0.80*up)*(0.50+0.80*n2)+filament*0.20,0.0,1.0);
 float soot=density*smoothstep(0.40,0.86,up)*0.60;
 float smoke=exp(-3.5*pow(abs(dx),2.0))*smoothstep(0.48,0.72,up)*(1.0-smoothstep(0.83,0.99,up))*back*age*0.22;
 float3 cSmoke=float3(0.20,0.18,0.18);
 float3 cSoot=float3(0.46,0.08,0.02);
 float3 cOrange=float3(1.0,0.36,0.05);
 float3 cAmber=float3(1.0,0.78,0.26);
 float3 cCore=float3(1.0,0.97,0.88);
 rgb=mix(cSmoke,cSoot,smoothstep(0.02,0.14,heat));
 rgb=mix(rgb,cOrange,smoothstep(0.12,0.36,heat));
 rgb=mix(rgb,cAmber,smoothstep(0.34,0.60,heat));
 rgb=mix(rgb,cCore,smoothstep(0.74,1.06,heat));
 rgb=mix(rgb,float3(0.30,0.20,0.14),soot*0.32);
 float ember=pow(max(0.0,mnoise(float2(p.x*7.0,p.y*7.0-phase*9.0))),16.0)*(1.0-smoothstep(0.0,0.72,up))*1.7;
 rgb=mix(rgb,float3(1.0,0.88,0.52),clamp(ember,0.0,1.0));
 rgb=mix(rgb,cSmoke,clamp(smoke*1.8,0.0,0.5));
 // No.026-D: a hot ring at the base roots the plume at the mouth instead of letting it float.
 float baseFlare=exp(-16.0*pow(up-0.05,2.0))*body*0.30;
 rgb=mix(rgb,float3(1.0,0.93,0.80),clamp(baseFlare*1.6,0.0,1.0));
 alpha=clamp(density*0.72+ember*0.34+soot*0.10+smoke+baseFlare*0.35,0.0,1.0);
}else if(kind<3.5){
 // ICE: faceted hex crystal, bright six-ray core, branch sparkle, deep blue body.
 float sector=angle-1.0471976*floor(angle/1.0471976+0.5);
 float ray=pow(abs(cos(angle*3.0)),55.0);
 float facet=exp(-60.0*abs(r-0.26))*pow(abs(cos(angle*6.0)),4.0);
 float2 hp=float2(r*cos(sector),r*sin(sector));
 float hex=1.0-smoothstep(0.34,0.50,length(float2(hp.x*1.0,hp.y*1.15)));
 float branch=exp(-80.0*abs(abs(hp.y)-(0.58-hp.x)*0.66))*smoothstep(0.26,0.36,hp.x)*(1.0-smoothstep(0.56,0.64,hp.x));
 float branch2=exp(-90.0*abs(abs(hp.y)-(0.80-hp.x)*0.68))*smoothstep(0.54,0.62,hp.x)*(1.0-smoothstep(0.80,0.86,hp.x));
 float frost=exp(-9.0*r*r)*0.10;
 float spark=exp(-70.0*abs(r-0.80))*pow(abs(cos(angle*3.0)),90.0)*(0.55+0.45*sin(phase*2.0));
 float facetBody=1.0-smoothstep(0.34,0.56,length(float2(hp.x*1.0,hp.y*1.12)));
 float glint=exp(-100.0*abs(r-0.45))*pow(max(0.0,cos(angle*6.0-phase)),20.0);
 float bevel=exp(-80.0*abs(r-0.32))*pow(abs(cos(angle*3.0+0.4)),10.0);
 float shade=clamp(ray*0.95+facet*0.45+hex*((1.0-r)*1.1)+spark+glint*0.45+bevel*0.30,0.0,1.0);
 rgb=mix(float3(0.05,0.38,0.88),float3(0.92,1.0,1.0),shade);
 rgb=mix(rgb,float3(0.72,0.95,1.0),hex*0.25*(1.0-r));
 // No.026-D: a translucent facet body plus one hard gloss streak give the crystal depth and
 // a wet, polished surface instead of six flat lines.
 float facetFill=hex*(1.0-smoothstep(0.30,0.52,length(hp)))*0.24;
 rgb=mix(rgb,float3(0.30,0.72,1.0),facetFill);
 float gloss=exp(-130.0*abs(dot(hp,float2(0.52,0.85))-0.10))*hex;
 rgb=mix(rgb,float3(1.0),clamp(gloss,0.0,1.0));
 float edge=1.0-smoothstep(0.86,0.97,r);
 alpha=(ray*0.60+hex*0.46+facet*0.45+branch*0.50+branch2*0.40+facetBody*0.24+frost+spark*0.65+gloss*0.40)*edge;
}else if(kind<4.5){
 // WATER: teardrop with refracted body, hard specular, rim light and a thin tail.
 float w=max(0.16,0.40*(0.95+0.10*p.y));
 float d=length(float2(p.x/w,(p.y+0.05)*1.02));
 float body=1.0-smoothstep(0.58,0.96,d);
 float rim=exp(-30.0*pow(abs(d-0.88),2.0));
 float hi=exp(-28.0*length(p-float2(-0.14,0.18)));
 float refr=exp(-3.4*length(float2(p.x+0.09,p.y-0.04)));
 rgb=mix(float3(0.02,0.42,0.95),float3(0.70,0.97,1.0),clamp(0.30+hi*2.2+rim*0.9+refr*0.55,0.0,1.0));
 alpha=body*0.55+rim*0.65+hi*1.05;
 float tail=exp(-80.0*pow(abs(p.x),2.0))*smoothstep(0.45,1.0,p.y)*0.34;
 rgb=mix(rgb,float3(0.88,1.0,1.0),clamp(tail*2.0,0.0,1.0));
 float glint=exp(-60.0*length(p-float2(0.12,-0.24)));
 rgb=mix(rgb,float3(0.96,1.0,1.0),clamp(glint*2.0,0.0,1.0));
 // No.026-D: a thin bottom caustic and a lower body alpha keep a drop of water transparent.
 float caustic=exp(-42.0*length(p-float2(0.20,0.46)))*0.26;
 rgb=mix(rgb,float3(0.86,0.99,1.0),caustic);
 alpha=body*0.48+rim*0.65+hi*1.02+caustic*0.6;
 alpha+=tail+glint*0.40;
 alpha*=1.0-0.12*age;
}else{
 // PETALS: veined, curled petal; brighter face, darker curled edge, soft silhouette.
 float ca=cos(phase), sa=sin(phase);
 float2 q=float2(p.x*ca-p.y*sa,p.x*sa+p.y*ca);
 float w=0.34+0.12*abs(cos(phase*0.6));
 float d=length(float2(q.x/w,q.y*0.88));
 float body=1.0-smoothstep(0.72,1.00,d);
 float vein=exp(-55.0*abs(q.x+0.06*q.y*q.y*2.0));
 float shade=0.50-0.34*q.y;
 float curl=smoothstep(0.62,1.0,abs(q.x)/max(w,0.05));
 rgb=mix(float3(1.0,0.30,0.55),float3(1.0,0.94,0.97),clamp(shade+vein*0.36,0.0,1.0));
 rgb=mix(rgb,float3(0.66,0.08,0.28),curl*0.55);
 float sideVein=exp(-45.0*abs(abs(q.x)-0.17*(1.0-abs(q.y))))*body;
 rgb=mix(rgb,float3(1.0,0.72,0.82),clamp(vein*0.18+sideVein*0.16,0.0,0.5));
 // No.026-D: a folded crease and a darkened rim shade the petal as it turns.
 float crease=exp(-70.0*abs(q.x+0.10*q.y))*body;
 float rimShade=smoothstep(0.80,1.0,d);
 rgb=mix(rgb,float3(1.0,0.86,0.91),crease*0.10);
 rgb=mix(rgb,float3(0.55,0.04,0.22),rimShade*0.35);
 alpha=body*(0.86+0.06*cos(phase*1.2));
}
alpha=clamp(alpha*opacity*(1.0-smoothstep(0.92,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);'''


def for_metal():
    return BODY.replace('ATAN2(', 'atan2(')


def for_glsl_like():
    return BODY.replace('ATAN2(', 'atan(')


def glsl_types(text):
    """GLSL ES has no float2/float3; only AGSL (SkSL) and Metal keep those names."""
    return text.replace('float3', 'vec3').replace('float2', 'vec2').replace('float4', 'vec4')


def replace_block(text, body, indent_spaces, begin=BEGIN, end_marker=END):
    start = text.index(begin)
    end = text.index(end_marker)
    line_start = text.rfind('\n', 0, start) + 1
    line_end = text.index('\n', end) + 1
    payload = indent(body, indent_spaces)
    return text[:line_start] + begin + '\n' + payload + '\n' + end_marker + '\n' + text[line_end:]


def emit():
    metal = METAL.read_text()
    agsl = AGSL.read_text()
    glsl = GLSL.read_text()
    metal = replace_block(metal, for_metal(), 0)
    agsl = replace_block(agsl, for_glsl_like(), 0)
    metal = replace_block(metal, HELPERS, 0, HBEGIN, HEND)
    agsl = replace_block(agsl, HELPERS, 0, HBEGIN, HEND)
    glsl = replace_block(glsl, glsl_types(HELPERS), 0, HBEGIN, HEND)
    glsl = replace_block(glsl, glsl_types(for_glsl_like()), 0)
    METAL.write_text(metal)
    AGSL.write_text(agsl)
    GLSL.write_text(glsl)


def check():
    problems = 0
    for path, body, helpers in ((METAL, for_metal(), HELPERS), (AGSL, for_glsl_like(), HELPERS),
                                (GLSL, glsl_types(for_glsl_like()), glsl_types(HELPERS))):
        text = path.read_text()
        ok = True
        for begin, end_marker, expected, name in ((HBEGIN, HEND, helpers, 'helpers'), (BEGIN, END, body, 'body')):
            start = text.index(begin)
            end = text.index(end_marker)
            actual = text[text.index('\n', start) + 1:end].rstrip('\n')
            if actual != expected:
                ok = False
                problems += 1
                print('FAIL %s %s differs from tools/lab/magic_shader.py' % (path.relative_to(ROOT), name))
        if ok:
            print('PASS %s' % path.relative_to(ROOT))
    if problems:
        print('%d shader copies out of sync' % problems)
        return 1
    print('ALL SHADER COPIES IN SYNC')
    return 0


if __name__ == '__main__':
    if '--write' in sys.argv:
        emit()
        print('wrote three shader copies')
    elif '--check' in sys.argv:
        sys.exit(check())
    else:
        print(__doc__)
