#!/usr/bin/env python3
"""Selected functions from user-supplied free-kit/tools/make_sounds.py.
Original synthesized sounds; no external audio. See FREE-KIT-AUDIO.md.
Use numpy 2.3.5 to reproduce the uploaded PCM. Verify against source hashes.
"""
import numpy as np
import hashlib, wave, pathlib, shutil, sys
SR=44100
PEAK=10**(-3/20)
def t_axis(seconds): return np.arange(int(round(seconds*SR)))/SR
def noise(n,seed): return np.random.default_rng(seed).standard_normal(n)
def env_ad(n,attack,decay,curve=2.0,sustain=0.0):
    a=max(1,int(attack*SR)); d=max(1,int(decay*SR)); e=np.full(n,float(sustain))
    e[:min(a,n)]=np.linspace(0,1,min(a,n))**0.6
    if a<n:
        m=min(d,n-a); e[a:a+m]=sustain+(1-sustain)*np.exp(-np.linspace(0,curve*4,m))
    return e
def env_asr(n,attack,release,sustain=1.0):
    a=min(max(1,int(attack*SR)),n); r=min(max(1,int(release*SR)),n); e=np.full(n,float(sustain))
    e[:a]=np.linspace(0,sustain,a)**0.7; e[n-r:]*=np.linspace(1,0,r)**1.5
    return e
def coeff(kind,fc,q,gain_db=0.0):
    fc=min(max(fc,20.0),SR*0.45); w0=2*np.pi*fc/SR; alpha=np.sin(w0)/(2*max(q,0.05)); cw=np.cos(w0); A=10**(gain_db/40.0)
    if kind=="lp": b0=(1-cw)/2; b1=1-cw; b2=(1-cw)/2; a0=1+alpha; a1=-2*cw; a2=1-alpha
    elif kind=="hp": b0=(1+cw)/2; b1=-(1+cw); b2=(1+cw)/2; a0=1+alpha; a1=-2*cw; a2=1-alpha
    elif kind=="bp": b0=alpha; b1=0; b2=-alpha; a0=1+alpha; a1=-2*cw; a2=1-alpha
    elif kind=="peak": b0=1+alpha*A; b1=-2*cw; b2=1-alpha*A; a0=1+alpha/A; a1=-2*cw; a2=1-alpha/A
    else: raise ValueError(kind)
    return np.array([b0/a0,b1/a0,b2/a0]),np.array([1.0,a1/a0,a2/a0])
def biquad(x,kind,fc,q=0.707,gain_db=0.0):
    b,a=coeff(kind,fc,q,gain_db); y=np.zeros_like(x); x1=x2=y1=y2=0.0
    for i in range(len(x)):
        v=b[0]*x[i]+b[1]*x1+b[2]*x2-a[1]*y1-a[2]*y2; y[i]=v; x2,x1=x1,x[i]; y2,y1=y1,v
    return y
def sweep(x,kind,fc_start,fc_end,q=1.0,curve=1.0,block=128):
    y=np.zeros_like(x); x1=x2=y1=y2=0.0; n=len(x)
    for s in range(0,n,block):
        p=(s/max(1,n-1))**curve; fc=fc_start*(fc_end/fc_start)**p; b,a=coeff(kind,fc,q)
        for i in range(s,min(n,s+block)):
            v=b[0]*x[i]+b[1]*x1+b[2]*x2-a[1]*y1-a[2]*y2; y[i]=v; x2,x1=x1,x[i]; y2,y1=y1,v
    return y
def lp24(x,fc,q=0.707): return biquad(biquad(x,"lp",fc,q),"lp",fc,q)
def brown(n,seed):
    b=np.cumsum(noise(n,seed)); b=b-np.linspace(b[0],b[-1],n)
    return b/(np.max(np.abs(b)) or 1.0)
def reverb(x,decay=0.6,mix=0.25,seed=7):
    r=np.random.default_rng(seed); out=np.zeros(len(x)+int(SR*decay)+1); out[:len(x)]=x; acc=np.zeros_like(out)
    for d in (0.031,0.037,0.041,0.047):
        delay=int(d*SR); g=0.72; buf=np.zeros_like(out)
        for i in range(delay,len(out)): buf[i]=out[i-delay]+g*buf[i-delay]
        acc+=buf*r.uniform(0.7,1.0)
    acc/=4
    for d in (0.005,0.0017):
        delay=int(d*SR); y=np.zeros_like(acc)
        for i in range(len(acc)): y[i]=-0.5*acc[i]+acc[i-delay]+0.5*(y[i-delay] if i>=delay else 0)
        acc=y
    return x*(1-mix)+acc[:len(x)]*mix*2.0
def osc_saw(freq,n,harmonics=24):
    phase=2*np.pi*np.cumsum(np.broadcast_to(freq,n))/SR; s=np.zeros(n)
    for k in range(1,harmonics+1): s+=np.sin(k*phase)/k
    return s*0.55
def sine_sweep(f0,f1,n,curve=1.0):
    t=np.linspace(0,1,n)**curve; f=f0*(f1/f0)**t
    return np.sin(2*np.pi*np.cumsum(f)/SR),f
def click(n=500,seed=3,tone=2600):
    x=noise(n,seed)*np.exp(-np.linspace(0,18,n)); t=np.arange(n)/SR
    return x+0.5*np.sin(2*np.pi*tone*t)*np.exp(-np.linspace(0,30,n))
def grains(n,count,seed=11,lo=0.0,hi=1.0,amp=(0.1,0.5)):
    r=np.random.default_rng(seed); out=np.zeros(n)
    for _ in range(count):
        pos=int(r.uniform(lo,hi)*(n-900)); ln=int(r.uniform(60,700)); g=click(ln,int(r.integers(0,1e6)),tone=r.uniform(1500,6000))
        out[pos:pos+ln]+=g*r.uniform(*amp)
    return out
def loopify(x,ms=250):
    k=min(int(SR*ms/1000),len(x)//4); head=x[:k].copy(); tail=x[len(x)-k:]; ramp=np.linspace(0,1,k)
    x[:k]=head*ramp+tail*(1-ramp)
    return x[:len(x)-k]
def save(path,x,mix):
    x=np.asarray(x,dtype=np.float64)
    if mix>0: x=reverb(x,mix=mix)
    x=x*1.0; k=min(max(1,int(SR*6/1000)),len(x)//2); x[:k]*=np.linspace(0,1,k); x[-k:]*=np.linspace(1,0,k)
    x=x/(np.max(np.abs(x)) or 1.0)*PEAK
    pcm=np.clip(x*32767,-32768,32767).astype("<i2")
    with wave.open(str(path),"wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
def fire_cast():
    n=int(round(1.7*SR)); t=t_axis(1.7)
    low=lp24(brown(n,1),420,0.8)*1.6; tongue=sweep(noise(n,2),"bp",260,1100,q=1.6,curve=0.5)*0.55; tongue=lp24(tongue,4500)
    flicker=0.72+0.28*np.sin(2*np.pi*8.5*t+0.4)*np.sin(2*np.pi*2.7*t)
    e=env_ad(n,0.09,n/SR,curve=1.3,sustain=0.06); whoomp,_=sine_sweep(110,52,n,curve=0.45)
    x=(low+tongue)*e*flicker+whoomp*e*0.30; crack=grains(n,55,seed=5,amp=(0.05,0.30))*e; x+=lp24(crack,6500)
    return lp24(x,7500),0.05
def fire_loop():
    n=int(round(2.0*SR)); t=t_axis(2.0)
    body=lp24(biquad(noise(n,21),"bp",560,1.0),3200)*0.45; rumble=lp24(brown(n,22),240,0.7)*1.2
    breath=0.7+0.3*np.sin(2*np.pi*0.5*t)*np.sin(2*np.pi*1.3*t+1)
    e=np.ones(n); e[:int(round(0.2*SR))]=np.linspace(0,1,int(round(0.2*SR)))
    x=(body+rumble)*breath*e; x+=lp24(grains(n,55,seed=6,amp=(0.03,0.16)),6000)*e
    return loopify(lp24(x,7000),280),0.05
def ice_cast():
    n=int(round(1.2*SR)); t=t_axis(1.2)
    air=sweep(noise(n,31),"bp",1800,5200,q=1.4,curve=0.4)*0.55; air=lp24(air,9000)
    e=env_ad(n,0.05,0.9,curve=0.9,sustain=0.03); shimmer=np.zeros(n)
    for f,d,a in ((2637,0.02,0.30),(3136,0.05,0.22),(3951,0.08,0.18),(4699,0.11,0.14),(5274,0.14,0.10)):
        s=int(d*SR); env=np.exp(-np.linspace(0,13,n-s)); shimmer[s:]+=a*np.sin(2*np.pi*f*t[:n-s])*env
    sub,_=sine_sweep(220,90,n,0.7); x=air*e+shimmer*e*0.9+sub*e*0.22
    x+=grains(n,26,seed=32,lo=0.05,hi=0.8,amp=(0.04,0.16))*e
    return x,0.18
def water_cast():
    n=int(round(1.25*SR)); splash=sweep(noise(n,41),"bp",3600,700,q=0.7,curve=1.6)*0.8
    body=lp24(sweep(noise(n,43),"bp",900,280,q=0.9,curve=1.2),2200)*0.55
    e=env_ad(n,0.008,0.9,curve=1.5,sustain=0.02); x=splash*e+body*env_ad(n,0.02,1.2,curve=0.8)*0.6
    r=np.random.default_rng(42)
    for _ in range(16):
        pos=int(r.uniform(0.05,0.9)*(n-2000)); f=r.uniform(600,1400); dur=int(r.uniform(0.012,0.05)*SR); tt=np.arange(dur)/SR
        drop=np.sin(2*np.pi*(f*np.exp(-tt*8))*tt)*np.exp(-np.linspace(0,12,dur)); x[pos:pos+dur]+=drop*r.uniform(0.08,0.22)
    return x,0.15
def bubble_cast():
    n=int(round(1.35*SR)); whoosh=sweep(noise(n,51),"lp",900,350,q=0.8,curve=1.2)*0.25
    e=env_ad(n,0.06,1.1,curve=1.2,sustain=0.05); x=whoosh*e; r=np.random.default_rng(52)
    for _ in range(26):
        pos=int(r.uniform(0.02,0.92)*(n-6000)); f0=r.uniform(180,420); f1=f0*r.uniform(1.6,3.2); dur=int(r.uniform(0.03,0.09)*SR); tt=np.arange(dur)/SR
        fr=f0*(f1/f0)**(tt/tt[-1]); b=np.sin(2*np.pi*np.cumsum(fr)/SR)*np.exp(-np.linspace(0,7,dur)); b*=np.minimum(1,np.linspace(0,20,dur)); x[pos:pos+dur]+=b*r.uniform(0.10,0.34)
    return x,0.20
def wind_cast():
    n=int(round(1.8*SR)); body=lp24(sweep(noise(n,71),"bp",380,1500,q=2.2,curve=0.5),4500)*0.75
    body2=lp24(biquad(noise(n,72),"bp",240,1.4),2000)*0.45; e=env_ad(n,0.18,1.5,curve=1.1,sustain=0.08)
    mod=0.65+0.35*np.sin(2*np.pi*2.3*t_axis(1.8)+np.sin(2*np.pi*0.8*t_axis(1.8)))
    return (body+body2)*e*mod,0.12
def wind_loop():
    n=int(round(2.4*SR)); t=t_axis(2.4); a=biquad(noise(n,73),"bp",520,1.6)*0.5; b=biquad(noise(n,74),"bp",1300,2.4)*0.25
    mod=0.6+0.4*np.sin(2*np.pi*0.42*t)*np.sin(2*np.pi*0.17*t+2); x=(a+b)*mod; x[:int(round(0.3*SR))]*=np.linspace(0,1,int(round(0.3*SR)))
    return loopify(x,300),0.10
def petals_cast():
    n=int(round(1.5*SR)); air=sweep(noise(n,81),"hp",2200,4800,q=0.7,curve=0.3)*0.18; e=env_ad(n,0.15,1.3,curve=1.2,sustain=0.05); x=air*e
    for f,d,a in [(1568,0.00,0.22),(2093,0.09,0.18),(1760,0.18,0.16),(2637,0.27,0.13),(1397,0.36,0.11)]:
        s=int(d*SR); dur=n-s; tt=np.arange(dur)/SR; mod=2.2*np.sin(2*np.pi*f*3.01*tt)*np.exp(-tt*6); bell=np.sin(2*np.pi*f*tt+mod)*np.exp(-tt*3.2); x[s:]+=bell*a
    x+=grains(n,18,seed=82,lo=0.05,hi=0.9,amp=(0.01,0.05))
    return x,0.30
def dragon_roar():
    n=int(round(2.1*SR)); t=t_axis(2.1); bend=1.0+0.12*np.exp(-t*8)-0.35*(t/t[-1])**0.8
    f0=88*bend*(1+0.012*np.sin(2*np.pi*5.5*t)); saw=osc_saw(f0,n,harmonics=14); growl=lp24(biquad(noise(n,111),"bp",220,1.2),1200)*0.45
    raw=saw*1.0+growl; sub=np.sin(2*np.pi*np.cumsum(f0*0.5)/SR)*0.55; f1=biquad(raw,"peak",380,3.0,12); f2=biquad(raw,"peak",900,3.4,9); f3=biquad(raw,"peak",2400,4.0,5)
    chest=np.tanh((raw*0.45+f1*0.9+f2*0.6+f3*0.35+sub)*1.7); e=env_asr(n,0.16,0.6,1.0)*(0.82+0.18*np.sin(2*np.pi*6.5*t)); x=lp24(chest,5200)*e
    x+=lp24(grains(n,18,seed=112,lo=0.1,hi=0.85,amp=(0.02,0.08)),5000)*e
    return x,0.22
def trex_roar():
    n=int(round(1.85*SR)); t=t_axis(1.85); bend=1.0+0.18*np.exp(-t*10)-0.4*(t/t[-1])**0.9
    f0=132*bend*(1+0.018*np.sin(2*np.pi*8.5*t)); saw=osc_saw(f0,n,harmonics=16); growl=lp24(biquad(noise(n,121),"bp",340,1.1),1600)*0.7
    raw=saw*0.9+growl; sub=np.sin(2*np.pi*np.cumsum(f0*0.5)/SR)*0.4; f1=biquad(raw,"peak",620,2.6,12); f2=biquad(raw,"peak",1600,3.4,8)
    chest=np.tanh((raw*0.5+f1*0.9+f2*0.55+sub)*2.0); e=env_asr(n,0.09,0.55,1.0)*(0.78+0.22*np.sin(2*np.pi*10*t)); x=lp24(chest,6200)*e
    x+=lp24(grains(n,30,seed=122,lo=0.05,hi=0.9,amp=(0.03,0.11)),6000)*e
    return x,0.18
def ui_tap():
    n=int(round(0.09*SR)); base=click(n,141,tone=1200); x=base*np.exp(-np.linspace(0,6,n)); t=np.arange(n)/SR
    x+=0.25*np.sin(2*np.pi*660*t)*np.exp(-np.linspace(0,22,n))
    return x,0.0
def ui_switch_camera():
    n=int(round(0.28*SR)); w,_=sine_sweep(700,1400,n,0.8); x=w*np.exp(-np.linspace(0,5,n))*0.35
    x+=click(n,151,tone=3000)*np.exp(-np.linspace(0,8,n))*0.4
    return x,0.05
def shutter():
    n=int(round(0.26*SR)); x=np.zeros(n); c1=click(int(round(0.03*SR)),161,tone=4200)*0.9; c2=click(int(round(0.05*SR)),162,tone=2200)*0.7
    x[:len(c1)]+=c1; s=int(round(0.10*SR)); x[s:s+len(c2)]+=c2; x+=biquad(noise(n,163),"hp",5000,0.8)*np.exp(-np.linspace(0,20,n))*0.15
    return x,0.04
def record_start():
    n=int(round(0.22*SR)); w,_=sine_sweep(520,780,n,0.7); x=w*env_asr(n,0.01,0.08)*0.35; x[:len(click(300,171))]+=click(300,171)*0.4
    return x,0.3
def record_stop():
    n=int(round(0.22*SR)); w,_=sine_sweep(780,480,n,0.7); x=w*env_asr(n,0.01,0.08)*0.35; x[:len(click(300,172))]+=click(300,172)*0.4
    return x,0.3
SOUNDS={
"magic_wind_cast":(wind_cast,"0cde47444bbddaed32d94cfea8067e2e5445fd0731c9e80b43dab0d7f22ed384"),
"magic_bubble_cast":(bubble_cast,"0f3d5b42fd38eae85a1eaea3530531fe5089780ae0623a7d29cfcc99ba279605"),
"magic_fire_cast":(fire_cast,"51c144ee576cd63a7045f5586c180c6950bc89477c079bf2711e5a7a4667749f"),
"magic_ice_cast":(ice_cast,"80f41cdebf763ca98ce39d09dae58ff5201da73b3b1745dd43f5f0e8bc22c5fb"),
"magic_water_cast":(water_cast,"b101b06930d7f3bfce66b9a3eb98d68a6ae0232ccdb00ba22a03d4b74b272ffe"),
"magic_petals_cast":(petals_cast,"1cb851e8251a08cf69c948f12e5297970635bdb2c941f5a2e9f7b52ba7cd1144"),
"magic_fire_loop":(fire_loop,"2bddd608a79b299955e3252d42c03b324e20633e2b85053bd880a4d7291cfac1"),
"magic_wind_loop":(wind_loop,"8450312ed88dfe3c3d8713dc62059f72706fc3fc6368d0bbbf3e76cff7b0e9cf"),
"creature_dragon_roar":(dragon_roar,"d4c5669cec7c17c008a9f5c3d85521e0831b65b75144751be15779c5952f07e3"),
"creature_trex_roar":(trex_roar,"99ea996f13584ca438ade20fe45a74b3aef043fb917ac2821b5475eb3263190a"),
"ui_shutter":(shutter,"ff40cf0c4ebb2e35422901977ce42d2c1638df013e430d0e5a182d9e56367110"),
"rec_start":(record_start,"3f08bb4bf3a163fe02f706198bc1f02f1d7659145e746dd32eebe038539d5446"),
"rec_stop":(record_stop,"1f42a1dba5664069f351e21e11596ef7cce515c7748da39ba33078d95c1905f0"),
"ui_switch_camera":(ui_switch_camera,"f69300a27128b8d8b6d58a63ec2f7c5dba2c6ce0b6e916f6c8493fdc4ac0ce73"),
"ui_tap":(ui_tap,"6e78cee074da3059a2c755b4de465410ad4e2f823e4872c6c48cdb448b3ef530")}
def main():
    root=pathlib.Path(__file__).resolve().parents[1]
    ios=root/"ios/BlowMagic/audio"; android=root/"android/app/src/main/res/raw"
    ios.mkdir(parents=True,exist_ok=True); android.mkdir(parents=True,exist_ok=True)
    supplied=pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else None
    for name,(fn,expected) in SOUNDS.items():
        dest=ios/(name+".wav")
        if supplied: shutil.copyfile(supplied/dest.name,dest)
        else: save(dest,*fn())
        digest=hashlib.sha256(dest.read_bytes()).hexdigest()
        if digest!=expected: raise RuntimeError(f"{name}: PCM hash mismatch {digest}; use original supplied WAVs")
        with wave.open(str(dest),"rb") as f: assert f.getnchannels()==1 and f.getsampwidth()==2 and f.getframerate()==44100 and f.getnframes()>0
        shutil.copyfile(dest,android/dest.name); print("PASS",name,digest)
    print("15 kit sounds verified and prepared for both OS")
if __name__=="__main__": main()
