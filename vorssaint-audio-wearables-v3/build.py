from pathlib import Path
import xml.etree.ElementTree as E, json, zipfile, io, copy, math, base64
import cairosvg
from PIL import Image
R=Path(__file__).resolve().parent; D=R.parent
NS='http://www.w3.org/2000/svg'; E.register_namespace('',NS)
def tag(t):return '{'+NS+'}'+t
def node(t,**a):return E.Element(tag(t),{k.replace('_','-'):str(v) for k,v in a.items()})
def rect(x,y,w,h,c):return node('rect',x=x,y=y,width=w,height=h,fill=c)
def path(d,c,**kw):return node('path',d=d,fill=c,**kw)
def svg(w,h,pixel=True):return node('svg',viewBox=f'0 0 {w} {h}',width=w,height=h,shape_rendering='crispEdges' if pixel else 'geometricPrecision')
def group(id):return node('g',id=id)
def write(p,r):
 p=R/p;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(E.tostring(r,encoding='utf-8',xml_declaration=True))
def bbox(g,w,h):
 s=svg(w,h);s.append(copy.deepcopy(g));return Image.open(io.BytesIO(cairosvg.svg2png(bytestring=E.tostring(s),output_width=w,output_height=h))).getbbox()
def read_v5(p):return E.parse(R/'source-inputs'/p).getroot()
# Pixel headphones: rear headband, foreground cups. Rounded step geometry, no gradients.
# All positions in the artwork's native viewBox. Side/back turn uses actual yaw metadata.
PALETTE={'baymax':('#30343c','#707d89','#a9bec5'),'batman':('#1b2029','#596574','#c6a36a'),'claude':('#35323b','#645f76','#b0a5ce'),'default':('#343941','#737f8d','#b1c1d0')}
DEFAULT_COLORS={'baymax':'#D92C2C','batman':'#FFFFFF','claude':'#7A4DFF','default':'#000000'}
def rgb(s):return [int(s[i:i+2],16) for i in (1,3,5)]
def colors(hex):
    v=rgb(hex); light=(.2126*v[0]+.7152*v[1]+.0722*v[2])>=140
    contrast='#252830' if light else '#E1E4E8'
    # Detail shifts only; primary geometry is always the exact chosen color.
    target=0 if light else 255
    detail='#'+''.join(f'{math.floor(n*.77+target*.23+.5):02X}' for n in v)
    return {'primary':hex.upper(),'contrast':contrast,'detail':detail}
def mark_tint(part,c,kind):
    palette=colors(DEFAULT_COLORS[c]); old=PALETTE[c]
    lookup={old[0]:'primary',old[1]:'detail',old[2]:'contrast'}
    if c=='default':lookup={'#343941':'primary','#737f8d':'detail','#8193a0':'detail'}
    for n in part.iter():
        for a in ['fill','stroke']:
            role=n.get('data-tint-'+a)
            if role is None and kind=='headphones':role=lookup.get(n.get(a))
            if role:n.set('data-tint-'+a,role);n.set(a,palette[role])
def role(n,attr,value):n.set('data-tint-'+attr,value);return n
def smooth_earphones(c,b,w,h,angle=0,stage=4):
    # One continuous quadratic cable family for all four characters. Only fit varies.
    rear=group('audio-wearable-rear');front=group('audio-wearable-front')
    front.set('shape-rendering','geometricPrecision')
    if not stage:return rear,front
    l,t,r,bot=b; bw=r-l;bh=bot-t;cx=(l+r)/2
    k=w/64; lift=(4-stage)*1.7*k
    side=abs(math.cos(math.radians(angle)))<.35
    ew=min(7.2*k,max(3.3*k,bw*.12));eh=min(7.8*k,max(4.8*k,bh*.22));stemw=max(1.8*k,ew*.43);stemh=3.3*k
    # Profile views show one visible bud. Keep within original viewBox and do not alter anchors.
    y=t+bh*(.61 if c=='batman' else .53)-lift
    if c=='claude':y=t+bh*.44-lift
    y=max(1*k,min(h-eh-stemh-5*k,y))
    leads=[]; parts=[]
    for i,edge in enumerate([l,r]):
        if side and i!=(0 if angle%360<180 else 1):continue
        if stage==1 and i==1:continue
        x=max(1*k,min(w-ew-1*k,edge-ew/2+(-1 if i==0 else 1)*(4-stage)*.5*k))
        sx=x+(ew-stemw if i==0 else 0); sy=y+eh-1*k
        # Rounded earpiece and stem, shared design with vector default.
        shell=node('rect',x=round(x,3),y=round(y,3),width=round(ew,3),height=round(eh,3),rx=round(ew*.4,3),fill='none',stroke='none',stroke_width=.5*k)
        parts.append(role(role(shell,'fill','primary'),'stroke','contrast'))
        stem=node('rect',x=round(sx,3),y=round(sy,3),width=round(stemw,3),height=round(stemh,3),rx=.6*k,fill='none',stroke='none',stroke_width=.4*k)
        parts.append(role(role(stem,'fill','primary'),'stroke','contrast'))
        leads.append((sx+stemw/2,sy+stemh-.3*k))
    if leads:
        # Exactly the same smooth Q-style Y silhouette in every renderer. Shorten tails on compact frames.
        end=max(p[1] for p in leads)
        jx=cx if len(leads)>1 else (leads[0][0]+cx)/2
        jy=min(h-4.5*k,max(end+3.1*k,min(bot+4.5*k,end+15*k)))
        jy=max(end+.8*k,jy); ty=min(h-1.3*k,jy+4*k)
        cable=group('wired-earphone-cables');cable.set('shape-rendering','geometricPrecision')
        def wire(d):
            for role_name,sw in [('contrast',2.0*k),('primary',1.25*k)]:
                cable.append(role(node('path',d=d,fill='none',stroke='none',stroke_width=round(sw,3),stroke_linecap='round',stroke_linejoin='round'),'stroke',role_name))
        for sx,sy in leads:
            wire(f'M{sx:.3f} {sy:.3f} Q{sx:.3f} {jy-1.8*k:.3f} {jx:.3f} {jy:.3f}')
        wire(f'M{jx:.3f} {jy:.3f} Q{jx:.3f} {(jy+ty)/2:.3f} {jx-.5*k:.3f} {ty:.3f}')
        front.append(cable)
    for n in parts:front.append(n)
    return rear,front
def layers(c,kind,b,w,h,angle=0,stage=4):
 l,t,r,bot=b; bw=r-l; bh=bot-t; cx=round((l+r)/2); col,mid,accent=PALETTE[c]; rear=group('audio-wearable-rear'); front=group('audio-wearable-front')
 if stage==0:return rear,front
 u=4 if c=='claude' else 1
 def q(v):return round(v/u)*u
 def clamp(v,lo,hi):return max(lo,min(hi,v))
 side=abs(math.cos(math.radians(angle)))<.35
 back=math.cos(math.radians(angle))<-.35
 # vertical headphone fit adjusted for Batman's tall cowl ears
 top=max(0,q(t-(4 if c!='claude' else 8)))
 if c=='batman':top=max(0,q(t+3))
 y=q(t+bh*(.62 if c=='batman' else .52)); cupw=q(max(5,bw*.14)); cuph=q(max(7,bh*.34)); cupw=max(u*2,cupw); cuph=max(u*2,cuph)
 if c=='claude':cupw=12; cuph=20; y=64
 if kind=='wiredEarphones':return smooth_earphones(c,b,w,h,angle,stage)
 # Cups straddle the side of the head, with band routed behind cowl ears.
 xL=clamp(q(l-cupw*.65),0,w-cupw); xR=clamp(q(r-cupw*.35),0,w-cupw)
 yy=clamp(q(y-cuph/2),0,h-cuph); lift=(4-stage)*u
 yy=max(0,yy-lift); top=max(0,top-lift)
 if stage>=2 and not side:
  left=xL+cupw//2; right=xR+cupw//2; d=max(u,q((right-left)*.17)); thick=2*u if c=='claude' else max(2,q(bw*.065))
  # Connected stepped arch, each horizontal section meets the next vertical one.
  left=q(left);right=q(right);d=max(u,q(d));thick=max(u,q(thick));k=max(u,q(d/2));
  levels=[(left,top+d),(left+k,top+k),(left+d,top),(right-d,top),(right-k,top+k),(right,top+d)]
  # Build a single stepped band from vertical and horizontal rectangles, with overlaps at corners.
  for (xx,yyy),(nx,ny) in zip(levels,levels[1:]):
   rear.append(rect(xx,min(yyy,ny),thick,abs(ny-yyy)+thick,col));rear.append(rect(xx,ny,max(thick,nx-xx+thick),thick,col))
  for xx in [left,right]:rear.append(rect(xx,top+d,thick,max(thick,yy-top-d+thick),col))
  if right-left>2*d+2*u:rear.append(rect(left+d+u,top,right-left-2*d-u,u,mid))
 for i,x in enumerate([xL,xR]):
  if side and i!=(0 if angle%360<180 else 1):continue
  if stage==1 and i==1:continue
  xx=x if stage>=3 else clamp(x+(-u if i==0 else u),0,w-cupw)
  # side profile cups overlap head edge; rear-facing turn still has both cups
  cw=cupw; ch=cuph; step=u
  front.append(path(f'M{xx+step} {yy}H{xx+cw-step}V{yy+step}H{xx+cw}V{yy+ch-step}H{xx+cw-step}V{yy+ch}H{xx+step}V{yy+ch-step}H{xx}V{yy+step}H{xx+step}Z',col))
  if cw>2*u and ch>2*u:front.append(rect(xx+u,yy+u,cw-2*u,ch-2*u,mid));front.append(rect(xx+u,yy+u,cw-2*u,u,accent))
 return rear,front
# For the legacy native mascot use a smooth overlay, relative to the live body bounds.
def legacy(kind,stage=4):
 rear=group('audio-wearable-rear');front=group('audio-wearable-front')
 if not stage:return rear,front
 dy=(4-stage)*2
 if kind=='headphones':
  if stage>=2:rear.append(node('path',d='M10 31 V26 A22 22 0 0 1 54 26 V31',fill='none',stroke='#343941',stroke_width=4,stroke_linecap='round',transform=f'translate(0 {-dy})'));rear.append(node('path',d='M15 18 A21 21 0 0 1 49 18',fill='none',stroke='#737f8d',stroke_width=1.4,stroke_linecap='round',transform=f'translate(0 {-dy})'))
  for i,x in enumerate([6,50]):
   if stage==1 and i==1:continue
   front.append(node('rect',x=x,y=26-dy,width=8,height=16,rx=3,fill='#343941'));front.append(node('rect',x=x+2,y=29-dy,width=4,height=10,rx=2,fill='#8193a0'))
 else:return smooth_earphones('default',(10,10,54,54),64,64,stage=stage)
 return rear,front
def legacy_base():
 s=svg(64,64,False); g=group('body');g.append(node('circle',cx=32,cy=32,r=22,fill='#eeefec'));g.append(node('rect',x=23,y=27,width=5,height=10,rx=2.5,fill='#202126'));g.append(node('rect',x=36,y=27,width=5,height=10,rx=2.5,fill='#202126'));s.append(g);return s

def compose(base,c,kind,stage=4,angle=0):
 r=copy.deepcopy(base); w,h=map(int,r.get('viewBox').split()[2:]); target='head' if c=='baymax' else 'cowl' if c=='batman' else 'body'; g=next((g for g in r.iter() if g.get('id')==target),None)
 if g is None:return r,None
 if c=='default':rear,front=legacy(kind,stage)
 else:
  b=(28,44,100,96) if c=='claude' else bbox(g,w,h);rear,front=layers(c,kind,b,w,h,angle,stage)
 for part in (rear,front):mark_tint(part,c,kind)
 if c=='claude':
  # Inside body transform, following the articulated body, not world coordinates.
  holder=g
  for _ in range(4):holder=next(x for x in holder if x.tag==tag('g'))
  # front/back relative to body art, preserve eye child ordering.
  holder.insert(0,rear);holder.append(front)
 else:
  i=list(r).index(g);r.insert(i,rear);r.insert(i+2,front)
 return r,(rear,front)

def animated(frames,durations,w,h,loop=False):
 s=svg(w,h,frames[0].get('shape-rendering')!='geometricPrecision');total=sum(durations);elapsed=0
 for i,(f,ms) in enumerate(zip(frames,durations)):
  g=node('g',id=f'frame-{i}',visibility='visible' if i==0 else 'hidden')
  for ch in f:
   if ch.tag==tag('title'):continue
   x=copy.deepcopy(ch)
   for sub in x.iter():
    if 'id'in sub.attrib:sub.set('id',f'f{i}-{sub.get("id")}')
   g.append(x)
  # discrete visibility across one timeline, final pose held on one-shot
  start=elapsed/total;end=(elapsed+ms)/total; elapsed+=ms
  vals=[];times=[]
  if i>0:vals.append('hidden');times.append(0)
  vals.append('visible');times.append(start)
  if i<len(frames)-1:vals.append('hidden');times.append(end)
  vals.append('visible' if i==len(frames)-1 else 'hidden');times.append(1)
  g.append(node('animate',attributeName='visibility',calcMode='discrete',values=';'.join(vals),keyTimes=';'.join(f'{v:.8f}' for v in times),dur=f'{total}ms',repeatCount='indefinite' if loop else '1',fill='freeze'));s.append(g)
 return s

manifest={'schemaVersion':3,'accessoryKinds':['none','headphones','wiredEarphones'],'purpose':'audio wearable additive layer; no changes to original character packs','style':{'defaultColors':DEFAULT_COLORS,'customColorScope':'perCharacterSharedAcrossKinds','colorMode':['characterDefault','custom'],'tintRoles':{'primary':'exact opaque sRGB hex','contrast':'#252830 if weighted RGB >= 140 else #E1E4E8','detail':'77% primary plus 23% black if weighted RGB >= 140 else white, round each channel'},'roleAttributes':['data-tint-fill','data-tint-stroke'],'smoothCableRendering':'geometricPrecision for every character','deviceClassificationIndependent':True},'characters':{},'connectFrameDurationsMs':[90,85,85,90,150],'disconnectFrameDurationsMs':[100,90,85,85,90],'policy':{'activeOutputOnly':True,'musicIndependent':True,'doNotForceBody':True,'hideDuringSleepIfNoSafeHeadAnchor':True,'reducedMotion':'instant','preserveAcrossHandoff':True}}
previews=[]
for c in ['baymax','batman','claude','default']:
 forms=['face','body'] if c in ('baymax','batman') else ['single']; info={};manifest['characters'][c]=info
 for form in forms:
  base=read_v5(f'models/{c}-'+('island' if form=='face' else 'desktop')+'.svg') if c in ('baymax','batman') else read_v5('models/claude.svg') if c=='claude' else legacy_base()
  w,h=map(int,base.get('viewBox').split()[2:]); fi={};info[form]=fi
  for kind in ['headphones','wiredEarphones']:
   stem=f'{c}/{form}/{kind}'; comp,parts=compose(base,c,kind);p=f'wearing/{stem}.svg';write(p,comp);previews.append((c,form,kind,p));
   # rear/front exported independently for runtime attachment and z-order
   for name,part in zip(['rear','front'],parts):
    a=svg(w,h,c!='default');a.append(copy.deepcopy(part));write(f'overlays/{stem}-{name}.svg',a)
   frames=[]; fpaths=[]
   for i in range(5):
    f,_=compose(base,c,kind,i);frames.append(f);p2=f'frames/{stem}/connect/{i:02}.svg';write(p2,f);fpaths.append(p2)
   write(f'animations/{stem}/connect.svg',animated(frames,manifest['connectFrameDurationsMs'],w,h));write(f'animations/{stem}/disconnect.svg',animated(frames[::-1],manifest['disconnectFrameDurationsMs'],w,h))
   fi[kind]={'wearing':p,'rear':f'overlays/{stem}-rear.svg','front':f'overlays/{stem}-front.svg','connectFrames':fpaths,'disconnectFrames':fpaths[::-1],'connect':f'animations/{stem}/connect.svg','disconnect':f'animations/{stem}/disconnect.svg'}
 # all approved frames incl spin, walk, music etc, preserving timing, no head => explicit hide fallback
 if c in ('baymax','batman'):
  config=json.loads((R/'source-inputs'/f'characters/{c}.json').read_text()); info['clips']={}
  for clip,data in config['clips'].items():
   if clip=='collapse':continue
   ci={}; info['clips'][clip]=ci
   for kind in ['headphones','wiredEarphones']:
    fpaths=[];fs=[];ds=[];hidden=[]
    for i,f in enumerate(data['frames']):
     base=read_v5(f['file']);comp,parts=compose(base,c,kind,angle=f.get('angleDeg',0)); p=f'activity-frames/{c}/{kind}/{clip}/{i:02}.svg';write(p,comp);fs.append(comp);ds.append(f['durationMs']);fpaths.append(p)
     if parts is None:hidden.append(i)
    p=f'activity-animations/{c}/{kind}/{clip}.svg';write(p,animated(fs,ds,64,64,data['loop']));ci[kind]={'frames':fpaths,'durationsMs':ds,'hiddenAccessoryFrames':hidden,'preview':p,'loop':data['loop']}
    if clip=='expand':
     p=f'activity-animations/{c}/{kind}/collapse.svg';write(p,animated(fs[::-1],ds[::-1],64,64));info['clips'].setdefault('collapse',{})[kind]={'frames':fpaths[::-1],'durationsMs':ds[::-1],'preview':p,'loop':False,'hiddenAccessoryFrames':[len(fs)-1-i for i in hidden]}
(R/'manifest.json').write_text(json.dumps(manifest,indent=2))
# Self-contained interactive SVG gallery with live role-based tinting.
html=['<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Vorssaint / Audio wearables</title><style>*{box-sizing:border-box}body{font:15px system-ui;background:#f4f2ee;color:#24252a;margin:0;padding:28px}main{max-width:1100px;margin:auto}h1{font-size:34px;letter-spacing:-1.3px;margin:8px 0}h2{font-size:21px;margin:0}p,small{color:#65666b}section{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:12px}.tile{background:#fff;border:1px solid #e1dfda;border-radius:16px;padding:14px;text-align:center}.tile img{width:100%;height:144px;object-fit:contain}.tile small{display:block;margin:4px}.controls{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:26px 0 12px}.controls h2{margin-right:auto}button,select{background:#fff;color:#24252a;border:1px solid #d8d7d4;padding:7px 10px;border-radius:8px;cursor:pointer;margin:3px;font:inherit;font-size:12px}button:hover{border-color:#666}input[type=color]{width:39px;height:32px;padding:2px;border:1px solid #aaa;border-radius:7px;background:transparent}body.dark{background:#181a1e;color:#eee}body.dark .tile{background:#282b31;border-color:#41434a}body.dark p,body.dark small{color:#bfc2c7}body.dark button,body.dark select{background:#30333a;color:#eee;border-color:#4f535a}output{font:12px monospace}header{padding-bottom:8px;border-bottom:1px solid #aaa5}</style><main><header><small>VORSSAINT / CHARACTER SYSTEM / 03</small><h1>Audio wearables</h1><p>One curved earphone design, four personalities. Change the tint without changing the character.</p><button onclick="document.body.classList.toggle(\'dark\')">Light / dark</button><label> Preview size <select onchange="document.querySelectorAll(\'.tile img\').forEach(i=>{i.style.height=this.value+\'px\'})"><option>144</option><option>64</option><option>32</option></select></label></header>']
def uri(p):return 'data:image/svg+xml;base64,'+base64.b64encode((R/p).read_bytes()).decode()
for c in ['baymax','batman','claude','default']:
 html.append(f'<div class="controls" data-character="{c}"><h2>{c.title()}</h2><label>Color <select class="mode" onchange="changeMode(this)"><option value="default">Character default</option><option value="custom">Custom</option></select></label><input aria-label="Custom accessory color" type="color" value="{DEFAULT_COLORS[c]}" disabled oninput="changeColor(this)"><output>{DEFAULT_COLORS[c]}</output><button onclick="resetColor(this)">Reset</button></div><section id="{c}">')
 for cc,form,kind,p in previews:
  if cc!=c:continue
  info=manifest['characters'][c][form][kind]; sources={k:uri(info[k]) for k in ['wearing','connect','disconnect']}
  if c in ('baymax','batman'):sources['expand']=uri(manifest['characters'][c]['clips']['expand'][kind]['preview']);sources['collapse']=uri(manifest['characters'][c]['clips']['collapse'][kind]['preview']);sources['music']=uri(manifest['characters'][c]['clips']['music'][kind]['preview'])
  at=' '.join(f'data-{k}="{v}"' for k,v in sources.items());buttons=''.join(f'<button onclick="play(this,\'{k}\')">{k.title()}</button>' for k in sources)
  label='Wired earphones' if kind=='wiredEarphones' else 'Headphones'
  html.append(f'<div class="tile" data-c="{c}" data-playing="wearing" {at}><img src="{sources["wearing"]}" alt="{c} {form} {label}"><b>{label}</b><small>{form.title()} form</small>{buttons}<button onclick="exportSVG(this)">Export SVG</button></div>')
 html.append('</section>')
html.append("<script>const defaults="+json.dumps(DEFAULT_COLORS)+"; const custom={};"+'''function palette(hex){let v=hex.match(/[0-9a-f]{2}/gi).map(x=>parseInt(x,16)),light=.2126*v[0]+.7152*v[1]+.0722*v[2]>=140;return {primary:hex.toUpperCase(),contrast:light?'#252830':'#E1E4E8',detail:'#'+v.map(n=>Math.round(n*.77+(light?0:255)*.23).toString(16).padStart(2,'0')).join('').toUpperCase()}}
function tint(t,k){let raw=atob(t.dataset[k].split(',')[1]);let doc=new DOMParser().parseFromString(raw,'image/svg+xml'),p=palette(custom[t.dataset.c]||defaults[t.dataset.c]);for(let n of doc.querySelectorAll('[data-tint-fill],[data-tint-stroke]'))for(let a of ['fill','stroke']){let role=n.getAttribute('data-tint-'+a);if(role)n.setAttribute(a,p[role])}return new XMLSerializer().serializeToString(doc)}
function render(t,k){t.dataset.playing=k;let old=t._url;let url=URL.createObjectURL(new Blob([tint(t,k)],{type:'image/svg+xml'}));t._url=url;t.querySelector('img').src=url;if(old)URL.revokeObjectURL(old)}
function play(b,k){render(b.closest('.tile'),k)}
function refresh(c){let p=document.querySelector('[data-character="'+c+'"]');p.querySelector('output').value=(custom[c]||defaults[c]).toUpperCase();document.querySelectorAll('#'+c+' .tile').forEach(t=>render(t,'wearing'))}
function changeMode(s){let p=s.closest('.controls'),c=p.dataset.character,i=p.querySelector('input');i.disabled=s.value!=='custom';if(i.disabled)delete custom[c];else custom[c]=i.value;refresh(c)}
function changeColor(i){custom[i.closest('.controls').dataset.character]=i.value;refresh(i.closest('.controls').dataset.character)}
function resetColor(b){let p=b.closest('.controls'),c=p.dataset.character;delete custom[c];p.querySelector('input').value=defaults[c];p.querySelector('input').disabled=true;p.querySelector('select').value='default';refresh(c)}
function exportSVG(b){let t=b.closest('.tile'),a=document.createElement('a'),u=URL.createObjectURL(new Blob([tint(t,t.dataset.playing)],{type:'image/svg+xml'}));a.href=u;a.download=t.dataset.c+'-'+t.dataset.playing+'.svg';a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)}
</script></main></html>''');(R/'studio.html').write_text(''.join(html))
# static contact sheet SVG; embed individual SVG groups without rasterization
sheet=svg(1000,800,False);sheet.append(rect(0,0,1000,800,'#f3f1ed')); title=node('text',x=35,y=48,fill='#292b30',font_size=28,font_family='sans-serif',font_weight='bold');title.text='Vorssaint / audio wearables';sheet.append(title)
for i,(c,form,kind,p) in enumerate(previews):
 x=30+(i%4)*245;y=78+(i//4)*230;sheet.append(node('rect',x=x,y=y,width=220,height=210,rx=15,fill='#ffffff',stroke='#dedbd5'))
 b=E.parse(R/p).getroot();w,h=map(int,b.get('viewBox').split()[2:]);scale= min(150/w,150/h);g=node('g',transform=f'translate({x+(220-w*scale)/2} {y+12}) scale({scale})');g.set('shape-rendering',b.get('shape-rendering','crispEdges'))
 for ch in b:
  for n in ch.iter():
   if 'id'in n.attrib:n.set('id',f'preview{i}-{n.get("id")}')
  g.append(ch)
 sheet.append(g);t=node('text',x=x+110,y=y+184,text_anchor='middle',font_family='sans-serif',font_size=14,font_weight='bold',fill='#25282c');t.text=f'{c.title()} · {form}';sheet.append(t);t=node('text',x=x+110,y=y+201,text_anchor='middle',font_family='sans-serif',font_size=11,fill='#6b6c70');t.text='Wired earphones' if kind=='wiredEarphones' else 'Headphones';sheet.append(t)
write('lineup.svg',sheet)
print('svg count',len(list(R.rglob('*.svg'))))
