precision mediump float;
varying vec4 color;
varying vec3 fx;
void main(){
 vec2 p=gl_PointCoord*2.0-1.0;
 float r=length(p), a=atan(p.y,p.x), e=fx.x, t=fx.y+fx.z;
 float alpha=0.0;
 vec3 rgb=color.rgb;
 if(e<0.5){
   float w=p.y-0.21*sin(p.x*5.0+t);
   alpha=(exp(-24.0*abs(w))+0.4*exp(-30.0*abs(w-0.23)))*exp(-2.8*p.x*p.x);
 }else if(e<1.5){
   float rim=exp(-130.0*abs(r-0.82)*abs(r-0.82));
   float glint=exp(-22.0*length(p-vec2(-0.30,-0.45)));
   rgb=mix(0.5+0.5*cos(vec3(0.0,2.1,4.2)+a*2.0+t),vec3(1.0),clamp(glint*3.0,0.0,1.0));
   alpha=rim*0.72+glint+0.05*(1.0-smoothstep(0.6,0.83,r));
 }else if(e<2.5){
   float y=clamp((p.y+1.0)*0.5,0.0,1.0);
   float x=p.x+0.14*sin(p.y*10.0+t)+0.06*sin(p.y*23.0-t);
   float q=length(vec2(x/(0.16+0.52*y),(p.y+0.06)*1.05));
   float core=1.0-smoothstep(0.05,0.95,q);
   float streak=pow(max(0.0,cos(x*18.0+p.y*9.0+t)),7.0)*core;
   rgb=mix(vec3(1.0,0.12,0.015),vec3(1.0,0.96,0.68),clamp(core*core+streak*0.3,0.0,1.0));
   alpha=core*0.95;
 }else if(e<3.5){
   float ray=pow(abs(cos(a*3.0+t*0.08)),40.0);
   float branch=exp(-90.0*abs(r-0.54)*abs(r-0.54))*pow(abs(cos(a*6.0)),10.0);
   rgb=mix(vec3(0.12,0.55,0.95),vec3(0.96,1.0,1.0),ray);
   alpha=(ray+branch*0.60)*(1.0-smoothstep(0.75,0.97,r));
 }else if(e<4.5){
   float d=length(vec2(p.x/max(0.15,0.58*(p.y+0.95)),p.y));
   float edge=exp(-45.0*abs(d-0.83)*abs(d-0.83));
   float hi=exp(-25.0*length(p-vec2(-0.18,0.1)));
   rgb=mix(vec3(0.03,0.40,0.90),vec3(0.93,1.0,1.0),clamp(edge+hi*3.0,0.0,1.0));
   alpha=(0.28+edge*0.5+hi)*(1.0-smoothstep(0.82,1.0,d));
 }else{
   float x=p.x*cos(t)-p.y*sin(t), y=p.x*sin(t)+p.y*cos(t);
   float d=length(vec2(x/(0.35+0.12*abs(cos(t))),y/0.86));
   float vein=exp(-40.0*abs(x+0.06*y*y));
   rgb=mix(vec3(1.0,0.22,0.48),vec3(1.0,0.93,0.96),clamp(0.4-0.35*y+vein*0.25,0.0,1.0));
   alpha=1.0-smoothstep(0.80,1.0,d);
 }
 alpha=clamp(alpha*color.a*(1.0-smoothstep(0.90,1.0,max(abs(p.x),abs(p.y)))),0.0,1.0);
 gl_FragColor=vec4(clamp(rgb,0.0,1.0),alpha);
}
