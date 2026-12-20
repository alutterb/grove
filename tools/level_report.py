"""Checkpoint 08. Validate observed trials before displaying them."""
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys


def media(path):
    return 'data:' + ('video/webm' if path.suffix == '.webm' else 'image/webp') + ';base64,' + b64encode(path.read_bytes()).decode()


def levels(docs, engine, run):
    root = docs.parent
    measures = docs / 'measurements'
    games = measures / '08-games'
    shots = measures / '08-studio'
    district = measures / '08-district'
    examples = root / 'examples/levels'
    read = lambda name: json.loads((measures / ('08-' + name + '.json')).read_bytes())
    digest = lambda path: sha256(path.read_bytes()).hexdigest()
    manifest = read('evidence')
    assert manifest['source_sha256'] == engine['source_sha256']
    for item, expected in manifest['files'].items():
        assert digest(root / item) == expected, item
    def passed(key, observation):
        run[key] = {'passed': True, 'output': json.dumps(observation, indent=2, ensure_ascii=False)}

    routes = read('routes')
    for key, count in [('tides',8), ('kiln',2), ('climb',24), ('closed',7), ('wrong_floor',0)]:
        result = routes[key]
        walk = result['results'][-1]
        assert result['passed'] == walk['passed'] == (key in ('tides','kiln','climb'))
        assert walk['kind'] == 'walk' and walk['signature'] and walk['legs'] == count
        assert all(x['end']['floor'] for x in walk['events'])
        if not walk['passed']:
            assert 'wrong floor' in walk['reason']
    passed('route_trials', {k: v['results'][-1] for k,v in routes.items() if k!='tower'})
    climbs = read('climbs')
    assert climbs['passed'] and climbs['engine']=='4.8-stable (official)' and engine['engine'].startswith('4.8.stable.official.')
    towers = climbs['results']
    assert len(towers) == 48
    info = {}
    for style in ['gallery', 'workshop', 'lodge', 'studio']:
        for n in range(1, 13):
            key = f'{style}-{n}'
            row = towers[key]
            assert row['source'] == f'Build a {n}-story {style} building named Ray at (0, 0).\nStart in Main at (0, 2).'
            assert row['passed'] and row['legs'] == 2*n and row['props'] == 5*n-3
            assert abs(row['height'] - 4*(n-1)) < 0.09 and row['ticks'] <= 7200
            assert row['route'][-1][0] == f'Ray {n}' and len(row['route']) == row['legs']
            img = measures / f'08-towers/{key}.webp'
            info[key] = dict(row, image=media(img))
    assert len({r['image'] for r in info.values()}) == 48
    assert routes['climb']['world_hash'] == towers['gallery-12']['world_hash']
    passed('tower_climbs', {k:{m:v[m] for m in ('height','meters','ticks','legs','props','signature')} for k,v in towers.items()})

    ui = {x.stem:media(x) for x in sorted(shots.glob('*.webp'))}
    assert len(ui) == 9
    for log,count in [('capture.log',52),('studio.log',38)]:
        text = (shots/log).read_text()
        assert str(count)+' checks, 0 failures' in text and 'ERROR:' not in text
    edits = read('district/edit')
    assert edits['passed'] and edits['checked_props']==8481 and len(edits['edits'])==2
    assert all(e['lens']['reads']==1 and e['writer']['written_payload_pages']==1 and e['writer']['reused_payload_pages']==3089 for e in edits['edits'])
    build = read('build')
    assert build['passed'] and not build['errors']
    plays = {}
    for key in ['tides','kiln']:
        title = key.title()
        path = examples / (key+'.txt')
        hashes = build['builds'][title]
        assert digest(path) == hashes['source']
        for ext in ('json','pck'):
            assert digest(games/(title+'.'+ext)) == hashes['json' if ext=='json' else 'pack']
        live = read(key)
        headless = read(key+'-headless')
        for row in [live,headless]:
            assert row['passed'] and not row['errors'] and row['airborne_ticks']==0
        for m in ('checks','ticks','meters','keys','largest_height_step_m'):
            assert live[m] == headless[m]
        assert [[tick,*xyz] for tick,draw,*xyz in live['trace']] == [[tick,*xyz] for tick,draw,*xyz in headless['trace']]
        for label, event in live['events'].items():
            assert all(headless['events'][label][f]==val for f,val in event.items() if f!='draw')
        ci = read(key+'-ci')
        assert ci['game']['passed'] and ci['summary']['passed']
        assert ci['summary']['inputs']['engine_source'] == engine['source_sha256']
        test = ci['game']['results'][-1]
        assert test['signature'] == routes[key]['results'][-1]['signature']
        passed(key+'_walk', {'build':hashes, 'rendered':live, 'saved_checks':ci['game']})
        plays[key] = dict(trace=live['trace'], events=live['events'], source=path.read_text(),
                         suite=(examples/(key+'.checks.txt')).read_text(),
                         poster=media(measures/f'08-media/{key}.webp'), movie=media(measures/f'08-media/{key}.webm'))
    subprocess.run([sys.executable, str(measures / 'district_verify.py')], check=True)
    large = read('district/headless')
    rendered = read('district/rendered')
    pictures = read('district/photos')
    assert large['world']['props']==8481 and large['world']['residents']==80
    assert rendered['support']['airborne_ticks']==0 and large['stream']['distinct_cells']==23
    passed('high_line', {'edits':edits, 'headless':large,'rendered':rendered,'photos':pictures['photos']})
    photos = [dict(p, image=media(district/p['file'])) for p in pictures['photos']]
    payload = dict(towers=info, ui=ui, plays=plays, photos=photos,
                   route=routes['tides']['results'][-1], failure=routes['closed']['results'][-1],
                   street=(games/'High-Line.txt').read_text())
    encoded = json.dumps(payload, separators=(',',':'), ensure_ascii=False).replace('<','\\u003c')
    return Path(__file__).with_name('level_view.html').read_text().replace('PAYLOAD_08', encoded)
