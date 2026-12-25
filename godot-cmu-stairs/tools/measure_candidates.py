#!/usr/bin/env python3
"""BVH候補の階段形状を測る。自作パーサとFKのみで、上流コードは実行しない。

接地は足部中点の速度が0.15m/s未満の区間とし、0.1秒未満は捨てる。
長さの換算は公式FAQの係数0.056444（ASF/AMC単位からメートル）を使う。
先頭のTポーズフレームは除外する。
"""
import math,sys,json,statistics
SCALE=0.056444
def mat_mul(a,b):
 return [[sum(a[i][k]*b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def rot(axis,deg):
 r=math.radians(deg);c=math.cos(r);s=math.sin(r)
 if axis=='X': return [[1,0,0],[0,c,-s],[0,s,c]]
 if axis=='Y': return [[c,0,s],[0,1,0],[-s,0,c]]
 return [[c,-s,0],[s,c,0],[0,0,1]]
def apply(m,v): return [sum(m[i][k]*v[k] for k in range(3)) for i in range(3)]
class Joint:
 def __init__(s,name,parent):
  s.name=name;s.parent=parent;s.children=[];s.offset=[0,0,0];s.channels=[];s.chan_idx=[]
def parse(path):
 toks=open(path).read().replace('{',' { ').replace('}',' } ').split()
 i=0;joints=[];root=None;frames=[];ft=None
 def nxt():
  nonlocal i; t=toks[i];i+=1;return t
 assert nxt()=='HIERARCHY'
 stack=[]
 while i<len(toks):
  t=nxt()
  if t in ('ROOT','JOINT'):
   name=nxt(); parent=stack[-1] if stack else None
   j=Joint(name,parent); joints.append(j)
   if parent: parent.children.append(j)
   else: root=j
   assert nxt()=='{'; stack.append(j)
  elif t=='End':
   assert nxt()=='Site'; assert nxt()=='{'
   j=Joint(stack[-1].name+'End',stack[-1]); stack[-1].children.append(j); joints.append(j); stack.append(j)
  elif t=='OFFSET':
   stack[-1].offset=[float(nxt()) for _ in range(3)]
  elif t=='CHANNELS':
   n=int(nxt()); stack[-1].channels=[nxt() for _ in range(n)]
  elif t=='}':
   stack.pop()
  elif t=='MOTION':
   break
 # assign channel indices in joint order encountered (BVH order)
 idx=0
 for j in joints:
  j.chan_idx=list(range(idx,idx+len(j.channels))); idx+=len(j.channels)
 assert nxt()=='Frames:'; nf=int(nxt()); assert nxt()=='Frame'; assert nxt()=='Time:'; ft=float(nxt())
 vals=[float(x) for x in toks[i:]]
 for f in range(nf):
  frames.append(vals[f*idx:(f+1)*idx])
 return root,joints,frames,ft
def fk(root,frame):
 pos={}
 def rec(j,ppos,pmat):
  vals={ch:frame[k] for ch,k in zip(j.channels,j.chan_idx)}
  off=apply(pmat,j.offset)
  p=[ppos[d]+off[d] for d in range(3)]
  if 'Xposition' in vals:
   p=[vals['Xposition'],vals['Yposition'],vals['Zposition']]
  m=pmat
  for ch in j.channels:
   if ch.endswith('rotation'):
    m=mat_mul(m,rot(ch[0],vals[ch]))
  pos[j.name]=([x*SCALE for x in p],m)
  for c in j.children: rec(c,p,m)
 rec(root,[0,0,0],[[1,0,0],[0,1,0],[0,0,1]])
 return pos
def analyze(path):
 root,joints,frames,ft=parse(path)
 frames=frames[1:]  # T pose
 tracks={n:[] for n in ['Hips','LeftFoot','RightFoot','LeftToeBase','RightToeBase','LeftToeBaseEnd','RightToeBaseEnd','Head']}
 for fr in frames:
  p=fk(root,fr)
  for n in tracks: tracks[n].append(p[n][0])
 out={'file':path.split('/')[-1],'frames':len(frames),'duration_s':round(len(frames)*ft,3)}
 for n in ['Hips']:
  a=tracks[n]; out[n]={'start':[round(x,3) for x in a[0]],'end':[round(x,3) for x in a[-1]],
   'delta':[round(a[-1][d]-a[0][d],3) for d in range(3)],
   'y_min':round(min(x[1] for x in a),3),'y_max':round(max(x[1] for x in a),3)}
 # contacts: toe+foot midpoint low speed
 contacts={}
 for side in ['Left','Right']:
  pts=[[(tracks[side+'Foot'][i][d]+tracks[side+'ToeBase'][i][d])/2 for d in range(3)] for i in range(len(frames))]
  speeds=[0]+[math.dist(pts[i],pts[i-1])/ft for i in range(1,len(pts))]
  # contact if speed<0.15 m/s
  segs=[];start=None
  for i,s in enumerate(speeds+[999]):
   if s<0.15 and start is None: start=i
   if s>=0.15 and start is not None:
    if i-start>=12: # >=0.1s
     seg=pts[start:i]
     segs.append({'t0':round(start*ft,2),'t1':round(i*ft,2),
       'pos':[round(statistics.median(x[d] for x in seg),3) for d in range(3)],
       'drift_m':round(math.dist(seg[0],seg[-1]),3),
       'y_range':round(max(x[1] for x in seg)-min(x[1] for x in seg),3)})
    start=None
  contacts[side]=segs
 out['contacts']=contacts
 return out


def summarize(d):
    seq=[]
    for side,segs in d['contacts'].items():
        merged=[]
        for s in segs:
            if merged and s['t0']-merged[-1]['t1']<0.2 and abs(s['pos'][1]-merged[-1]['pos'][1])<0.03 and abs(s['pos'][2]-merged[-1]['pos'][2])<0.05 and abs(s['pos'][0]-merged[-1]['pos'][0])<0.05:
                merged[-1]['t1']=s['t1']; merged[-1]['drift_m']=max(merged[-1]['drift_m'],s['drift_m'])
            else:
                merged.append(dict(s))
        for s in merged:
            seq.append((s['t0'],side,s))
    seq.sort()
    flat=statistics.median([s['pos'][1] for _,_,s in seq[:4]])
    levels=[]
    for t,side,s in seq:
        y=s['pos'][1]
        if y>flat+0.05 and all(abs(y-l['y'])>0.05 for l in levels):
            levels.append({'side':side,'t':t,'y':y,'pos':s['pos'],'drift_m':s['drift_m']})
    risers=[];prev_y=flat
    for l in levels:
        risers.append(round(l['y']-prev_y,3));prev_y=l['y']
    axis=2 if d['file'].startswith('83_') else 0
    treads=[round(abs(b['pos'][axis]-a['pos'][axis]),3) for a,b in zip(levels,levels[1:])]
    return {'file':d['file'],'duration_s':d['duration_s'],'hips_delta':d['Hips']['delta'],
        'flat_foot_y':round(flat,3),'ascending_levels':levels,'risers_m':risers,
        'treads_m':treads,'max_contact_drift_m':max(s['drift_m'] for _,_,s in seq)}

if __name__=='__main__':
    print(json.dumps([summarize(analyze(p)) for p in sys.argv[1:]],indent=2,ensure_ascii=False))
