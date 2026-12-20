"""CP10. Build the self-contained handbook and verify the release studies."""
from pathlib import Path
from hashlib import sha256
import json
from level_report import media

HERE=Path(__file__).resolve().parent

def design(docs):
    shots=docs/'measurements/10-media'
    source=docs.parent/'examples/first_games'
    games=[[ (source/(g+s)).read_text().strip() for s in ('.txt','.checks.txt')] for g in ('tin_orchard','paper_moon','bell_sprint')]
    steps=[s.split('```')[0].strip() for s in (docs/'WELCOME.md').read_text().split('```text')[1:]]
    assert len(steps)==2 and 'Firefly Grove' in steps[0] and 'gold' in steps[1]
    payload={'images':{name:media(shots/(name+'.webp')) for name in ('welcome','object','preview','change','play','connect','standalone','report','board')},'games':games,'steps':steps}
    return (HERE/'launch_view.html').read_text().replace('PAYLOAD_10',json.dumps(payload,separators=(',',':'),ensure_ascii=False).replace('<',r'\u003c'))

def handbook(docs):
    html="""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Grove Studio · Start here</title>
<style>:root{color-scheme:dark}body{margin:0;background:#0f1a20;color:#edf6f1;font:16px/1.5 system-ui,sans-serif}main{max-width:950px;padding:clamp(16px,4vw,45px);margin:auto}
.brand{display:flex;justify-content:space-between;color:#8be6bb;font:650 12px/1.4 ui-monospace,monospace;letter-spacing:.12em;border-bottom:1px solid #35464d;padding-bottom:14px}
h1{margin:.58em 0 .25em;font-size:clamp(32px,6vw,58px);letter-spacing:-.05em;line-height:1.07}.lead{max-width:705px;color:#bed0d4;font-size:17px}summary:after{content:"+"}details[open]>summary:after{content:"−"}</style>
<main><div class="brand"><span>GROVE STUDIO</span><span>CP10 / PREVIEW</span></div><h1>Your first game in English</h1><p class="lead">Start with an empty sky. Give one object a purpose, test it in the world and send a playable game to a friend. The first project works offline.</p>"""
    return html+design(docs)+'</main></html>'

def launch(docs,report,run):
    root=docs.parent
    read=lambda p:json.loads((docs/'measurements'/p).read_bytes())
    digest=lambda p:sha256(p.read_bytes()).hexdigest()
    proof=read('10-evidence.json')
    assert proof['source_sha256']==report['source_sha256']
    for p,expected in proof['files'].items():assert digest(root/p)==expected,p
    def passed(k,d):
        run[k]={'passed':True,'output':json.dumps(d,indent=2,ensure_ascii=False)}
    assert (docs/'CP10-Guide.html').read_text()==handbook(docs)
    assert all(run[k+'_test']['passed'] for k in ('welcome','creator_setup','plan_connection','standalone','recovery','recovery_studio','first_games'))
    for file,count in [('glsetup.log',20),('welcome10gl.log',62)]:
        log=(docs/'measurements/10-media'/file).read_text()
        assert f'{count} checks, 0 failures' in log and 'ERROR:' not in log and 'OpenGL API' in log
    passed('creator_interface',{'welcome_graphics':62,'setup_graphics':20,'renderer':'Mesa llvmpipe','physical_gpu':False})
    linux=read('10-install-pilot.json')
    assert linux['passed'] and linux['desktop'] and linux['unicode_profile'] and linux['refused_modified_file']
    assert linux['preserved_existing_project'] and linux['preserved_existing_shortcut'] and linux['native_player_frames']>=30
    passed('linux_install_pilot',linux)
    games=read('10-first-games.json')
    assert games['passed'] and games['studio']['passed'] and games['script_sha256']==digest(docs/'measurements/first_games_pilot.gd')
    assert len(games['studio']['games'])==3 and sum(len(s['rows']) for s in games['studio']['games'])==13
    assert [k['result'] for k in games['keyboard']]==['singing','home','sky','winner'] and all(k['passed'] for k in games['keyboard'])
    assert len(games['frames'])==3 and all(f['passed'] and f['samples']==120 and 'llvmpipe' in f['gpu'] for f in games['frames'])
    summary=[{k:r[k] for k in ('game','samples','viewport','gpu','fps','linux_peak_rss_kib','p95_ms')} for r in games['frames']]
    passed('software_playtests',{'frames':summary,'keyboard':[v['result'] for v in games['keyboard']],'completed_human_sessions':0})
    original=read('10-standalone.json')
    assert original['linux']['headless_exit']==0 and 'F5' in original['linux']['input']
    assert original['platforms']['Linux-x86_64']['verification']=='launched'
    assert [s['verification'] for s in original['platforms'].values()].count('inspected')==3
    passed('desktop_export',original)
    notice=(root/'THIRD_PARTY_NOTICES.txt').read_text()
    assert 'Grove contributors' in (root/'LICENSE').read_text() and 'Godot' in notice and 'Princeton' in notice
    passed('release_materials',{k:h for k,h in proof['files'].items() if k in ['LICENSE','THIRD_PARTY_NOTICES.txt','SUPPORT.md','CONTRIBUTING.md','SECURITY.md','CODE_OF_CONDUCT.md'] or k.startswith('.github/')})
    return design(docs)

if __name__=='__main__':
    docs=HERE.parent/'docs'
    (docs/'CP10-Guide.html').write_text(handbook(docs))

