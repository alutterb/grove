"""Render the component workbench from validated release evidence, without a server."""
from base64 import b64encode
from hashlib import sha256
import json


def digest(p):
    return sha256(p.read_bytes()).hexdigest()


def media(p):
    mime='video/webm' if p.suffix=='.webm' else 'image/webp'
    return 'data:'+mime+';base64,'+b64encode(p.read_bytes()).decode()


def components(docs, engine, results):
    d=docs/'measurements'
    m=d/'07-media'
    g=d/'07-games'
    root=docs.parent
    data=json.loads((d/'07-extensions.json').read_bytes())
    assert data['source_sha256']==engine['source_sha256'] and data['engine']==engine['engine']
    for path,h in data['files'].items():
        assert digest(root/path)==h,path
    records=data['results']
    assert len(records)==6
    for key, row in records.items():
        assert row['passed'] and row['checks']>0 and not row.get('failures') and not row.get('errors')
        results[key]={'passed':True,'output':json.dumps(row,indent=2,ensure_ascii=False)}
    lab=records['component_lab']
    assert lab['checks']==83 and lab['assertions']==6 and lab['draws']==758 and 'expected' in lab['rejected']
    assert lab['charged']['components']['trial']['uses']==3 and lab['tuned']['components']['trial']['uses']==5
    assert lab['charged']['flags']['ready'] and lab['tuned']['flags']['ready']
    assert len(lab['frames'])==11 and all(lab['events'][key]+12==frame for key,frame in lab['frames'].items())
    art=records['component_gallery']
    pix=art['pixels']
    assert pix['passed'] and pix['checks']>=72 and pix['stable_neighbor']==pix['raised_green']==pix['initial_red']==pix['samples']==2940
    assert art['draws']==199 and set(art['inputs'])==set(art['programs'])=={'Flare','Tide','Prism'}
    src=root/'examples/components'
    orrery=records['component_orrery']
    garden=records['component_garden']
    for r in (orrery,garden):
        assert r['build']['passed'] and r['headless']['passed'] and r['ticks']==r['headless']['ticks']
        for key,val in r['events'].items():
            assert all(v==r['headless']['events'][key][k] for k,v in val.items() if k!='draw')
    assert orrery['checks']==30 and orrery['build']['bindings']==7 and orrery['pages']['evictions']==6
    assert orrery['build']['source']==digest(src/'orrery.txt') and orrery['build']['world']==digest(g/'Orrery.json')
    assert orrery['build']['pack']==digest(g/'Orrery.pck')
    o=orrery['events']
    assert o['aligned']['open'] and o['aligned']['uses']==3 and o['dawn']['zone']=='dawn'
    assert o['decay']['energy']<o['first']['energy']<o['second']['energy']<o['aligned']['energy']
    b=garden['build']
    assert garden['checks']==27 and b['tests']==6 and b['flowers']==7
    assert b['pack_sha256']==digest(g/'Borrowed-Sun.pck') and b['json_sha256']==digest(g/'Borrowed-Sun.json')
    assert b['source_sha256']==digest(src/'garden.txt') and b['probe_sha256']==digest(d/'garden_trial.gd')
    j=garden['events']
    assert j['pollinate']['flags']['moonlight'] and not j['sun']['flags']['moonlight']
    assert list(j['full']['bloom'].values())==[1]*7
    dials=records['component_dials']
    assert dials['path']==['components.orrery','flags.aligned','props.daybreak']
    assert dials['images']==46 and len(dials['runs'])==9
    assert [len(r['samples'])-1 for r in dials['runs']]==[4,5,12,3,3,4,2,2,2]
    assert [r['changed'] for r in dials['shapes']]==[['sun'],['star','sun']]
    assert dials['precision']['before'].startswith('Stopped') and dials['precision']['after'].startswith('Passed')
    for r in dials['runs']:
        assert r['samples'][-1]['open'] and not any(t['open'] for t in r['samples'][:-1])
        for t in r['samples']:
            assert digest(m/t['image'])==t['sha256']
    live=json.loads((d/'07-models.json').read_bytes())
    for path,h in live['scripts'].items():
        saved=docs/'history/CP07'/(path+'.txt')
        assert digest(saved if saved.exists() else root/path)==h,path
    assert live['unchanged'] and len(live['trials'])==6
    assert sum(len(t['attempts']) for t in live['trials'])==live['requests']==8
    assert sum('definition' in t for t in live['trials'])==live['proposals']==4
    assert sum(t['matched'] for t in live['trials'])==live['matched']==2
    delivery=records['component_delivery']
    assert len(delivery['studies'])==2 and delivery['checks']==12843
    for a in delivery['studies']:
        trial=next(t for t in live['trials'] if t['task']=='counter' and t['model']==a['model'])
        assert sha256(trial['attempts'][-1]['raw'].encode()).hexdigest()==a['reply']
        assert a['instances']==256 and a['affected']==1 and a['shared']==255 and a['actions']==3072
        assert '48' in a['rejected'] and trial['matched']
    assets={'garden':(src/'garden.txt').read_text(),'orrery':(src/'orrery.txt').read_text()}
    for k,h in art['inputs'].items():
        p=d/f'07-{k}.txt'
        assert digest(p)==h
        assets[k]=p.read_text()
    assets['relay']=(docs/'COMPONENT_ENGLISH.md').read_text().split('```text\n')[1].split('```')[0]
    settings=dict(dials=dials,assets=assets,models=live['trials'],lab=lab['frames'],
                  stills={p.name:media(p) for p in sorted(m.glob('*.webp'))},
                  clips={p.stem:media(p) for p in sorted(m.glob('*.webm'))},
                  cover=media(d/'07-shader-study.webp'))
    return (d/'component_inspector.html').read_text().replace('<!--component-data-->',json.dumps(settings,separators=(',',':')).replace('<','\\u003c'))

