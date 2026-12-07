from pathlib import Path
import numpy as np
import matplotlib;matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import PolyCollection
root=Path(__file__).resolve().parents[1]
s=(root/'ios/BlowMagic/BreathDetector.swift').read_text()
for name,marker in [('dragon','dragonFrames'),('trex','trexFrames')]:
 text=s.split('static let '+marker+':')[1].split('parse("""\n')[1].split('""")')[0];faces=[]
 for line in text.splitlines():
  n=list(map(float,line.split()));color=int(n[0]);v=np.array(n[2:]).reshape(3,3);x=v[:,0]*np.cos(.24)+v[:,2]*np.sin(.24);z=-v[:,0]*np.sin(.24)+v[:,2]*np.cos(.24);f=4/(4-z);p=np.array([x*f,-v[:,1]*f,z]).T;normal=np.cross(p[1]-p[0],p[2]-p[0]);shade=.58+.42*abs(normal@np.array([.3,-.6,.74])/max(.00001,np.linalg.norm(normal)));rgb=np.array([(color>>16)&255,(color>>8)&255,color&255])/255*shade;faces.append((z.mean(),p[:,:2],rgb))
 faces.sort(key=lambda f:f[0]);fig,ax=plt.subplots(figsize=(8,6),facecolor='#142435');ax.set_facecolor('#142435');ax.add_collection(PolyCollection([f[1] for f in faces],facecolors=[f[2] for f in faces],edgecolors='none'));ax.set_xlim(-1.7,1.7);ax.set_ylim(1.5,-1.5);ax.set_aspect('equal');ax.axis('off');fig.savefig(root/(name+'-no005-render.png'),dpi=140,bbox_inches='tight');plt.close()
