import json,subprocess,time,shutil,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
worker=Path(__file__).resolve().parents[1]/'Sources/AegisEdgeApp/Resources/workstation.py'
base=Path(tempfile.mkdtemp(prefix='aegis-job-test-'))
source=base/'inputs';source.mkdir(exist_ok=True)
valid=root/'sample/cancerous/lc25000_cancer_idx1000.png'
shutil.copy(valid,source/'valid.png');(source/'broken.png').write_text('bad image')
job=base/'job';job.mkdir(exist_ok=True)
(job/'paused').touch()
args=[sys.executable,str(worker),'--project',str(root),'--input',str(source),'--output',str(job),'--mode','batch','--backend','mlx','--threshold','.15']
batch_args=list(args)
with (base/'first.log').open('w') as log:
 p=subprocess.Popen(args,stdout=log,stderr=log)
 deadline=time.monotonic()+40
 while not (job/'models.json').exists() and p.poll() is None and time.monotonic()<deadline: time.sleep(.1)
 assert p.poll() is None and not (job/'summary.json').exists(), 'Pause failed'
 (job/'paused').unlink()
 assert p.wait(timeout=45) != 0
rows=json.loads((job/'summary.json').read_text());assert len(rows)==1
assert 'report_path' not in rows[0] and not list(job.glob('*.html'))
shutil.copy(valid,source/'broken.png')
r=subprocess.run(args+['--retry-failed'],capture_output=True,text=True,timeout=45)
assert r.returncode==0,r.stderr
assert len(json.loads((job/'summary.json').read_text()))==2
assert not json.loads((job/'errors.json').read_text())
assert rows[0] in json.loads((job/'summary.json').read_text()), 'Successful result changed'
r=subprocess.run(args[:-1]+['.5'],capture_output=True,text=True,timeout=15)
assert r.returncode!=0 and 'Resume settings differ' in r.stderr
print('PASS: pause/resume, partial failure, retry-failed-only, immutable settings, model fingerprints')
slide=base/'slide'
slide_input=base/'slide-input.png';shutil.copy(valid,slide_input)
args=[sys.executable,str(worker),'--project',str(root),'--input',str(slide_input),'--output',str(slide),'--mode','wsi','--backend','mlx','--threshold','.15']
r=subprocess.run(args,capture_output=True,text=True,timeout=60);assert r.returncode==0,r.stderr
assert len(json.loads((slide/'tiles.json').read_text()))==16
assert all((slide/(n+'.png')).exists() for n in ['thumbnail','heatmap','subtype','composite'])
r=subprocess.run(args[:-4]+['--mode','inspect','--tile-x','224','--tile-y','224'],capture_output=True,text=True,timeout=15)
assert r.returncode==0,r.stderr
from PIL import Image
assert Image.open(slide/'selected-tile.png').size==(224,224)
print('PASS: native MLX slide inference, spatial tile metadata, original tile crop, image exports')

def invoke(mode, input_path, output_path, *extra):
 return subprocess.run([sys.executable,str(worker),'--project',str(root),'--input',str(input_path),
  '--output',str(output_path),'--mode',mode,'--backend','mlx','--threshold','.15',*extra],
  capture_output=True,text=True,timeout=60)

# Fingerprint invalidation must happen before any cached predictions are reused.
(source/'valid.png').write_bytes(b'replaced successful source')
r=subprocess.run(batch_args,capture_output=True,text=True,timeout=30)
assert r.returncode!=0 and 'source changed' in r.stderr.lower(),r.stderr
shutil.copy(valid,source/'valid.png')
slide_input.write_bytes(b'replaced slide')
r=subprocess.run(args,capture_output=True,text=True,timeout=30)
assert r.returncode!=0 and 'source changed' in r.stderr.lower(),r.stderr
shutil.copy(valid,slide_input)
print('PASS: changed successful source and changed slide invalidate cached predictions')

# Portable folders carry verified results, never source pixels.
(job/'session.json').write_text(json.dumps(dict(version=1,created=0,project=str(root),python=sys.executable,
 mode='batch',backend='mlx',threshold=.15,stain=False,input=str(source))))
archive=base/'portable';imported=base/'imported'
r=invoke('export-session',job,archive);assert r.returncode==0,r.stderr
r=invoke('import-session',archive,imported);assert r.returncode==0,r.stderr
imported_rows=json.loads((imported/'summary.json').read_text())
assert all('report_path' not in row for row in imported_rows) and not list(imported.glob('*.html'))
assert not list(imported.glob('valid.png'))
moved=base/'moved-inputs';source.rename(moved)
r=invoke('relink',moved,imported,'--previous-input',str(source));assert r.returncode==0,r.stderr
assert Path(json.loads((imported/'session.json').read_text())['input']).resolve()==moved.resolve()
r=invoke('batch',moved,imported);assert r.returncode==0,r.stderr
print('PASS: portable export/import, source relink, resumed imported session')

r=invoke('preflight',valid,base/'preflight');assert r.returncode==0,r.stderr
assert json.loads((base/'preflight/preflight.json').read_text())['ok'] is True
print('PASS: real runtime readiness and synthetic inference probe (no training)')

duplicates=base/'duplicates'
for folder in ('first','second'):
 (duplicates/folder).mkdir(parents=True)
 shutil.copy(valid,duplicates/folder/'tile.png')
r=invoke('batch',duplicates,base/'duplicate-job');assert r.returncode==0,r.stderr
duplicate_rows=json.loads((base/'duplicate-job/summary.json').read_text())
assert len({row['file_path'] for row in duplicate_rows})==2
assert all('MLX' in row['backend'] for row in duplicate_rows)
print('PASS: same-basename result isolation and actual MLX export provenance')
