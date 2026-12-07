"""Offline conservative head relaxation; no added vertices or runtime work.
Run once on the No.019 frame assets. Keep jaw, eye, material and part seams fixed.
"""
from pathlib import Path
from collections import defaultdict
import numpy as np
root=Path(__file__).resolve().parents[1]
for name in ('Dragon','Trex'):
 p=root/f'assets/{name}-frames.txt'; old=p.read_text(); blocks=[]
 for block in old.split('\n===\n'):
  rows=[l.split() for l in block.strip().splitlines()]; owners=defaultdict(set); adj=defaultdict(set)
  for row in rows:
   points=[tuple(map(float,row[i:i+3])) for i in (3,6,9)]
   for v in points:
    owners[v].add(tuple(row[:3]));adj[v].update(x for x in points if x!=v)
  moved={}
  for v,groups in owners.items():
   # Seam vertices and mouth anchors are protected, including all jaw weights.
   if len(groups)!=1:continue
   color,part,jaw=next(iter(groups))
   if part!='1' or jaw!='0' or v[0]>.98:continue
   if len(adj[v])<3:continue
   delta=(np.mean(list(adj[v]),axis=0)-v)*.16
   length=np.linalg.norm(delta)
   if length>.008:delta*=.008/length
   moved[v]=tuple(np.array(v)+delta)
  for row in rows:
   for i in (3,6,9):
    v=tuple(map(float,row[i:i+3]))
    if v in moved:row[i:i+3]=[f'{n:.4f}' for n in moved[v]]
  blocks.append('\n'.join(' '.join(r) for r in rows))
 new='\n===\n'.join(blocks)
 # Replace only exact numeric lines, leaving rig/runtime code intact.
 mapping={a:b for a,b in zip(old.splitlines(),new.splitlines()) if a!=b and a!='==='}
 for source in (root/'ios/BlowMagic/BreathDetector.swift',root/'android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt'):
  lines=source.read_text().splitlines();source.write_text('\n'.join(mapping.get(l,l) for l in lines)+'\n')
 p.write_text(new)
 print(name,'frames',len(blocks),'faces/frame',len(rows),'changed numeric lines',len(mapping))
