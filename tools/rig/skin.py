"""Shared glTF skinning helpers for the rig pipeline (No.007)."""
import json,struct,pathlib,numpy as np
def load(path):
    b=open(path,'rb').read();ln=struct.unpack_from('<I',b,12)[0];j=json.loads(b[20:20+ln]);data=b[28+ln:]
    def acc(i):
        a=j['accessors'][i];v=j['bufferViews'][a['bufferView']];n={'SCALAR':1,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
        d=np.dtype({5126:'<f4',5123:'<u2',5121:'u1',5125:'<u4'}[a['componentType']])
        return np.ndarray((a['count'],n),dtype=d,buffer=data,offset=v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',d.itemsize*n),d.itemsize)).copy()
    return j,acc

def quat_mat(q):
    x,y,z,w=q
    return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])

class Rig:
    """Rest (bind) globals + skinned positions; optional per-joint extra rotation about a pivot."""
    def __init__(self,path,anim_name=None):
        self.j,self.acc=load(path);j=self.j
        self.parents={c:i for i,n in enumerate(j['nodes']) for c in n.get('children',[])}
        self.names=[n.get('name','') for n in j['nodes']]
        anims=j.get('animations',[])
        self.anim=None
        if anims:
            self.anim=next((a for a in anims if anim_name and anim_name in a['name']),anims[-1])
            self.duration=max(self.acc(s['input'])[-1,0] for s in self.anim['samplers'])
        else: self.duration=1.0
        self.rest=self.globals_at(0.0)
    def globals_at(self,t,extra=None):
        j=self.j
        nodes=[{k:np.array(n.get(k,d),float) for k,d in [('translation',[0,0,0]),('rotation',[0,0,0,1]),('scale',[1,1,1])]} for n in j['nodes']]
        if self.anim:
            for c in self.anim['channels']:
                s=self.anim['samplers'][c['sampler']];times=self.acc(s['input']).ravel();vals=self.acc(s['output'])
                path=c['target']['path'];tt=np.clip(t,times[0],times[-1])
                if path=='rotation':
                    nodes[c['target']['node']][path]=self.slerp(times,vals,tt)
                else: nodes[c['target']['node']][path]=np.array([np.interp(tt,times,vals[:,k]) for k in range(vals.shape[1])])
        if extra:  # {node_index: (axis, angle, pivot)}
            for i,(axis,angle,pivot) in extra.items():
                R=np.eye(4);R[:3,:3]=rot_axis(axis,angle);R[:3,3]=pivot-np.array(R[:3,:3])@pivot
                n=nodes[i];M=np.eye(4);M[:3,:3]=quat_mat(n['rotation'])@np.diag(n['scale']);M[:3,3]=n['translation']
                nodes[i]={'translation':np.zeros(3),'rotation':np.array([0,0,0,1]),'scale':np.ones(3)}
                nodes[i]['_extra']=R@M
        cache={}
        def world(i):
            if i not in cache:
                n=nodes[i]
                if '_extra' in n: cache[i]=world(self.parents[i])@n['_extra'] if i in self.parents else n['_extra']
                else:
                    m=np.eye(4);m[:3,:3]=quat_mat(n['rotation'])@np.diag(n['scale']);m[:3,3]=n['translation']
                    cache[i]=world(self.parents[i])@m if i in self.parents else m
            return cache[i]
        return [world(i) for i in range(len(nodes))]
    @staticmethod
    def slerp(times,vals,tt):
        i=np.searchsorted(times,tt,side='right')-1;i=max(0,min(len(times)-2,i));t0,t1=times[i],times[i+1]
        f=0 if t1==t0 else (tt-t0)/(t1-t0);a,b=vals[i],vals[i+1]
        dot=float(np.dot(a,b))
        if dot<0: b=-b;dot=-dot
        if dot>0.9995: q=a+f*(b-a)
        else:
            th=np.arccos(np.clip(dot,-1,1));q=(np.sin((1-f)*th)*a+np.sin(f*th)*b)/np.sin(th)
        return q/np.linalg.norm(q)
    def skinned(self,extra=None,t=0.0):
        """Returns list of (verts[n,3], indices, color, material_name) in mesh-local world space."""
        j=self.j;w=self.globals_at(t,extra);out=[]
        for node in j['nodes']:
            if 'mesh' not in node: continue
            skin=j['skins'][node['skin']];ib=self.acc(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
            mat=np.stack([w[n]@ib[k] for k,n in enumerate(skin['joints'])])
            for p in j['meshes'][node['mesh']]['primitives']:
                a=p['attributes'];v=self.acc(a['POSITION']);v4=np.c_[v,np.ones(len(v))]
                wt=self.acc(a['WEIGHTS_0']);jt=self.acc(a['JOINTS_0']);res=np.zeros_like(v4)
                for k in range(4): res+=np.einsum('nij,nj->ni',mat[jt[:,k]],v4)*wt[:,k,None]
                m=j['materials'][p.get('material',0)];rgb=m['pbrMetallicRoughness'].get('baseColorFactor',[1,1,1,1])[:3]
                rgb=[int(round((x**(1/2.2))*255)) for x in rgb]
                out.append((res[:,:3],self.acc(p['indices']).ravel(),rgb[0]*65536+rgb[1]*256+rgb[2],m.get('name')))
        return out

def rot_axis(axis,angle):
    x,y,z=axis;a=np.radians(angle)
    R=np.eye(3);c,s=np.cos(a),np.sin(a);C=1-c
    R[0]=[c+x*x*C,x*y*C-z*s,x*z*C+y*s];R[1]=[y*x*C+z*s,c+y*y*C,y*z*C-x*s];R[2]=[z*x*C-y*s,z*y*C+x*s,c+z*z*C]
    return R
