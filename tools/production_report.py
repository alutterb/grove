"""Validate the production studies and assemble a portable, offline inspector."""
from base64 import b64encode
from hashlib import sha256
import json


def digest(p):
    return sha256(p.read_bytes()).hexdigest()


def embed(p, mime='image/webp'):
    return 'data:'+mime+';base64,'+b64encode(p.read_bytes()).decode()


def production(docs, report, results):
    d = docs/'measurements'
    base = d/'06-production'

    def study(label, key, count):
        row = json.loads((d/f'06-{label}.json').read_bytes())
        assert row['engine'] == report['engine'] and row['source_sha256'] == report['source_sha256']
        assert row['passed'] and not row.get('errors') and not row.get('failures') and row['checks'] >= count
        for path, expected in row['scripts'].items():
            archive=docs/'history/CP06'/(path+'.txt')
            assert digest(archive if archive.exists() else docs.parent/path)==expected,path
        results[key] = dict(passed=True, output=json.dumps(row, indent=2, ensure_ascii=False))
        return row

    author = study('world','long_world',3780)
    play = study('play','long_play',66196)
    walk = study('walk','long_walk',57)
    ui = study('studio','continuity_studio',57)
    review = study('review','production_review',82)
    assert author['commits'] == author['reopens'] == len(author['steps']) == 53
    assert author['instructions'] == sum(s['instructions'] for s in author['steps']) == 6331
    assert author['operations'] == sum(s['operations'] for s in author['steps']) == 6643
    assert author['undos'] == author['redos'] == 24 and author['revisions'] == 48
    scripts = []
    for i, s in enumerate(author['steps'], 1):
        p = base/s['file']
        assert p.parent == base/'steps' and p.name.startswith(f'{i:03}-') and digest(p)==s['sha256']
        scripts.append([p.stem, p.read_text().strip()])
    assert author['unchanged_records']==2476 and author['changed_records']==894
    assert author['records']==3370 and author['choices']==480 and author['props']==2647
    assert author['zones']==play['zones']==243 and author['actors']==240
    assert author['protected_uses']==play['protected_targets']==24
    assert author['dependent_texts']==play['updated_targets']==48
    assert author['portals']==play['portals']==play['available_portals']==484
    assert author['after_sha256']==digest(docs.parent/'examples/production/rain_organ.json')
    for name, h in play['hashes'].items():
        assert digest(base/name)==h
    assert author['after_sha256']==play['hashes']['After.json']
    assert author['before_sha256']==play['hashes']['Before.json']
    assert play['pack_sha256']==digest(base/'Rain-Organ.pck')
    assert play['complete'] and play['migrated']==play['old_saves']==play['unapproved_refused']==32
    before, after = [json.loads((base/name).read_bytes()) for name in ('Before.json','After.json')]
    assert sum(len(after[t]) for t in ('actors','props','zones','dialogue'))==author['records']
    for table, count in author['changed_by_table'].items():
        assert sum(before[table][k]!=v for k,v in after[table].items())==count
    revisions=[]
    for i in range(1,25):
        first=10*i-9
        def motif(w):
            return w['lore']['facts']['phrase'+str(first)]['value']
        def greeting(w):
            return w['dialogue'][f'note{first+1}']['text']
        key='rumor'+str(first)
        assert before['props'][key]==after['props'][key] and motif(before) in after['props'][key]['text']
        assert motif(before)!=motif(after) and motif(after) in greeting(after) and motif(before) in greeting(before)
        revisions.append([motif(before),motif(after),greeting(before),greeting(after),after['props'][key]['text']])
    rooms=[]
    for n in range(1,241):
        node=after['dialogue'][f'note{n}']
        variants=node.get('variants',[])
        source=(1 if n==240 else n-1)
        if source:
            assert variants[0]['requires']=={'flags':{f'high{source}':True}}
        rooms.append([node['text'],variants[0]['text'] if variants else '',source,after['zones'][f'reed{n}']['style']])
    pitch={'low':lambda i:False, 'high':lambda i:True, 'odd':lambda i:i%2==1,
           'even':lambda i:i%2==0, 'first_high':lambda i:i==1, 'first_low':lambda i:i!=1}
    assert len(play['routes'])==8 and len(play['mutations'])==2
    paths={}
    for entry in play['routes']:
        name=entry['pattern']
        pattern=pitch[name]
        result=entry['after']
        assert entry['before']['state_sha256']==result['state_sha256']
        assert result['choices']==240 and result['end']==('glass' if pattern(1) else 'rain')
        assert sum(bool(s) and pattern(s) for _,_,s,_ in rooms)==result['variants']
        assert len(entry['resumes'])==4 and all(r['outcome']==result['end'] for r in entry['resumes'])
        if entry['profile']=='editor':
            paths[name]=dict(notes=[int(pattern(n)) for n in range(1,241)],actions=result['actions'],
                             ending=result['end'],echoes=result['variants'])
    assert set(paths)==set(pitch)
    ok, bad = review['healthy'], review['broken']
    assert review['restored'] and review['repaired']==ok and review['watched']==3
    assert ok['game_checks']==8 and not ok['failed'] and not ok['findings'] and ok['steps']==[729,728]
    assert bad['steps']==[361,361] and bad['scenes']==['reed120','reed120'] and bad['first']=='props.onward120'
    assert bad['unreachable_zones']==author['broken_gate']['lost_zones']==122
    assert bad['unreachable_lines']==120 and len(bad['failed'])==3 and bad['findings']==243
    assert play['backtrack']['new']=='glass' and play['backtrack']['old']=='rain'
    assert walk['pages']['evictions']==17 and walk['visited']==['main','reed1','reed2','reed240','rain','glass']
    movie=walk['capture']
    assert movie['passed'] and movie['draws']==455 and walk['world']==movie['world']
    assert walk['meters']==movie['meters']==35.101 and walk['visited']==movie['visited']
    assert digest(d/'06-walk.webm')==walk['video_sha256'] and digest(d/'06-poster.webp')==walk['poster_sha256']
    endings={}
    for row, end, sign in zip(walk['restored'], ('rain','glass'), ('downpour','chime')):
        assert row['coda']==after['props'][sign]['text'] and row['first_high']==(end=='glass') and not row['last_high']
        assert row['sha256']==play['hashes']['Before-'+end.title()+'.json']
        assert ['flags.high1',f'props.{end}gate'] in review['routes']
        endings[end]=row['coda']
    assert ui['impact']==9 and ui['stale']==2 and ui['review']==0 and ui['steps']==9
    frames={}
    for key, data in ui['stills'].items():
        image=d/f'06-{key}.webp'
        assert digest(image)==data['sha256'] and ui['events'][key]<data['frame']<ui['draws']
        frames[key]=embed(image)
    suite=(docs.parent/'examples/production/rain_organ.checks.txt').read_text()
    gate=author['broken_gate']
    commands=[
        ['Open the study','Open the Rain Organ example.'],
        ['Remember a decision','Remember decision first_note about dialogue.note1, props.raingate, props.glassgate: "Only the first note decides which city wakes."'],
        ['Find the decision','Recall project memory about dialogue.note1.'],
        ['Trace the first choice','Trace impact of flags.high1.'],
        ['Review the world','Review continuity.'],
        ['Rehearse Glass',suite.split('\n\n')[1].split('End rehearsal.')[0].strip()],
        ['Rehearse Rain',suite.split('\n\n')[2].split('End rehearsal.')[0].strip()],
        ['Try the broken gate',gate['request']],
        ['Repair the gate',gate['repair']],
        ['All eight Game Checks',suite.strip()]]
    observation=json.loads((d/'06-decision-models.json').read_bytes())
    assert observation['source_sha256']==report['source_sha256']
    assert observation['script_sha256']==digest(d/'decision_models.py')
    assert len(observation['notes'])==2 and observation['target']=='props.pilot1'
    for note in observation['notes']:
        trials=note['trials']
        assert [t['model'] for t in trials]==['qwen15.gguf','qwen.gguf']
        for t in trials:
            assert not t['error']
            assert t['matched']==any(c['field']=='color' and c['record']==observation['target'] and c['after']==note['requested'] for c in t['changes'])
    config=dict(observation=observation, paths=paths,rooms=rooms,revisions=revisions,endings=endings,edits=scripts,commands=commands,
                good=ok,bad=bad,frames=frames,events={k:v['draw']/20 for k,v in movie['events'].items()})
    html=(d/'production_inspector.html').read_text()
    return (html.replace('<!--production-data-->',json.dumps(config,separators=(',',':')).replace('<','\\u003c'))
            .replace('<!--production-film-->',embed(d/'06-walk.webm','video/webm'))
            .replace('<!--production-cover-->',embed(d/'06-poster.webp')))

