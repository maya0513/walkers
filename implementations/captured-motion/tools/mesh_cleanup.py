"""Remove tiny unmatched midline weights left by a four-influence limit."""
def clean_midline(mesh):
 import bpy
 count=0
 def opposite(name):
  if name.startswith('Left'):return 'Right'+name[4:]
  if name.startswith('Right'):return 'Left'+name[5:]
  if name.endswith('_l'):return name[:-2]+'_r'
  if name.endswith('_r'):return name[:-2]+'_l'
  return name
 for v in mesh.data.vertices:
  if abs(v.co.x)>1e-6:continue
  weights={mesh.vertex_groups[g.group].name:g.weight for g in v.groups if g.weight>1e-7}
  for name in weights:
   other=opposite(name)
   if name!=other and other not in weights:
    # Limit Total may retain just one member of a small equal-weight pair.
    assert weights[name]<.05,(v.index,name,weights[name])
    mesh.vertex_groups[name].remove([v.index]);count+=1
 bpy.context.view_layer.objects.active=mesh
 bpy.ops.object.select_all(action='DESELECT');mesh.select_set(True)
 bpy.ops.object.vertex_group_normalize_all(lock_active=False)
 print('MIDLINE_WEIGHT_CLEANUP',count,flush=True)
 return count
