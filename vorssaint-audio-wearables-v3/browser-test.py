from playwright.sync_api import sync_playwright
from pathlib import Path
from xml.etree import ElementTree as E
R=Path(__file__).resolve().parent
with sync_playwright() as p:
 b=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox','--allow-file-access-from-files'],headless=True)
 page=b.new_page(accept_downloads=True);errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
 page.set_content((R/'studio.html').read_text(),wait_until='load',timeout=15000)
 assert page.locator('.tile').count()==12
 for c in ['baymax','batman','claude','default']:
  control=page.locator(f'[data-character="{c}"]');control.locator('select').select_option('custom');control.locator('input').fill('#249b87');control.locator('input').dispatch_event('input');assert control.locator('output').inner_text().upper()=='#249B87'
  for t in page.locator('#'+c+' .tile').all():
   # compare custom SVG to default: only tagged attributes may change.
   raw= t.evaluate('(t)=>atob(t.dataset.wearing.split(",")[1])'); tinted=t.evaluate('(t)=>tint(t,"wearing")'); a=E.fromstring(raw);d=E.fromstring(tinted)
   for x,y in zip(a.iter(),d.iter()):
    assert x.tag==y.tag
    for k,v in x.attrib.items():
     if k in ('fill','stroke') and x.get('data-tint-'+k):
      if x.get('data-tint-'+k)=='primary':assert y.get(k)=='#249B87'
     else:assert y.get(k)==v,(c,k,v,y.get(k))
   t.get_by_role('button',name='Connect',exact=True).click(); assert t.get_attribute('data-playing')=='connect'; assert '#249B87' in t.evaluate('(t)=>tint(t,"connect")')
   t.get_by_role('button',name='Disconnect',exact=True).click();assert t.get_attribute('data-playing')=='disconnect'
   if c in ('baymax','batman'):
    t.get_by_role('button',name='Expand',exact=True).click();assert '#249B87' in t.evaluate('(t)=>tint(t,"expand")')
    t.get_by_role('button',name='Collapse',exact=True).click()
  control.get_by_role('button',name='Reset').click();assert control.locator('select').input_value()=='default';assert control.locator('input').is_disabled()
 page.get_by_role('button',name='Light / dark').click();assert page.locator('body').get_attribute('class')=='dark'
 tile=page.locator('.tile').first
 with page.expect_download(timeout=10000) as dl: tile.get_by_role('button',name='Export SVG').click()
 E.parse(dl.value.path());assert not errors,errors
 b.close()
print('PASS: Chromium HTML-content gallery: 12 tiles, all four per-character custom colors, static/animated tint, exact untagged artwork preservation, connect/disconnect, both transformations, reset, theme, SVG export; no page errors.')
