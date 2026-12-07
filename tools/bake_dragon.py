"""Bake the licensed glTF skin animation into native triangle frames. Original GLB retained."""
import json,struct,pathlib,numpy as np
from scipy.spatial.transform import Rotation,Slerp
root=pathlib.Path(__file__).resolve().parents[1]
b=(root/'assets/Dragon.glb').read_bytes();ln=struct.unpack_from('<I',b,12)[0];j=json.loads(b[20:20+ln]);data=b[28+ln:]
def acc(i):
 a=j['accessors'][i];v=j['bufferViews'][a['bufferView']];n={'SCALAR':1,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']];d=np.dtype({5126:'<f4',5123:'<u2',5121:'u1',5125:'<u4'}[a['componentType']]);return np.ndarray((a['count'],n),dtype=d,buffer=data,offset=v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',d.itemsize*n),d.itemsize)).copy()
parents={c:i for i,n in enumerate(j['nodes']) for c in n.get('children',[])}
anim=next(a for a in j['animations'] if a['name']=='Idle');duration=max(acc(s['input'])[-1,0] for s in anim['samplers'])
def globals_at(t):
 nodes=[{k:np.array(n.get(k,d),float) for k,d in [('translation',[0,0,0]),('rotation',[0,0,0,1]),('scale',[1,1,1])]} for n in j['nodes']]
 for c in anim['channels']:
  s=anim['samplers'][c['sampler']];times=acc(s['input']).ravel();values=acc(s['output']);path=c['target']['path'];tt=np.clip(t,times[0],times[-1]);nodes[c['target']['node']][path]=Slerp(times,Rotation.from_quat(values))([tt]).as_quat()[0] if path=='rotation' else np.array([np.interp(tt,times,values[:,k]) for k in range(values.shape[1])])
 cache={}
 def world(i):
  if i not in cache:
   n=nodes[i];m=np.eye(4);m[:3,:3]=Rotation.from_quat(n['rotation']).as_matrix()@np.diag(n['scale']);m[:3,3]=n['translation'];cache[i]=world(parents[i])@m if i in parents else m
  return cache[i]
 return [world(i) for i in range(len(nodes))]

def mesh(t):
 w=globals_at(t);parts=[]
 for node in j['nodes']:
  if 'mesh' not in node:continue
  skin=j['skins'][node['skin']];ib=acc(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
  mat=np.stack([w[n]@ib[k] for k,n in enumerate(skin['joints'])])
  for p in j['meshes'][node['mesh']]['primitives']:
   a=p['attributes'];v=acc(a['POSITION']);v=np.c_[v,np.ones(len(v))];weights=acc(a['WEIGHTS_0']);joints=acc(a['JOINTS_0']);out=np.zeros_like(v)
   for k in range(4):out+=np.einsum('nij,nj->ni',mat[joints[:,k]],v)*weights[:,k,None]
   rgb=j['materials'][p.get('material',0)]['pbrMetallicRoughness'].get('baseColorFactor',[1,1,1,1])[:3];rgb=[int(round((x**(1/2.2))*255)) for x in rgb];parts.append((out[:,:3],acc(p['indices']).ravel(),rgb[0]*65536+rgb[1]*256+rgb[2]))
 return parts
base=np.concatenate([v for v,_,_ in mesh(0)]);lo,hi=base.min(0),base.max(0);print('Dragon bounds',lo,hi);scale=2.3/(hi[2]-lo[2]);center=(lo+hi)/2
texts=[]
for t in np.linspace(0,duration,16,endpoint=False):
 lines=[]
 for v,idx,c in mesh(float(t)):
  v=((v-center)*scale)[:,[2,1,0]]
  for tri in idx.reshape(-1,3):lines.append(f'{c} 0 '+' '.join(f'{x:.4f}' for x in v[tri].ravel()))
 texts.append('\n'.join(lines))
for lang,path in [('swift',root/'ios/BlowMagic/BreathDetector.swift'),('kt',root/'android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt')]:
 s=path.read_text()
 if 'dragonFrames' in s:raise RuntimeError('Already baked')
 if lang=='swift':
  insert='    static let dragonFrames: [[Face]] = [\n'+',\n'.join('parse("\"\"\n'+t+'\n"\"\")' for t in texts)+'\n]\n'
  s=s.replace('static let dragon=parse(',insert+'static let dragon=parse(',1)
  s=s.replace('guard kind==2 else { return kind==1 ? dragon : [] }','guard kind==1 || kind==2 else { return [] }\n        let frames=kind==1 ? dragonFrames : trexFrames')
  a=s.index('    static func pose');b=s.index('    static func muzzle',a);block=s[a:b].replace('trexFrames.count','frames.count').replace('trexFrames[i]','frames[i]').replace('trexFrames[(i+1)','frames[(i+1)').replace('trexFrames[0]','frames[0]').replace('max(0,time)*6.4',f'max(0,time)*(kind==1 ? {16/float(duration)} : 6.4)');s=s[:a]+block+s[b:]
 else:
  chunks=[]
  for t in texts:
   ls=t.splitlines();chunks.append('parse(listOf('+','.join('"\"\"\n'+'\n'.join(ls[i:i+150])+'\n"\"\"' for i in range(0,len(ls),150))+').joinToString("\\n"))')
  s=s.replace('private val dragon by lazy',' private val dragonFrames by lazy { listOf('+','.join(chunks)+') }\n private val dragon by lazy',1)
  s=s.replace('if(kind!=2)return if(kind==1)dragon else emptyList()','if(kind !in 1..2)return emptyList()\n  val frames=if(kind==1)dragonFrames else trexFrames')
  a=s.index(' fun pose');b=s.index(' fun muzzle',a);block=s[a:b].replace('trexFrames.size','frames.size').replace('trexFrames[i]','frames[i]').replace('trexFrames[(i+1)','frames[(i+1)').replace('trexFrames[0]','frames[0]').replace('max(0.0,time)*6.4',f'max(0.0,time)*(if(kind==1){16/float(duration)} else 6.4)');s=s[:a]+block+s[b:]
 path.write_text(s)
(root/'assets/dragon-bake-report.json').write_text(json.dumps({'frames':16,'triangles':len(texts[0].splitlines()),'duration':float(duration),'skins':len(j['skins']),'textures':len(j.get('images',[]))},indent=2))
