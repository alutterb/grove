"""Validate evidence before showing measured actor positions in the tracker."""
from pathlib import Path
from hashlib import sha256
from level_report import media
import json

def travelers(docs, report, run):
    root=docs.parent
    m=docs/'measurements'
    demo, patrol, studio=(m/('09-'+folder) for folder in ('demo','patrol','studio'))
    read=lambda p: json.loads(p.read_bytes())
    digest=lambda p:sha256(p.read_bytes()).hexdigest()
    manifest=read(m/'09-evidence.json')
    assert manifest['source_sha256']==report['source_sha256']
    for file,expected in manifest['files'].items():
        assert digest(root/file)==expected, file
    def passed(key,summary):
        run[key]={'passed':True,'output':json.dumps(summary,indent=2,ensure_ascii=False)}
    d=read(patrol/'study.json')
    g=read(patrol/'replay.json')
    t=d['towers']
    a=d['district']
    assert d['engine']==g['engine']=='4.8-stable (official)'
    assert d['passed'] and not d['errors'] and d['checks']>70000
    assert t['returned']==len(t['actors'])==48 and t['stats']['blocked']==0 and t['props']==1416
    guides={}
    for guide,r in t['actors'].items():
        n=r['floors']
        peak=4*(n-1)
        assert r['top']<r['returned']<=t['ticks']
        assert [r['top'],0,peak,0] in r['trace']
        assert r['trace'][-1]==[r['returned'],0,0,2]
        assert max(i[2] for i in r['trace'])==peak
        assert r['prompt'].strip() in '\n'.join(t['prompts'])
        guides[r['style']+'-'+str(n)]=dict(r,id=guide.capitalize())
    assert set(guides)=={f'{style}-{n}' for style in ['lodge','gallery','studio','workshop'] for n in range(1,13)}
    assert abs(sum(g['meters'] for g in guides.values())-t['meters'])<.1
    passed('tower_patrols',dict(actors=t['returned'],zones=48,parts=t['props'],meters=t['meters'],step_seconds=t['dt'],
        ticks=t['ticks'],world=t['sha256'],observations={k:[v['top'],v['returned'],v['meters']] for k,v in guides.items()}))
    assert g['passed'] and not g['errors'] and g['returned'] and g['saved'] and 1<g['restored_height']<3
    assert a['pack']==digest(patrol/'Morning-Shift.pck')
    assert g['props']==a['props']==8481 and g['actors']==a['actors']==81
    assert g['peak_error']<.003 and g['away']>100 and g['on_screen']>100 and g['partition']['peak']<=g['partition']['capacity']
    assert [r[1:] for r in g['legs']]==[r[1:] for r in a['stops']]==[[4,4,60],[4,4,-60],[4,0,-74],[4,4,-60],[4,4,60],[4,0,74]]
    passed('district_patrol',dict(pack_sha256=a['pack'],simulation_meters=a['meters'],exported_game=g))
    log=(studio/'checks.log').read_text()
    assert '56 checks, 0 failures' in log and 'ERROR:' not in log
    ui={p.stem:media(p) for p in sorted(studio.glob('*.webp'))}
    assert set(ui)=={'climb','bridge','close','below','target','blocked','schedule'}
    passed('travel_inspector',dict(execution=log,views=list(ui)))
    src=root/'examples/travel/lantern_exchange.txt'
    build,sim,gl,bell=(read(demo/(name+'.json')) for name in ('build','headless','rendered','bell'))
    for data in (build,sim,gl,bell):
        assert data['passed'] and not data['errors'] and data['title']=='Lantern Exchange'
    assert build['pack']==digest(demo/'Lantern-Exchange.pck') and build['source']==digest(src)
    assert build['json']==digest(demo/'Lantern-Exchange.json')
    assert bell['events']['finish']['goals']['at_dusk']==1 and not bell['airborne_ticks']
    assert sim['ticks']==gl['ticks']==1860 and gl['draws']>450
    assert len(sim['trace'])==len(gl['trace'])==465
    for x,y in zip(sim['trace'],gl['trace']):
        assert x[0]==y[0] and x[2:]==y[2:]
    for trace in (gl,sim):
        assert trace['missed_rays']==0 and trace['vertical_gap_m']==4 and trace['min_horizontal_gap_m']<.001
        assert trace['max_support_error_m']<.002 and trace['max_model_drift_m']<.002
        assert trace['events']['crossing']['ari']==[0,4,0] and trace['events']['crossing']['neri']==[0,0,0]
    passed('lantern_exchange',dict(build=build,keyboard=bell,matched_samples=len(gl['trace']),rays_per_run=2*gl['ticks'],
        observed={k:v for k,v in gl.items() if k!='trace'}))
    payload=dict(ui=ui,guides=guides,step=t['dt'],recipe=src.read_text(),checks=src.with_suffix('.checks.txt').read_text(),
        district=a['source'],legs=g['legs'],trace=gl['trace'],events=gl['events'],poster=media(demo/'lantern-exchange.webp'),
        film=media(demo/'lantern-exchange.webm'))
    encoded=json.dumps(payload,separators=(',',':'),ensure_ascii=False).replace('<',r'\u003c')
    return Path(__file__).with_name('travel_view.html').read_text().replace('PAYLOAD_09',encoded)
