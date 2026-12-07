"""Bake the licensed glTF skin animation into native triangle frames. Original GLB retained."""
import json,struct,pathlib,numpy as np
from scipy.spatial.transform import Rotation,Slerp
root=pathlib.Path(__file__).resolve().parents[1]
b=(root/'assets/Trex.glb').read_bytes();ln=struct.unpack_from('<I',b,12)[0];j=json.loads(b[20:20+ln]);data=b[28+ln:]
def acc(i):
 a=j['accessors'][i];v=j['bufferViews'][a['bufferView']];n={'SCALAR':1,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']];d=np.dtype({5126:'<f4',5123:'<u2',5121:'u1',5125:'<u4'}[a['componentType']]);return np.ndarray((a['count'],n),dtype=d,buffer=data,offset=v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',d.itemsize*n),d.itemsize)).copy()
parents={c:i for i,n in enumerate(j['nodes']) for c in n.get('children',[])}
anim=next(a for a in j['animations'] if 'Idle' in a['name']);duration=max(acc(s['input'])[-1,0] for s in anim['samplers'])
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
skin=j['skins'][0];ib=acc(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
def mesh(t):
 w=globals_at(t);mat=np.stack([w[n]@ib[k] for k,n in enumerate(skin['joints'])]);parts=[]
 for p in j['meshes'][0]['primitives']:
  a=p['attributes'];v=acc(a['POSITION']);v=np.c_[v,np.ones(len(v))];weights=acc(a['WEIGHTS_0']);joints=acc(a['JOINTS_0']);out=np.zeros_like(v)
  for k in range(4):out+=np.einsum('nij,nj->ni',mat[joints[:,k]],v)*weights[:,k,None]
  rgb=j['materials'][p['material']]['pbrMetallicRoughness']['baseColorFactor'][:3];rgb=[int(round((x**(1/2.2))*255)) for x in rgb];color=rgb[0]*65536+rgb[1]*256+rgb[2];parts.append((out[:,:3],acc(p['indices']).ravel(),color))
 return parts
base=np.concatenate([x[0] for x in mesh(0)]);print('bounds',base.min(0),base.max(0))
np.savez(root/'assets/trex-base.npz',vertices=base)
frames=[mesh(float(t)) for t in np.linspace(0,duration,16,endpoint=False)]
# glTF forward +Z -> native +X. Native local origin at body centre.
lo,hi=base.min(0),base.max(0);scale=2.3/(hi[2]-lo[2]);center=(lo+hi)/2
texts=[]
for frame in frames:
 lines=[]
 for v,indices,color in frame:
  v=(v-center)*scale;v=v[:,[2,1,0]]
  for tri in indices.reshape(-1,3):
   c=v[tri].mean(0);part=1 if c[0]>.65 and c[1]<.34 and c[1]>.16 else 0
   lines.append(f'{color} {part} '+' '.join(f'{x:.4f}' for x in v[tri].ravel()))
 texts.append('\n'.join(lines))
for language,path in [('swift',root/'ios/BlowMagic/BreathDetector.swift'),('kotlin',root/'android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt')]:
 s=path.read_text()
 if 'trexFrames' in s: raise RuntimeError('Run against clean No002 sources to avoid duplicate baking')
 if language=='swift':
  s=s.replace('let source=kind==1 ? dragon : dinosaur','let source=kind==1 ? dragon : trexFrames[Int(time * 8) % trexFrames.count]')
  insert='\n    static let trexFrames: [[Face]] = [\n'+',\n'.join('parse("""\n'+t+'\n""")' for t in texts)+'\n]\n'
  s=s.replace('    static let dragon=parse(',insert+'    static let dragon=parse(',1)
 else:
  s=s.replace('(if(kind==1)dragon else dinosaur)', '(if(kind==1)dragon else trexFrames[(time * 8).toInt() % trexFrames.size])')
  chunks=[]
  for t in texts:
   lines=t.splitlines();chunks.append('parse(listOf('+','.join('"""\n'+'\n'.join(lines[i:i+150])+'\n"""' for i in range(0,len(lines),150))+').joinToString("\\n"))')
  s=s.replace(' private val dragon by lazy', ' private val trexFrames by lazy { listOf('+','.join(chunks)+') }\n private val dragon by lazy',1)
 path.write_text(s)
(root/'assets/bake-report.json').write_text(json.dumps({'frames':16,'fps':8,'triangles':len(texts[0].splitlines()),'duration':float(duration),'method':'offline glTF skinning, runtime triangle rendering','textures':0},indent=2))
