from pathlib import Path
import xml.etree.ElementTree as E, json, re, base64, math
R=Path(__file__).resolve().parent
m=json.loads((R/'manifest.json').read_text()); defaults=m['style']['defaultColors']
files=[p for p in R.rglob('*.svg') if 'source-inputs' not in p.parts]; source=list((R/'source-inputs').rglob('*.svg'))
assert len(files)==573 and len(source)==229
for f in files+source:
 r=E.parse(f).getroot(); ids=[n.get('id') for n in r.iter() if n.get('id')]; assert len(ids)==len(set(ids)),f
 for n in r.iter():
  assert not n.tag.endswith('}image'),f
  if n.tag.endswith('}rect'):assert float(n.get('width'))>=0 and float(n.get('height'))>=0,f

def paths(x):
 if isinstance(x,dict):
  for v in x.values():yield from paths(v)
 elif isinstance(x,list):
  for v in x:yield from paths(v)
 elif isinstance(x,str) and x.endswith('.svg'):yield x
for p in paths(m):assert (R/p).is_file(),p
assert m['schemaVersion']==3 and m['accessoryKinds']==['none','headphones','wiredEarphones']
assert defaults=={'baymax':'#D92C2C','batman':'#FFFFFF','claude':'#7A4DFF','default':'#000000'}
assert sum(m['connectFrameDurationsMs'])==500 and sum(m['disconnectFrameDurationsMs'])==450

def palette(hex):
 v=[int(hex[i:i+2],16) for i in (1,3,5)]; light=.2126*v[0]+.7152*v[1]+.0722*v[2]>=140
 return {'primary':hex,'contrast':'#252830' if light else '#E1E4E8','detail':'#'+''.join(f'{math.floor(n*.77+(0 if light else 255)*.23+.5):02X}' for n in v)}
def read(p):return E.parse(R/p).getroot()
def check(p,c,kind,hidden=False):
 r=read(p);roles=0;pal=palette(defaults[c]); cables=[]
 for n in r.iter():
  for a in ('fill','stroke'):
   role=n.get('data-tint-'+a)
   if role: assert n.get(a)==pal[role],(p,role,n.get(a),pal[role]); roles+=1
  if n.get('id','').endswith('wired-earphone-cables'):cables.append(n)
 if not hidden:assert roles>0,p
 if kind=='wiredEarphones' and not hidden:
  assert cables,p
  for g in cables:
   assert g.get('shape-rendering')=='geometricPrecision'
   for n in g:assert ' Q' in n.get('d','') and n.get('stroke-linecap')=='round' and n.get('data-tint-stroke') in ('primary','contrast'),p
 return r

def without_title(r):
 for n in list(r):
  if n.tag.endswith('}title'):r.remove(n)
 return r
def unwear(r):
 for n in r.iter():
  for ch in list(n):
   if ch.get('id') in ('audio-wearable-front','audio-wearable-rear'):n.remove(ch)
 return E.tostring(without_title(r))
for c,info in m['characters'].items():
 for form,kinds in info.items():
  if form=='clips':continue
  assert set(kinds)=={'headphones','wiredEarphones'}
  for k,f in kinds.items():
   assert f['connectFrames'][::-1]==f['disconnectFrames']
   check(f['wearing'],c,k);check(f['front'],c,k);check(f['rear'],c,k,hidden=True)
   for i,p in enumerate(f['connectFrames']):check(p,c,k,hidden=i==0)
   for action in ('connect','disconnect'):check(f[action],c,k)
   if c in ('baymax','batman'):base=read(f'source-inputs/models/{c}-'+('island' if form=='face' else 'desktop')+'.svg')
   elif c=='claude':base=read('source-inputs/models/claude.svg')
   else:base=read(f['connectFrames'][0]);unwear(base)
   assert unwear(read(f['wearing']))==E.tostring(without_title(base)),(c,form,k)
 if 'clips' in info:
  config=json.loads((R/f'source-inputs/characters/{c}.json').read_text())
  for k in ('headphones','wiredEarphones'):
   exp=info['clips']['expand'][k]; col=info['clips']['collapse'][k]
   assert exp['frames'][::-1]==col['frames'] and exp['durationsMs'][::-1]==col['durationsMs']
   assert sum(exp['durationsMs'])==({'baymax':1020,'batman':834}[c])
  for clip,variants in info['clips'].items():
   orig=config['clips'][clip]['frames']; assert variants['wiredEarphones']['durationsMs']==variants['headphones']['durationsMs']==[f['durationMs'] for f in orig]
   for k,variant in variants.items():
    check(variant['preview'],c,k,len(variant.get('hiddenAccessoryFrames',[]))==len(variant['frames']))
    for i,p in enumerate(variant['frames']):
     r=check(p,c,k,i in variant.get('hiddenAccessoryFrames',[])); assert unwear(r)==E.tostring(without_title(read('source-inputs/'+orig[i]['file']))),(p,clip)
html=(R/'studio.html').read_text(); assert 'Wired earphones' in html
for v in re.findall(r'data:image/svg\+xml;base64,([A-Za-z0-9+/=]+)',html):E.fromstring(base64.b64decode(v))
print(f'PASS: {len(files)} generated SVGs + {len(source)} source SVGs parse, unique IDs, no raster artwork, all manifest paths, role colors, smooth curved wired geometry, connection/removal timings, original activity timings and artwork preserved, reversed transformations, embedded gallery XML.')
