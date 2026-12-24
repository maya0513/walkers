"""Derive fixed support timing from the delivered poses and their captured root travel."""
from pathlib import Path
import json,math
R=Path(__file__).resolve().parents[1]
P=R/'addons/godot_100style/assets/motion_data.json'
def smooth(a,b,x):
 t=max(0.,min(1.,(x-a)/(b-a)));return t*t*(3-2*t)
def main():
 data=json.loads(P.read_text())
 for name,clip in data['clips'].items():
  rows=clip['samples'];n=len(rows)-1;dt=clip['length']/n;contact={}
  for side in ('Left','Right'):
   low=min(s[side]['height'] for s in rows);weights=[]
   for i,row in enumerate(rows):
    weight=1-smooth(.005,.04,row[side]['height']-low)
    if name!='Idle':
     a=max(i-1,0);b=min(i+1,n);duration=max(dt,(b-a)*dt)
     speed=min(math.hypot(rows[b][side][m][0]-rows[a][side][m][0],rows[b][side][m][2]-rows[a][side][m][2])/duration for m in ('world_heel','world_toe'))
     weight*=1-smooth(.12,.50,speed)
    weights.append(round(weight,6))
   contact[side]=weights
  if clip['loop']:
   if name=='Idle':contact={s:[1.]*(n+1) for s in ('Left','Right')}
   else:
    half=n//2
    left=[round((contact['Left'][i]+contact['Right'][(i+half)%n])/2,6) for i in range(n)]
    contact={'Left':left+[left[0]],'Right':[left[(i+half)%n] for i in range(n)]+[left[half]]}
  if not clip['loop']:
   for side in ('Left','Right'):
    if name.startswith(('Start','Turn')):
     for i in range(9):
      t=i/8;t=t*t*(3-2*t);contact[side][i]=round((1-t)+contact[side][i]*t,6)
    if name.startswith('Stop'):
     for i in range(9):
      t=i/8;t=t*t*(3-2*t);contact[side][-1-i]=round((1-t)+contact[side][-1-i]*t,6)
  clip['contacts']=contact;clip['contact_windows_s']={}
  for side,weights in contact.items():
   segments=[];start=None
   for i,w in enumerate(weights+[0]):
    if w>=.5 and start is None:start=i
    if w<.5 and start is not None:
     segments.append([round(start*dt,5),round(min(i,n)*dt,5)]);start=None
   clip['contact_windows_s'][side]=segments
  print('CONTACTS',name,{s:sum(w>=.85 for w in c) for s,c in contact.items()})
 # Turns finish in the following foot's walking swing, not a two-foot Idle.
 # Use the exact same gait phase for pose, contact curves and native TimeSeek.
 for name,clip in data['clips'].items():
  if not name.startswith('Turn'):continue
  gait=data['clips']['Walk'];index=round(clip['exit_walk_phase']*(len(gait['samples'])-1))
  for side in ('Left','Right'):
   end=gait['contacts'][side][index]
   for i in range(9):
    t=i/8;t=t*t*(3-2*t);clip['contacts'][side][-1-i]=round(end*(1-t)+clip['contacts'][side][-1-i]*t,6)
   segments=[];start=None;dt=clip['length']/(len(clip['samples'])-1)
   for i,w in enumerate(clip['contacts'][side]+[0]):
    if w>=.5 and start is None:start=i
    if w<.5 and start is not None:
     segments.append([round(start*dt,5),round(min(i,len(clip['samples'])-1)*dt,5)]);start=None
   clip['contact_windows_s'][side]=segments
 for name,clip in data['clips'].items():
  if name.endswith('L') and name[:-1]+'R' in data['clips']:
   right=data['clips'][name[:-1]+'R']
   right['contacts']={'Left':clip['contacts']['Right'][:],'Right':clip['contacts']['Left'][:]}
   right['contact_windows_s']={'Left':clip['contact_windows_s']['Right'],'Right':clip['contact_windows_s']['Left']}
 data['contact_threshold']=0.5
 data['contact_method']='Baked sole height and captured world heel/toe speed; fixed 0.5 support threshold including transitions; loop right side shifted half a cycle. Geometric annotation, not measured ground-reaction force.'
 P.write_text(json.dumps(data,indent=2)+'\n')
if __name__=='__main__':main()
