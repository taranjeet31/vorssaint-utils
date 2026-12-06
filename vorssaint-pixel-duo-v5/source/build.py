from pathlib import Path
from PIL import Image, ImageDraw
import json, html, xml.etree.ElementTree as ET, zipfile
ROOT=Path(__file__).resolve().parents[1]
W=64
INK='#26282d'; WHITE='#f8f7f2'; SHADE='#d9dfde'; MID='#e9eae5'; DARK='#aab5b6'; BLUSH='#e99c9b'; GOLD='#d9b568'; BLACK='#25272e'; COWL='#343943'; CAPE='#252b35'; GRAY='#81878b'; GRAY2='#676e76'; SKIN='#eac3a0'; SKIN2='#cfa58a'; LENS='#f7f5e9'
class Canvas:
 def __init__(self): self.layers=[]
 def part(self,name,fn,dx=0,dy=0):
  im=Image.new('RGBA',(W,W)); d=ImageDraw.Draw(im); fn(d)
  if dx or dy:
   tmp=Image.new('RGBA',(W,W));tmp.paste(im,(dx,dy));im=tmp
  self.layers.append((name,im));return self
 def xml(self,size=W):
  out=[]
  for name,im in self.layers:
   if size!=W:im=im.resize((size,size),Image.Resampling.NEAREST)
   pix=im.load(); runs={}
   for y in range(size):
    x=0
    while x<size:
     c=pix[x,y]; start=x;x+=1
     while x<size and pix[x,y]==c:x+=1
     if c[3]:runs.setdefault(c,[]).append(f'M{start} {y}h{x-start}v1h-{x-start}z')
   out.append(f'<g id="{name}">'+''.join(f'<path fill="#{c[0]:02x}{c[1]:02x}{c[2]:02x}" d="{"".join(r)}"/>' for c,r in runs.items())+'</g>')
  return ''.join(out)
def poly(d,p,c):d.polygon(p,fill=c)
def el(d,b,c):d.ellipse(b,fill=c)
def rect(d,b,c):d.rectangle(b,fill=c)
def line(d,p,c,w=1):d.line(p,fill=c,width=w)
def heart(d,x,y,c=BLUSH):poly(d,[(x,y+1),(x+1,y),(x+3,y),(x+4,y+1),(x+5,y),(x+7,y),(x+8,y+1),(x+8,y+3),(x+4,y+7),(x,y+3)],c)
def star(d,x,y,c=GOLD):poly(d,[(x,y-4),(x+1,y-1),(x+4,y),(x+1,y+1),(x,y+4),(x-1,y+1),(x-4,y),(x-1,y-1)],c)
def bayhead(d,mood='neutral',large=False,gaze=0):
 # flat silhouette, fine one-pixel dark border; connected eyes retained
 b=(5,12,58,49) if large else (16,5,47,24)
 x0,y0,x1,y1=b; cx=(x0+x1)//2; cy=(y0+y1)//2+1
 el(d,b,INK);el(d,(x0+1,y0+1,x1-1,y1-1),WHITE)
 # a single flat lower contour color, no shine
 if large: el(d,(10,23,53,47),WHITE)
 sep=15 if large else 8; r=4 if large else 2; ey=cy; ex1=cx-sep+gaze; ex2=cx+sep+gaze
 line(d,[(ex1,ey),(ex2,ey)],INK,1 if not large else 2)
 for x in [ex1,ex2]:
  if mood in ('sleep','blink'):line(d,[(x-r,ey),(x+r,ey)],INK,1 if not large else 2)
  elif mood=='happy':line(d,[(x-r,ey+1),(x,ey-1),(x+r,ey+1)],INK,1 if not large else 2)
  elif mood=='surprise':el(d,(x-r,ey-r-1,x+r,ey+r+1),INK)
  elif mood=='tired':rect(d,(x-r,ey,x+r,ey+1),INK)
  else:el(d,(x-r,ey-r,x+r,ey+r),INK)
 if mood=='affection':
  for x in (ex1-3,ex2+3):rect(d,(x-1,ey+3,x+1,ey+3),BLUSH)
def bay(c,mood='neutral',pose='idle',n=0,headonly=False):
 if headonly:return c.part('head',lambda d:bayhead(d,mood,True,n if pose=='look' else 0))
 dy=0; dx=0
 if pose=='walk':dy=[0,-1,0,-1][n%4]
 if pose=='hop':dy=[0,1,-3,-6,-3,1,0][n%7]
 if pose=='yield':dx=[0,0,3,7,10,12,12][n%7];dy=[0,1,-2,-3,-1,0,0][n%7]
 if pose in ('sleep','low'): 
  def rest(d):
   el(d,(17,31,53,53),INK);el(d,(18,32,52,52),WHITE);poly(d,[(35,46),(50,43),(52,47),(49,52),(33,52)],SHADE)
   el(d,(46,44,59,53),INK);el(d,(47,45,58,52),MID)
   el(d,(6,39,30,54),INK);el(d,(7,40,29,53),WHITE)
   line(d,[(13,47),(23,47)],INK);rect(d,(12,47,14,48),INK);rect(d,(22,47,24,48),INK)
   el(d,(23,44,43,53),INK);el(d,(24,45,42,52),WHITE)
  c.part('resting-body',rest,0,1 if n%4==2 else 0)
  if pose=='sleep':c.part('sleep-effect',lambda d:line(d,[(44,25-n%3),(49,25-n%3),(44,30-n%3),(49,30-n%3)],'#9099ba',1))
  else:c.part('battery',lambda d:(rect(d,(43,18,55,24),INK),rect(d,(44,19,54,23),WHITE),rect(d,(55,20,57,22),INK),rect(d,(45,20,46+n%2,22),'#c36b69')))
  return c
 # feet, arms, torso, head are separate editable groups
 for side,x in [('left',23),('right',34)]:
  lift=2 if pose=='walk' and (n%4==1 and side=='left' or n%4==3 and side=='right') else 0
  c.part('foot-'+side,lambda d,x=x,lift=lift:(el(d,(x,44-lift,x+8,54-lift),INK),el(d,(x+1,45-lift,x+7,53-lift),SHADE),rect(d,(x+2,47-lift,x+6,51-lift),WHITE)),dx,dy)
 def arm(d,side):
  if side=='left':
   pts=[(20,25),(16,25),(12,29),(9,39),(10,45),(14,47),(18,44),(22,34)]
   if pose=='hug':pts=[(20,25),(15,26),(11,32),(10,39),(14,42),(23,42),(29,38),(29,34),(26,32),(21,34)]
  else:
   pts=[(43,25),(47,25),(51,29),(54,39),(53,45),(49,47),(45,44),(41,34)]
   if pose in ('wave','greet','flower'):
    pts=[(43,26),(47,24),(50,25),(52,20),(51+n%2,15),(54+n%2,13),(57+n%2,16),(57,24),(54,33),(48,38),(42,34)]
   elif pose=='hug':pts=[(43,25),(48,26),(52,32),(53,39),(49,42),(40,42),(34,38),(34,34),(37,32),(42,34)]
  poly(d,pts,INK)
  # inside via one-pixel erosion of polygon for consistent outline
  from PIL import ImageFilter
  mask=Image.new('L',(W,W));ImageDraw.Draw(mask).polygon(pts,fill=255);mask=mask.filter(ImageFilter.MinFilter(3)); d.bitmap((0,0),mask,fill=WHITE)
 if pose!='hug':c.part('arm-left',lambda d:arm(d,'left'),dx,dy).part('arm-right',lambda d:arm(d,'right'),dx,dy)
 def torso(d):
  el(d,(15,20,48,51),INK);el(d,(16,21,47,50),SHADE);el(d,(17,21,44,47),WHITE)
  # health-care port, deliberately tiny
  el(d,(36,28,40,32),DARK);el(d,(37,29,39,31),MID)
 c.part('torso',torso,dx,dy)
 if pose=='hug':c.part('arm-left',lambda d:arm(d,'left'),dx,dy).part('arm-right',lambda d:arm(d,'right'),dx,dy)
 c.part('head',lambda d:bayhead(d,mood,False,1 if pose=='look' and n%3==1 else -1 if pose=='look' and n%3==2 else 0),dx,dy+(1 if pose=='investigate' and n%2 else 0))
 if pose=='hug':c.part('heart',lambda d:heart(d,28,0 if n%2 else 1),dx,dy)
 if pose=='flower':
  def fl(d):line(d,[(55,17),(54,8)],'#73917c',1);poly(d,[(54,13),(50,10),(50,13),(54,15)],'#73917c');el(d,(50,3,57,10),BLUSH);rect(d,(53,6,54,7),GOLD)
  c.part('flower',fl,dx,dy)
 if pose=='music':c.part('notes',lambda d:(line(d,[(52,9),(52,2),(57,4)],'#9b88b6',1),el(d,(49,8,52,10),'#9b88b6')),0,n%3)
 if pose=='watch':c.part('screen',lambda d:(rect(d,(45,39,60,49),INK),rect(d,(46,40,59,47),'#acc6cf'),poly(d,[(51,41),(51,46),(55,44)],WHITE)))
 if pose=='investigate':c.part('question',lambda d:(line(d,[(52,9),(52,6),(54,4),(57,4),(59,6),(59,8),(56,11),(56,13)],'#8f9aad',1),rect(d,(56,15,56,15),'#8f9aad')))
 if pose=='celebrate':c.part('sparkles',lambda d:(star(d,11,13+n%3),star(d,52,8-n%3)))
 return c

def bathead(d,mood='neutral',large=False,gaze=0):
 # angular ears, clean charcoal cowl, warm exposed jaw
 if large:
  p=[(7,8),(11,5),(17,16),(23,13),(40,13),(46,16),(52,5),(56,8),(58,30),(56,44),(49,51),(39,55),(24,55),(14,51),(7,44),(5,30)]
  inner=[(8,9),(11,8),(17,19),(24,15),(39,15),(46,19),(52,8),(55,9),(56,30),(54,43),(48,49),(38,53),(25,53),(15,49),(9,43),(7,30)]
  jaw=[(10,35),(18,34),(29,37),(32,39),(35,37),(46,34),(53,35),(51,44),(45,49),(37,51),(26,51),(18,48),(12,42)]
  le=[(13,25),(25,29),(26,33),(20,34),(15,31)];re=[(50,25),(38,29),(37,33),(43,34),(48,31)]
  mouth=[(28,45),(31,44),(35,44),(37,45)]
 else:
  p=[(16,7),(18,4),(23,12),(28,10),(35,10),(40,12),(45,4),(47,7),(49,22),(48,30),(44,35),(37,38),(26,38),(19,35),(15,30),(14,22)]
  inner=[(17,8),(18,7),(23,14),(28,12),(35,12),(40,14),(45,7),(46,8),(47,22),(46,29),(43,34),(36,36),(27,36),(20,34),(17,29),(16,22)]
  jaw=[(18,27),(24,26),(30,28),(32,30),(34,28),(40,26),(45,27),(44,31),(40,34),(35,35),(28,35),(22,33),(19,31)]
  le=[(20,20),(27,23),(28,25),(24,26),(21,24)];re=[(43,20),(36,23),(35,25),(39,26),(42,24)]
  mouth=[(30,32),(33,32)]
 poly(d,p,INK);poly(d,inner,COWL);poly(d,jaw,SKIN)
 if large:poly(d,[(10,35),(12,42),(18,48),(26,51),(37,51),(45,49),(48,46),(37,49),(26,49),(17,45),(14,38)],SKIN2)
 else:poly(d,[(18,27),(19,31),(22,33),(28,35),(35,35),(40,34),(42,32),(35,34),(28,34),(23,32),(21,28)],SKIN2)
 if mood in ('sleep','blink'):
  for eye in (le,re):line(d,[eye[0],eye[1]],LENS,1)
 elif mood in ('surprise','curious'):
  for eye in (le,re):
   xx=sum(x for x,y in eye)//len(eye)+gaze; yy=sum(y for x,y in eye)//len(eye);el(d,(xx-2,yy-2,xx+2,yy+2),LENS)
 else:
  poly(d,[(x+gaze,y) for x,y in le],LENS);poly(d,[(x+gaze,y) for x,y in re],LENS)
 if mood in ('happy','affection'):
  x,y=mouth[0]; x2,y2=mouth[-1];line(d,[(x-1,y-1),(x,y+1),(x2,y+1),(x2+1,y-1)],INK,1)
 elif mood=='surprise':x,y=mouth[0];rect(d,(x+1,y-1,x+2,y+1),INK)
 else:line(d,mouth,INK,1)
def bat(c,mood='neutral',pose='idle',n=0,headonly=False):
 if headonly:return c.part('cowl',lambda d:bathead(d,mood,True,n if pose=='look' else 0))
 dx=0;dy=0
 if pose=='walk':dy=[0,-1,0,-1][n%4]
 if pose in ('hop','glide','grapple'):dy=[0,-2,-5,-8,-6,-3,0][n%7]
 if pose=='yield':dx=[0,0,3,7,10,12,12][n%7];dy=[0,1,-2,-3,-1,0,0][n%7]
 if pose in ('sleep','perch'):dy=4
 def cape(d):
  if pose=='glide':p=[(25,31),(15,29),(5,22),(1,25),(3,42),(11,40),(15,44),(23,41),(32,48),(40,41),(48,44),(52,40),(60,42),(62,25),(58,22),(48,29),(38,31)]
  elif pose=='sleep':p=[(24,31),(17,34),(13,43),(13,52),(17,55),(47,55),(51,52),(51,43),(46,34),(39,31)]
  else:p=[(24,31),(17,35),(13-n%2,44),(11-n%2,55),(19,52),(24,55),(32,53),(39,55),(45,52),(53+n%2,55),(50,44),(46,35),(39,31)]
  poly(d,p,INK);poly(d,[(x+(1 if x<32 else -1),y+(1 if y<38 else -1)) for x,y in p],CAPE)
  line(d,[(22,37),(18,48)],'#414751',1);line(d,[(41,37),(45,48)],'#414751',1)
 c.part('cape',cape,dx,dy)
 for side,x in [('left',23),('right',34)]:
  lift=2 if pose=='walk' and (n%4==1 and side=='left' or n%4==3 and side=='right') else 0
  if pose in ('sleep','perch'):lift=3
  c.part('boot-'+side,lambda d,x=x,lift=lift:(rect(d,(x,45-lift,x+7,54-lift),INK),rect(d,(x+1,46-lift,x+6,53-lift),COWL),rect(d,(x,52-lift,x+7,54-lift),BLACK)),dx,dy)
 def torso(d):
  poly(d,[(24,34),(39,34),(42,39),(40,47),(35,50),(28,50),(23,47),(21,39)],INK)
  poly(d,[(25,35),(38,35),(40,39),(39,46),(35,49),(28,49),(24,46),(23,39)],GRAY)
  poly(d,[(31,38),(29,37),(29,39),(26,38),(25,40),(29,41),(31,43),(34,41),(38,40),(37,38),(34,39),(34,37),(32,38)],BLACK)
  rect(d,(23,44,40,46),INK);rect(d,(24,44,39,45),GOLD);rect(d,(30,43,33,46),GOLD);rect(d,(31,44,32,45),'#9f7944')
 c.part('torso',torso,dx,dy)
 def arms(d,side):
  x=19 if side=='left' else 39
  if side=='right' and pose in ('wave','grapple','greet'):
   poly(d,[(39,35),(46,34),(50,29),(51,21-n%2),(55,19-n%2),(58,22-n%2),(57,30),(53,39),(46,44),(39,41)],INK);poly(d,[(41,36),(47,35),(51,29),(52,22-n%2),(55,21-n%2),(56,23-n%2),(55,30),(52,38),(46,42),(41,40)],COWL)
  else:
   poly(d,[(x,35),(x+5,35),(x+7,39),(x+6,46),(x+2,48),(x-1,45),(x-2,39)],INK);poly(d,[(x,36),(x+4,36),(x+5,39),(x+4,44),(x+2,46),(x,44),(x-1,39)],GRAY2);rect(d,(x,42,x+4,45),COWL)
 c.part('arm-left',lambda d:arms(d,'left'),dx,dy).part('arm-right',lambda d:arms(d,'right'),dx,dy)
 c.part('cowl',lambda d:bathead(d,mood,False,1 if pose=='look' and n%3==1 else -1 if pose=='look' and n%3==2 else 0),dx,dy)
 if pose=='grapple':c.part('grapple-line',lambda d:line(d,[(55+dx,21-n%2+dy),(59,0)],'#858e9a',1))
 if pose=='perch':c.part('ledge-reference',lambda d:line(d,[(13,60),(51,60)],'#9da3aa',1))
 if pose=='sleep':c.part('sleep-effect',lambda d:line(d,[(49,9-n%3),(54,9-n%3),(49,14-n%3),(54,14-n%3)],'#9099ba'))
 if pose=='investigate':c.part('scanner',lambda d:(rect(d,(48,39,57,49),INK),rect(d,(49,40,56,45),'#91b4af'),line(d,[(50,44),(53,41),(55,43)],WHITE)))
 if pose=='music':c.part('notes',lambda d:(line(d,[(52,9),(52,2),(57,4)],'#9b88b6',1),el(d,(49,8,52,10),'#9b88b6')),0,n%3)
 if pose=='watch':c.part('screen',lambda d:(rect(d,(45,43,60,53),INK),rect(d,(46,44,59,51),'#acc6cf'),poly(d,[(51,45),(51,50),(55,48)],WHITE)))
 if pose=='celebrate':c.part('sparkles',lambda d:(star(d,9,13+n%3),star(d,53,8-n%3)))
 return c

def svg(content,title,view='0 0 64 64',width=256):return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}" width="{width}" height="{width}" shape-rendering="crispEdges" role="img"><title>{html.escape(title)}</title>{content}</svg>'
def write(p,s):p.parent.mkdir(parents=True,exist_ok=True);p.write_text(s)
def frame(char,pose,mood,n=0,head=False):return (bay if char=='baymax' else bat)(Canvas(),mood,pose,n,head).xml()
# timings in ms; one-shots have a deliberate neutral recovery except contextual rest poses.
common={
 'idle':('idle',['neutral','neutral','blink','neutral'],[1300,600,100,1200],True),
 'look':('look',['curious']*5,[180,220,320,220,180],False),
 'walk':('walk',['neutral']*4,[160,160,160,160],True),
 'greet':('wave',['happy']*6,[160,140,140,140,140,180],False),
 'hop':('hop',['neutral']*7,[100,110,100,100,100,130,170],False),
 'yield':('yield',['surprise']+['neutral']*6,[60,80,80,90,90,100,150],False),
 'sleep':('sleep',['sleep']*4,[480,480,480,480],True),
 'investigate':('investigate',['curious']*4,[180,300,300,180],False),
 'music':('music',['happy']*4,[220,220,220,220],True),
 'watch':('watch',['neutral','neutral','blink','neutral'],[850,500,90,900],True),
 'celebrate':('celebrate',['happy']*4,[150,180,180,150],False),
}
extra={'baymax':{'hug':('hug',['affection']*4,[200,350,350,200],False),'flower':('flower',['happy']*4,[200,350,350,200],False),'low-battery':('low',['tired']*4,[350,350,350,350],True)},'batman':{'glide':('glide',['neutral']*7,[100,100,120,180,120,110,170],False),'grapple':('grapple',['neutral']*7,[100,100,120,180,120,110,170],False),'perch':('perch',['neutral','neutral','blink','neutral'],[800,600,100,800],True)}}
manifest={}
for char in ['baymax','batman']:
 name=char.capitalize(); data={'id':char,'name':name,'artStyle':'pixel','logicalCanvas':[64,64],'rendering':{'sampling':'nearest','interpolation':'hold','scalePolicy':'integer'},'homeAnchor':[32,32],'groundAnchor':[32,55],'traits':{'energy':.32 if char=='baymax' else .72,'curiosity':.67 if char=='baymax' else .82,'affection':.9 if char=='baymax' else .4},'models':{},'expressions':{},'clips':{},'bindings':{'travel':'walk','greet':'greet','investigate':'investigate','yield':'yield','rest':'sleep','mediaMusic':'music','mediaVideo':'watch','celebrate':'celebrate','pet':'hug' if char=='baymax' else 'greet'}}
 for variant,head in [('desktop',False),('island',True)]:
  path=f'models/{char}-{variant}.svg';write(ROOT/path,svg(frame(char,'idle','neutral',head=head),name+' '+variant));data['models'][variant]=path
 path=f'models/{char}-island-32.svg';write(ROOT/path,svg((bay if char=='baymax' else bat)(Canvas(),'neutral','idle',0,True).xml(32),name+' Island 32 pixel','0 0 32 32',32));data['models']['island-32']=path
 for mood in ['neutral','happy','curious','surprise','affection','sleep','tired','blink']:
  path=f'expressions/{char}/{mood}.svg';write(ROOT/path,svg(frame(char,'idle',mood,head=True),name+' '+mood));data['expressions'][mood]=path
 for clip,(pose,moods,durations,loop) in (common|extra[char]).items():
  states=[(pose,m,i,t) for i,(m,t) in enumerate(zip(moods,durations))]
  if not loop and clip not in ('yield',):states=[('idle','neutral',0,100)]+states+[('idle','neutral',0,180)]
  total=sum(s[3] for s in states);bounds=[0];
  for s in states:bounds.append(bounds[-1]+s[3])
  groups=[]; refs=[]
  for i,(p,m,n,t) in enumerate(states):
   content=frame(char,p,m,n);path=f'frames/{char}/{clip}/{i:02}.svg';write(ROOT/path,svg(content,f'{name} {clip} frame {i}'));refs.append({'file':path,'durationMs':t})
   times=';'.join(f'{b/total:.8f}' for b in bounds)
   vals=['visible' if j==i else 'hidden' for j in range(len(states))]+['visible' if (i==0 if loop else i==len(states)-1) else 'hidden']
   # Prefix layer ids per frame to preserve SVG ID uniqueness.
   import re
   content=re.sub(r'id="([^"]+)"',lambda m:f'id="f{i}-{m[1]}"',content)
   groups.append(f'<g id="frame-{i}" visibility="{"visible" if i==0 else "hidden"}">{content}<animate attributeName="visibility" calcMode="discrete" values="{";".join(vals)}" keyTimes="{times}" dur="{total}ms" repeatCount="{"indefinite" if loop else "1"}" fill="freeze"/></g>')
  path=f'animations/{char}/{clip}.svg';write(ROOT/path,svg(''.join(groups),f'{name} {clip}'));data['clips'][clip]={'file':path,'durationMs':total,'loop':loop,'frames':refs,'worldMovement':'external' if clip in ('walk','hop','yield','glide','grapple') else 'none'}
 write(ROOT/f'characters/{char}.json',json.dumps(data,indent=2));manifest[char]=data
# SVG-only board, symbols use same editable source geometry.
items=[]
for j,char in enumerate(manifest):
 for i,(label,p,m,head) in enumerate([('Island','idle','neutral',True),('Desktop','idle','neutral',False),('Greeting','wave','happy',False),('Signature','hug' if char=='baymax' else 'glide','affection' if char=='baymax' else 'neutral',False),('Rest','sleep','sleep',False)]):
  x=155+i*144;y=115+j*192;content=frame(char,p,m,2,head)
  import re
  content=re.sub(r'id="([^"]+)"',lambda k:f'id="{char}-{i}-{k[1]}"',content)
  items.append(f'<rect x="{x}" y="{y}" width="132" height="140" rx="12" fill="#f0eeea"/><g transform="translate({x+2} {y-4}) scale(2)" shape-rendering="crispEdges">{content}</g><text x="{x+66}" y="{y+128}" text-anchor="middle" font-size="12" fill="#56565b">{label}</text>')
board='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 900 510" width="900" height="510"><rect width="900" height="510" fill="#faf9f6"/><g font-family="system-ui, sans-serif"><text x="34" y="48" font-size="24" font-weight="650" fill="#27282d">Vorssaint / Pixel companions</text><text x="35" y="74" font-size="13" fill="#65676d">Character study 04 · matte palette · integer pixel geometry</text><text x="34" y="177" font-size="19" font-weight="600" fill="#292b30">Baymax</text><text x="34" y="198" font-size="11" fill="#75757a">Gentle care</text><text x="34" y="369" font-size="19" font-weight="600" fill="#292b30">Batman</text><text x="34" y="390" font-size="11" fill="#75757a">Quiet vigilance</text>'+''.join(items)+'</g></svg>'
write(ROOT/'lineup.svg',board)
# self-contained HTML: data URIs via inline strings / Blob URLs, no server.
assets={}
for char,d in manifest.items():
 for path in list(d['models'].values())+list(d['expressions'].values())+[c['file'] for c in d['clips'].values()]:assets[path]=(ROOT/path).read_text()
page='''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Vorssaint — Pixel character studio</title><style>*{box-sizing:border-box}body{margin:0;background:#f6f5f2;color:#26282d;font:14px system-ui,sans-serif}main{max-width:1080px;margin:auto;padding:36px 24px}h1{font-size:30px;letter-spacing:-1px;margin:0}p{color:#62646a;line-height:1.55}header{display:flex;justify-content:space-between;gap:16px;align-items:center;flex-wrap:wrap}button,select{font:inherit;padding:8px 12px;border:1px solid #d7d6d2;border-radius:8px;background:white;color:#292a30;cursor:pointer}button:hover{border-color:#888}h2{font-size:17px;margin-top:28px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(143px,1fr));gap:12px}.tile{background:#fff;border:1px solid #e1dfdb;border-radius:12px;overflow:hidden}.stage{height:150px;display:grid;place-items:center;background:#eae8e4}.stage img{width:128px;height:128px;image-rendering:pixelated}.tile footer{padding:10px;display:flex;align-items:center;justify-content:space-between;gap:3px}.tile footer button{padding:3px 6px;font-size:11px}.stage.dark{background:#272a30}.stage.desk{background:linear-gradient(145deg,#758a93,#c5d1c1)}.tiny .stage img{width:32px;height:32px}.island{background:#151519!important}.small{font-size:12px;color:#71737a}.controls{display:flex;gap:8px;flex-wrap:wrap}section{margin-bottom:24px} .intro{max-width:680px}</style></head><body><main><header><div><h1>Pixel companions</h1><p>Vorssaint / design study 04</p></div><div class="controls"><select id="bg"><option value="">Light</option><option value="dark">Dark</option><option value="desk">Desktop</option></select><button id="scale">Actual size: 32 px</button><button id="replay">Replay clips</button></div></header><p class="intro">Two distinct character families. Flat, crisp pixels with clean outlines. Select Replay to restart one-shot gestures. These are local motion studies, not a native desktop engine.</p><div id="content"></div></main><script>const data=__DATA__;const assets=__ASSETS__;let urls=[];function render(){urls.forEach(URL.revokeObjectURL);urls=[];const host=document.querySelector('#content');host.replaceChildren();for(const c of Object.values(data)){let sec=document.createElement('section');sec.innerHTML=`<h2>${c.name} <span class="small">/ character pack</span></h2>`;for(const [title,entries] of [['Models',Object.entries(c.models)],['Expressions',Object.entries(c.expressions)],['Motion clips',Object.entries(c.clips).map(([k,v])=>[k,v.file])]]){const h=document.createElement('p');h.textContent=title;sec.append(h);const grid=document.createElement('div');grid.className='grid';for(const [label,path] of entries){const tile=document.createElement('div');tile.className='tile';const stage=document.createElement('div');stage.className='stage '+document.querySelector('#bg').value+(label.startsWith('island')?' island':'');const img=document.createElement('img');const blob=new Blob([assets[path]],{type:'image/svg+xml'});const url=URL.createObjectURL(blob);urls.push(url);img.src=url;img.alt=c.name+' '+label;stage.append(img);const foot=document.createElement('footer');const span=document.createElement('span');span.textContent=label;const b=document.createElement('button');b.textContent='SVG';b.onclick=()=>{const a=document.createElement('a');a.href=url;a.download=c.id+'-'+label+'.svg';a.click()};foot.append(span,b);tile.append(stage,foot);grid.append(tile)}sec.append(grid)}host.append(sec)}}document.querySelector('#bg').onchange=render;document.querySelector('#replay').onclick=render;document.querySelector('#scale').onclick=e=>{document.body.classList.toggle('tiny');e.target.textContent=document.body.classList.contains('tiny')?'Enlarge preview':'Actual size: 32 px'};render();</script></body></html>'''
write(ROOT/'studio.html',page.replace('__DATA__',json.dumps(manifest)).replace('__ASSETS__',json.dumps(assets)))
write(ROOT/'README.md','''# Vorssaint / Pixel duo concept assets

Baymax and Batman are recognizable third-party character studies, not licensed production artwork. Confirm distribution rights before bundling them in a public release.

## Review
Open `studio.html` offline; toggle light/dark/desktop and 32 px size (a small-size legibility test for the full-body artwork). Dedicated 32-grid Island model included. Replay restarts one-shot clips. `lineup.svg` is an editable vector board. All assets are SVG source, not embedded raster images.

## Runtime handoff
`characters/*.json` is a **frame-based draft schema**, not a drop-in replacement for V3's articulated rig schema. Each lists SVG frame paths and millisecond durations, loop flags, semantic bindings, palette-independent anchors and initial traits. `frames/` holds standalone layered frames; use a build-time compiler to convert these into nearest-neighbor native textures if desired. `animations/` are self-contained SMIL design previews, not the native animation implementation. `models/` contains independent desktop and Island art; `expressions/` contains face-only variants. Pixel coordinates are integer-aligned in a 64x64 logical canvas. Each path encodes horizontal pixel runs, grouped by body part. The source generator is in `source/build.py` (Pillow is used only to compute integer pixel masks; output remains vector paths).

## Motion notes
Baymax: slow, gentle gestures, connected eyes, rounded healthcare body, hug/flower/low battery. Batman: pointed cowl, warm jaw, quiet posture, scalloped cape, grapple/glide/perch. Movement clips demonstrate local poses; the shared engine must own real desktop paths, cursor safety, window-edge contact, grapple anchors and interruption logic. `yield` includes illustrative local displacement; strip it when world movement is supplied to avoid double displacement. Perch has an illustrative ledge, not a real surface. Grapple is a local line study, not actual physics. No repository changes. No macOS testing. Art is designed for evaluation; further small-size and animation polishing is expected.
''')
# check all XML documents, IDs and references.
files=list(ROOT.rglob('*.svg'))
for f in files:
 tree=ET.parse(f);ids=[e.attrib['id'] for e in tree.iter() if 'id' in e.attrib];assert len(ids)==len(set(ids)),f
for d in manifest.values():
 for c in d['clips'].values():assert sum(f['durationMs'] for f in c['frames'])==c['durationMs'] and all((ROOT/f['file']).exists() for f in c['frames'])
print('SVG files',len(files),'clips',sum(len(d['clips']) for d in manifest.values()),'frames',sum(len(c['frames']) for d in manifest.values() for c in d['clips'].values()))

# Presentation transitions: authored integer-pixel turn, no fractional raster transforms in output.
import math,re
from PIL import ImageOps

def bbox(layers):
 im=Image.new('RGBA',(W,W))
 for _,l in layers:im.alpha_composite(l)
 return im.getbbox()
def remap(layers,target,mirror=False,back=False,char='baymax'):
 b=bbox(layers); x,y,w,h=target; out=[]
 for name,im in layers:
  part=im.crop(b)
  if back:
   mask=part.getchannel('A'); flat=Image.new('RGBA',part.size,WHITE if char=='baymax' else COWL);flat.putalpha(mask)
   # retain one pixel edge on the back silhouette
   from PIL import ImageFilter
   edge=Image.new('RGBA',part.size,INK);edge.putalpha(mask); inner=mask.filter(ImageFilter.MinFilter(3));flat.putalpha(inner);edge.alpha_composite(flat);part=edge
  if mirror:part=ImageOps.mirror(part)
  part=part.resize((max(1,w),max(1,h)),Image.Resampling.NEAREST)
  dest=Image.new('RGBA',(W,W));dest.paste(part,(x,y));out.append((name,dest))
 return out

def mix(a,b,t):return round(a+(b-a)*t)
def transition(char):
 fn=bay if char=='baymax' else bat
 face=fn(Canvas(),'neutral','idle',0,True); full=fn(Canvas(),'neutral','idle',0,False)
 headid='head' if char=='baymax' else 'cowl'
 head=[v for v in full.layers if v[0]==headid]; body=[v for v in full.layers if v[0]!=headid]
 fb=bbox(face.layers); hb=bbox(head); bb=bbox(body)
 # angle, growth, milliseconds. First turn keeps full face, second reveals body.
 steps=[(0,0,110),(0,0,65),(30,.03,60),(60,.06,55),(90,.12,55),(120,.19,55),(150,.28,55),(180,.40,65),(210,.53,55),(240,.65,55),(270,.76,55),(300,.86,55),(330,.94,65),(350,.98,75),(360,1,140)]
 if char=='batman':steps=[(a,g,round(d*.82)) for a,g,d in steps]
 canvases=[]; meta=[]
 for i,(angle,g,d) in enumerate(steps):
  if i==0:c=face
  elif i==len(steps)-1:c=full
  else:
   c=Canvas();f=math.cos(math.radians(angle));turn=max(.12,abs(f));
   fw,fh=fb[2]-fb[0],fb[3]-fb[1];hw,hh=hb[2]-hb[0],hb[3]-hb[1]
   h=mix(fh,hh,g); width=max(3,round(mix(fw,hw,g)*turn));cx=mix((fb[0]+fb[2])/2,(hb[0]+hb[2])/2,g);y=mix(fb[1],hb[1],g)
   if i==1:y+=1; h-=2;width+=2
   if g>.28:
    reveal=(g-.28)/.72;bw=bb[2]-bb[0];bh=bb[3]-bb[1];
    # Body unfolds from under the head. Cape and limbs turn with it, not as separate stickers.
    rw=max(2,round(bw*reveal*(.62+.38*turn)));rh=max(2,round(bh*reveal));bx=round((bb[0]+bb[2]-rw)/2);by=mix(y+h-3,bb[1],reveal)
    c.layers.extend(remap(body,(bx,by,rw,rh),mirror=False))
   c.layers.extend(remap(face.layers if angle<180 else head,(round(cx-width/2),y,width,h),mirror=angle>180 and angle<270,back=90<=angle<=270,char=char))
  canvases.append(c);meta.append({'angleDeg':angle,'bodyProgress':g,'durationMs':d})
 return canvases,meta

def make_clip(char,name,canvases,meta):
 total=sum(m['durationMs'] for m in meta); bounds=[0]; refs=[]; groups=[]
 for m in meta:bounds.append(bounds[-1]+m['durationMs'])
 times=';'.join(f'{b/total:.9f}' for b in bounds)
 for i,(c,m) in enumerate(zip(canvases,meta)):
  content=c.xml();path=f'frames/{char}/{name}/{i:02}.svg';write(ROOT/path,svg(content,f'{char} {name} {i+1}'));refs.append({'file':path,**m})
  vals=['visible' if j==i else 'hidden' for j in range(len(meta))]+['visible' if i==len(meta)-1 else 'hidden']
  content=re.sub(r'id="([^"]+)"',lambda m:f'id="f{i}-{m[1]}"',content)
  groups.append(f'<g id="frame-{i}" visibility="{"visible" if i==0 else "hidden"}">{content}<animate attributeName="visibility" calcMode="discrete" values="{";".join(vals)}" keyTimes="{times}" dur="{total}ms" repeatCount="1" fill="freeze"/></g>')
 path=f'animations/{char}/{name}.svg';write(ROOT/path,svg(''.join(groups),f'{char} {name}'))
 return {'file':path,'durationMs':total,'loop':False,'frames':refs,'worldMovement':'none','terminalMode':'body' if name=='expand' else 'face','reducedMotion':'swap-at-safe-anchor'}

for char,d in manifest.items():
 cs,ms=transition(char)
 d['clips']['expand']=make_clip(char,'expand',cs,ms)
 d['clips']['collapse']=make_clip(char,'collapse',cs[::-1],ms[::-1])
 d['presentation']={'schemaVersion':1,'modes':['face','body'],'initialMode':'face','homeMode':'face','desktopMode':'body','compactDesktop':{'enabledByDefault':False,'eligibleAfterIdleMs':45000 if char=='baymax' else 60000,'triggers':['explicitCompact','longQuietRestAtSafeAnchor'],'expandTriggers':['bodyRequiredIntent','approvedExcursion','explicitExpand'],'requireSafeAnchor':True,'allowDuringTravel':False},'enterClip':'expand','exitClip':'collapse','faceAsset':d['models']['island'],'bodyAsset':d['models']['desktop'],'transitionAnchor':[32,32],'desktopGroundAnchor':[32,55],'minimumBodyDwellMs':12000 if char=='baymax' else 18000,'autonomousExcursionCooldownMs':[180000,420000] if char=='baymax' else [120000,300000],'faceOnlyIntents':['idle','look','blink','sleepAtHome','briefReaction'],'bodyIntents':['travel','investigate','greet','pet','mediaMusic','mediaVideo','rest','celebrate']+(['hug','flower','lowBattery'] if char=='baymax' else ['glide','grapple','perch']),'expandTriggers':['approvedExcursion','deliberateFullBodyInteraction','bodyRequiredIntent'],'collapseTriggers':['homeReachedAndSettled','explicitDock'],'suspendTriggers':['disabled','screenLocked','systemSleep'],'quietPolicy':'stayFaceAtHomeUnlessExplicit','inputPolicy':'passThroughUnlessExplicitGrab','interruptPolicy':'reverseFromCurrentFrame; safetyMovesHostImmediately; hideOnSuspend','reducedMotion':'immediateModeSwapAtSafeAnchor','homeHandoff':'reserveDestinationOutsideIsland; keepOneVisibleHost; transferAtSameWorldAnchor; expandThenTravel; returnThenCollapse; dockFace'}
 write(ROOT/f'characters/{char}.json',json.dumps(d,indent=2))
# Preserve original gallery, regenerate with refined artwork and transition previews.
for d in manifest.values():
 for v in d['clips'].values():assets[v['file']]=(ROOT/v['file']).read_text()
write(ROOT/'gallery.html',page.replace('__DATA__',json.dumps(manifest)).replace('__ASSETS__',json.dumps(assets)))
# Transition contact sheet using real authored frame geometry.
parts=['<rect width="1000" height="420" fill="#f7f6f2"/>','<g font-family="system-ui,sans-serif" fill="#26282d"><text x="28" y="40" font-size="24" font-weight="650">Vorssaint / Transformations</text><text x="28" y="63" font-size="13" fill="#63666b">Face → turn → unfold → full body · reverse to dock</text>']
for j,(char,d) in enumerate(manifest.items()):
 cs,ms=transition(char);parts.append(f'<text x="28" y="{142+j*160}" font-size="17" font-weight="600">{d["name"]}</text><text x="28" y="{162+j*160}" font-size="11" fill="#686b71">{d["clips"]["expand"]["durationMs"]} ms</text>')
 for k,i in enumerate([0,2,4,7,10,12,14]):
  x=145+k*120;y=82+j*160;content=re.sub(r'id="([^"]+)"',lambda m:f'id="{char}-{i}-{m[1]}"',cs[i].xml());parts.append(f'<rect x="{x}" y="{y}" width="110" height="116" rx="9" fill="#eae8e2"/><g transform="translate({x+7} {y+2}) scale(1.5)" shape-rendering="crispEdges">{content}</g><text x="{x+55}" y="{y+108}" text-anchor="middle" font-size="11">{["Face","Turn","Side","Back","Unfold","Recover","Body"][k]}</text>')
parts.append('</g>');write(ROOT/'transformations.svg','<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 420" width="1000" height="420">'+''.join(parts)+'</svg>')
# Interactive, reversible simulator uses exact frame durations, no SMIL runtime dependency.
preview={}
for char,d in manifest.items():
 preview[char]={'definition':d,'frames':[{**f,'svg':(ROOT/f['file']).read_text()} for f in d['clips']['expand']['frames']],'expressions':{k:(ROOT/v).read_text() for k,v in d['expressions'].items()},'actions':{k:v for k,v in assets.items() if k.startswith('animations/'+char+'/')}}
html2='''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Vorssaint / Transformation lab</title><style>*{box-sizing:border-box}body{margin:0;background:#f6f5f1;color:#282a2e;font:14px system-ui,sans-serif}main{max-width:1000px;margin:auto;padding:32px 20px}h1{font-size:30px;letter-spacing:-1px;margin:0}p{color:#676b70;line-height:1.55}header{display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:14px}a{color:inherit}button,select{font:inherit;background:#fff;border:1px solid #d3d1ca;border-radius:8px;padding:9px 12px;color:#282a2e;cursor:pointer}button:hover{border-color:#777}button.primary{background:#292d34;color:white;border-color:#292d34}.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:18px;margin:24px 0}.card{background:#fff;border:1px solid #dedcd6;border-radius:16px;overflow:hidden}.card header{padding:18px}.stage{height:230px;background:#e9e7e1;position:relative;display:grid;place-items:center;overflow:hidden}.stage.dark{background:#292d34}.stage.desktop{background:#a4b3b3}.island{width:156px;height:30px;border-radius:0 0 13px 13px;background:#101115;position:absolute;top:0;left:calc(50% - 78px);display:none}.stage.desktop .island{display:block}.window{position:absolute;width:48%;height:42%;right:8%;top:32%;background:#edf0ec;border:1px solid #829294;border-radius:7px;display:none}.stage.desktop .window{display:block}.window:before{content:'•••';display:block;padding:3px 7px;background:#cbd3ce;border-radius:6px 6px 0 0;color:#727d7d}.sprite{width:192px;height:192px;image-rendering:pixelated;position:relative;z-index:2}.small .sprite{width:32px;height:32px}.status{font-size:12px;color:#696d72}.controls{display:flex;gap:7px;flex-wrap:wrap;padding:16px}.controls+.controls{padding-top:0}.progress{height:4px;background:#e1e0db}.progress div{height:100%;background:#858d95}.foot{padding:0 16px 16px;color:#686c72;font-size:12px}label{display:inline-flex;align-items:center;gap:6px}.top{display:flex;gap:10px;flex-wrap:wrap;align-items:center}</style><main><header><div><h1>Transformation lab</h1><p>Vorssaint / Pixel companions 05</p></div><a href="gallery.html">All animations ↗</a></header><p>One character, two presentation modes. Trigger an outing, return, or reverse the turn while it is playing. This simulator isolates presentation transitions; it does not implement native desktop movement.</p><div class="top"><select id="background"><option value="">Light</option><option value="dark">Dark</option><option value="desktop">Desktop</option></select><label><input type="checkbox" id="small"> 32 px preview</label><label><input type="checkbox" id="reduce"> Reduced motion</label></div><div class="cards" id="cards"></div><p>Face mode: home, idle, brief reactions. Body mode: deliberate interactions, excursions and activities. Return and settle before collapsing. An approaching cursor never waits for a transformation.</p></main><script>const DATA=__PREVIEW__;const all=[];const root=document.querySelector('#cards');function uri(svg){return 'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(svg)}function download(svg,name){const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([svg],{type:'image/svg+xml'}));a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)}for(const [id,d] of Object.entries(DATA)){const card=document.createElement('article');card.className='card';card.innerHTML=`<header><strong>${d.definition.name}</strong><span class="status">Face · Home</span></header><div class="stage"><div class="island"></div><div class="window"></div><img class="sprite" alt="${id} companion"></div><div class="progress"><div></div></div><div class="controls"><button class="primary" data-cmd="body">Explore / expand</button><button data-cmd="face">Return / collapse</button><button data-cmd="reverse">Reverse</button><button data-cmd="greet">Greet</button><button data-cmd="safety">Cursor approaching</button></div><div class="controls"><button data-cmd="exportExpand">Expand SVG</button><button data-cmd="exportCollapse">Collapse SVG</button></div><div class="foot">${d.definition.clips.expand.durationMs} ms expand · ${d.frames.length} pixel poses · reversible</div>`;root.append(card);const img=card.querySelector('img'),status=card.querySelector('.status'),bar=card.querySelector('.progress div');let index=0,target=0,timer=null,after=null,shift=false;const n=d.frames.length-1;function paint(){img.src=uri(d.frames[index].svg);bar.style.width=(100*index/n)+'%';status.textContent=index===target?(index===0?'Face · Home':'Body · Desktop'):(target===n?'Expanding':'Collapsing')+' · '+(index+1)+'/'+(n+1)}function step(){if(index===target){timer=null;paint();if(after){const cb=after;after=null;cb()}return}index+=Math.sign(target-index);paint();timer=setTimeout(step,d.frames[index].durationMs)}function request(to,cb=null){clearTimeout(timer);timer=null;after=cb;target=to;if(document.querySelector('#reduce').checked)index=target;paint();if(index===target){if(after){const f=after;after=null;f()}return}timer=setTimeout(step,d.frames[index].durationMs)}function greet(){request(n,()=>{if(document.querySelector('#reduce').checked)return;img.src=uri(d.actions['animations/'+id+'/greet.svg']);timer=setTimeout(()=>{timer=null;paint()},d.definition.clips.greet.durationMs)})}card.onclick=e=>{let cmd=e.target.dataset.cmd;if(cmd==='body'){shift=false;img.style.translate='';request(n)}if(cmd==='face'){shift=false;img.style.translate='';request(0)}if(cmd==='reverse')request(target===n?0:n);if(cmd==='greet')greet();if(cmd==='safety'){shift=!shift;img.style.translate=shift?'40px 0':'';status.textContent='Safety · host relocated';}if(cmd==='exportExpand'||cmd==='exportCollapse'){const clip=cmd==='exportExpand'?'expand':'collapse';download(d.actions['animations/'+id+'/'+clip+'.svg'],id+'-'+clip+'.svg')}};paint();all.push({request,get target(){return target},stage:card.querySelector('.stage')})}document.querySelector('#background').onchange=e=>all.forEach(v=>v.stage.className='stage '+e.target.value);document.querySelector('#small').onchange=e=>document.body.classList.toggle('small',e.target.checked);document.querySelector('#reduce').onchange=e=>{if(e.target.checked)all.forEach(v=>v.request(v.target))};</script></html>'''
write(ROOT/'studio.html',html2.replace('__PREVIEW__',json.dumps(preview)))
with (ROOT/'README.md').open('a') as f:f.write('''\n## V5 / presentation modes\nBaymax uses a wider desktop head (32 by 20 logical pixels) and larger connected eyes; the Island model is enlarged with stronger eye geometry. Batman geometry is unchanged. Both retain all V4 actions. `studio.html` is the transition lab; `gallery.html` is the complete asset gallery. `transformations.svg` is the editable contact sheet.\n\n`expand` is a 15-frame integer-grid 360-degree yaw illusion: anticipation, profile, back, reveal body, settle. `collapse` reverses exactly the same authored poses. The body appears under the head instead of replacing it with an unrelated sprite. The endpoint frames exactly equal the standalone assets. The mode policy is in `characters/*.json` under `presentation`. Presentation is orthogonal to location: an optional, off-by-default compact desktop mode allows the face to rest at a safe anchor after sustained idle or explicit compact request, then expand in place before body-required actions. This is a proposed policy, not an implemented native scheduler. Durations and dwell/cooldown defaults are proposals, not measured behavior.\n\nNative integration: keep one logical companion and one visible host; face mode is compact in the Island; reserve an unobstructed point outside the Island before beginning expansion. Handoff at a shared world-space anchor with matching displayed head size, then expand and travel. On return, settle at the staging point, collapse, then dock. Do not resize in the Island's clipped space. Keep face-only blinks and brief reactions at home; body-only intents request expansion once, queue the action, and execute after the transition. Do not collapse between successive activities. Respect dwell time and cooldowns; explicit dock bypasses dwell. If quiet mode or fullscreen policy prevents the outing, use a face expression or defer. During transition reverse the current frame index (do not restart), with generation tokens to ignore stale completions. Pointer safety moves the click-through host immediately regardless of animation state. Suspend or hide immediately on lock/disable; reset to face when resuming. Reduced Motion uses a direct swap at the safe anchor. No real world-space movement or AppKit integration is included.\n''')
# validate all files including new frames, endpoint equality and reverse order.
for f in ROOT.rglob('*.svg'):
 tree=ET.parse(f);ids=[e.attrib['id'] for e in tree.iter() if 'id' in e.attrib];assert len(ids)==len(set(ids)),f
for char,d in manifest.items():
 def artwork(path):return (ROOT/path).read_text().split('</title>',1)[1]
 a=d['clips']['expand']['frames'];b=d['clips']['collapse']['frames'];assert artwork(a[0]['file'])==artwork(d['models']['island']);assert artwork(a[-1]['file'])==artwork(d['models']['desktop']);assert [artwork(f['file']) for f in a]==[artwork(f['file']) for f in b][::-1]
 for c in d['clips'].values():assert sum(f['durationMs'] for f in c['frames'])==c['durationMs'] and all((ROOT/f['file']).exists() for f in c['frames'])
print('V5:',len(list(ROOT.rglob('*.svg'))),'SVGs; transitions verified',[(k,v['clips']['expand']['durationMs']) for k,v in manifest.items()])
