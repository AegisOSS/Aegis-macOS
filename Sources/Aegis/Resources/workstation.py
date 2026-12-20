"""Native analysis worker. SQLite owns durable results; JSON is the UI protocol."""
from __future__ import annotations

import argparse
import csv
import json
import os
from pathlib import Path
import signal
import sys
import time


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ('project', 'input', 'output', 'mode'):
        p.add_argument('--' + name, required=True)
    p.add_argument('--threshold', type=float, default=.15)
    p.add_argument('--backend', choices=['general-v2', 'auto', 'mlx', 'onnx', 'pytorch'], default='auto')
    p.add_argument('--stage1-bundle')
    p.add_argument('--stage2-bundle')
    p.add_argument('--profile', help='Validation-derived operating profiles bound to the selected Stage 1 artifact')
    p.add_argument('--profile-name', default='recall_98')
    p.add_argument('--stain', action='store_true')
    p.add_argument('--stain-method', choices=['none', 'reinhard', 'macenko'])
    p.add_argument('--tile-x', type=int, default=0)
    p.add_argument('--tile-y', type=int, default=0)
    p.add_argument('--retry-failed', action='store_true')
    p.add_argument('--previous-input')
    return p


def fetch_weight(url, target, expected):
    """Publish only complete, verified downloads and never replace local files."""
    import hashlib
    import tempfile
    from urllib.request import urlopen

    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        return
    print(f"Downloading {target.name} from Hugging Face…", flush=True)
    digest = hashlib.sha256()
    with tempfile.NamedTemporaryFile(dir=target.parent) as temp:
        with urlopen(url, timeout=60) as response:
            while chunk := response.read(1024 * 1024):
                digest.update(chunk)
                temp.write(chunk)
        if digest.hexdigest() != expected:
            raise ValueError(f"Checksum failed for {target.name}. Retry the download.")
        temp.flush()
        try:
            os.link(temp.name, target)
        except FileExistsError:
            pass


def ensure_weights(root, args):
    import importlib.util
    if args.backend == "general-v2":
        from src.inference.general_v2 import DIRECTORY, FILES, REVISION
        prefix = f"https://huggingface.co/AegisOSS/general-v2-mlx-experimental/resolve/{REVISION}/"
        for name, digest in FILES.items():
            fetch_weight(prefix + name, root / DIRECTORY / name, digest)
        return
    manifest = json.loads(Path(__file__).with_name('weights.json').read_text())
    engines = {'mlx': 'mlx', 'onnx': 'onnxruntime', 'pytorch': 'torch'}
    for stage, custom in enumerate((args.stage1_bundle, args.stage2_bundle), 1):
        base = root / f'models/stage{stage}/artifacts'
        paths = {'mlx': f'mlx/stage{stage}_weights.npz',
                 'onnx': f'stage{stage}_int8.onnx', 'pytorch': 'checkpoint_best.pt'}
        backend = args.backend
        if custom and backend in ('mlx', 'auto'):
            continue
        if backend == 'auto':
            available = [k for k, module in engines.items() if importlib.util.find_spec(module)]
            if not available or any((base / paths[k]).is_file() for k in available):
                continue
            backend = available[0]
        if backend == 'onnx' and (base / f'stage{stage}.onnx').is_file():
            continue
        name = paths[backend]
        if (base / name).is_file():
            continue
        entry = manifest[str(stage)]
        prefix = f"https://huggingface.co/AegisOSS/stage-{stage}/resolve/{entry['revision']}/"
        names = [name.replace('.npz', '.json'), name] if backend == 'mlx' else [name]
        for filename in names:
            fetch_weight(prefix + filename, base / filename, entry['files'][filename])


def main():
    p = parser()
    a = p.parse_args()
    root, out = Path(a.project).expanduser().resolve(), Path(a.output).expanduser().resolve()
    if not 0 <= a.threshold <= 1:
        p.error('Threshold must be between zero and one')
    if a.mode not in {'tile', 'batch', 'wsi', 'inspect', 'preflight', 'relink', 'rebind-runtime', 'export-session', 'import-session', 'evaluate'}:
        p.error('Unsupported worker mode')
    sys.path.insert(0, str(root))
    if not (root / 'src/workstation/store.py').exists():
        out.mkdir(parents=True, exist_ok=True)
        message = 'Choose a current Aegis project folder containing src/workstation/store.py'
        if a.mode == 'preflight':
            (out / 'preflight.json').write_text(json.dumps(dict(ok=False, checks=[dict(name='Project', ok=False, detail=message)])))
            return 1
        raise RuntimeError(message)
    os.chdir(root)
    from src.workstation.store import SessionStore, atomic_json, file_identity, job_lock, read_json
    from src.workstation.runtime import load_predictors, model_info, preflight, rebind_runtime
    from src.workstation.archives import copy_session, relink_session

    if a.mode in {'export-session', 'import-session'}:
        copy_session(Path(a.input), out, importing=a.mode == 'import-session')
        return 0
    out.mkdir(parents=True, exist_ok=True)
    if a.mode in {'tile', 'batch', 'wsi', 'preflight', 'evaluate'}:
        try:
            ensure_weights(root, a)
        except Exception as error:
            message = f"Could not install model weights. Check your network and project permissions, then retry. {error}"
            if a.mode == 'preflight':
                atomic_json(out / 'preflight.json', dict(ok=False, checks=[dict(name='Weights', ok=False, detail=message)]))
                return 1
            raise RuntimeError(message) from error
    if a.mode == 'preflight':
        result = preflight(root, a.backend, a.stage1_bundle, a.stage2_bundle, a.profile, a.profile_name)
        atomic_json(out / 'preflight.json', result)
        print(json.dumps(result), flush=True)
        return 0 if result['ok'] else 1
    if a.mode == 'relink':
        if not a.previous_input:
            p.error('--previous-input is required when relinking')
        relink_session(out, Path(a.previous_input), Path(a.input))
        return 0
    if a.mode == 'rebind-runtime':
        rebind_runtime(out,root,stage1_bundle=a.stage1_bundle,stage2_bundle=a.stage2_bundle,profile_path=a.profile)
        return 0
    if a.mode == 'inspect':
        from src.pipeline.wsi_processor import GigapixelSlide
        if a.tile_x < 0 or a.tile_y < 0:
            raise ValueError('Tile coordinates must be non-negative')
        with GigapixelSlide(a.input) as slide:
            if a.tile_x >= slide.width or a.tile_y >= slide.height:
                raise ValueError('Tile coordinates are outside this slide')
            slide.read_region((a.tile_x, a.tile_y), (224, 224)).save(out / 'selected-tile.png')
        return 0
    if a.mode == 'evaluate':
        return evaluate(a, root, out)

    with job_lock(out), SessionStore(out) as store:
        return analyze(a, root, out, store)


def analyze(a, root, out, store):
    from src.workstation.store import atomic_json, file_identity, read_json
    from src.workstation.runtime import load_predictors, model_info, load_operating_profile
    from scripts.predict_stage1 import collect_images, predict_multiscale, reportable_subtype, SUBTYPE_MIN_SCORE
    import numpy as np
    from PIL import Image

    cancelled = False
    pause_seconds = 0.0
    started = time.perf_counter()
    previous_handler = {}

    def request_cancel(*_):
        nonlocal cancelled
        cancelled = True

    for number in (signal.SIGTERM, signal.SIGINT):
        previous_handler[number] = signal.signal(number, request_cancel)

    def checkpoint():
        nonlocal pause_seconds
        if cancelled or (out / 'cancel').exists():
            raise InterruptedError('Analysis cancelled; completed results were preserved')
        before = time.perf_counter()
        was_paused = (out / 'paused').exists()
        if was_paused:
            store.status('paused', 'Paused between tiles')
        while (out / 'paused').exists():
            if cancelled or (out / 'cancel').exists():
                raise InterruptedError('Analysis cancelled; completed results were preserved')
            time.sleep(.15)
        pause_seconds += time.perf_counter() - before
        if was_paused:
            store.status('running')

    def progress(done, total, elapsed=0):
        checkpoint()
        elapsed = time.perf_counter() - started - pause_seconds
        atomic_json(out / 'progress.json', dict(done=done, total=total, elapsed=elapsed,
                    remaining=(elapsed / done * (total - done)) if done else None))

    is_batch = a.mode != 'wsi'
    stain_method = a.stain_method or ('reinhard' if a.stain else 'none')
    settings = dict(project=str(root), input=str(Path(a.input).resolve()), mode=a.mode,
                    threshold=a.threshold, backend=a.backend, stain=stain_method != 'none',
                    processing_version=2)
    # Keep resumes of pre-v2 sessions byte-identical: only record the method
    # when it is not the historical boolean behavior.
    if stain_method not in ('none', 'reinhard'):
        settings['stain_method'] = stain_method
    for name in ('stage1_bundle', 'stage2_bundle'):
        if getattr(a, name):
            settings[name] = str(Path(getattr(a, name)).resolve())
    try:
        profile = None
        if a.profile:
            profile, a.threshold = load_operating_profile(a.profile, a.profile_name)
            settings.update(threshold=a.threshold, profile=str(Path(a.profile).resolve()),
                            profile_name=a.profile_name, profile_sha256=file_identity(a.profile)['sha256'])
        previous = read_json(out / 'settings.json')
        # Version 2 sessions must resume with their original single-view scores.
        multiscale = is_batch and not a.stain and (previous or {}).get('processing_version') != 2
        if multiscale:
            settings.update(processing_version=3, stage2_method='multiscale')
        # Preserve earlier reporting behavior when resuming existing sessions.
        selective = is_batch and (previous is None or 'subtype_min_score' in previous)
        if selective:
            settings['subtype_min_score'] = SUBTYPE_MIN_SCORE
        has_saved_results = store.has_records('result') or store.has_records('tile') or bool(read_json(out / 'summary.json', None))
        if has_saved_results and (previous is None or not (out / 'models.json').is_file()):
            raise RuntimeError('Saved settings or model identity are missing; preserve these results and start a new job')
        if previous is not None and previous != settings:
            raise RuntimeError('Resume settings differ from the saved job; start a new job instead')
        # Import old results for viewing, but never pretend source identity was
        # recorded. Resuming such a job fails clearly below, without deleting it.
        if is_batch and not store.has_records('result'):
            for row in read_json(out / 'summary.json', []):
                store.put('result', row['file_path'], row)
            for error in read_json(out / 'errors.json', []):
                store.put('error', error['file'], error)
        if is_batch:
            store.validate_completed_sources()
        else:
            source_path = Path(a.input).resolve()
            source = dict(path=str(source_path), identity=file_identity(source_path))
            old_source = read_json(out / 'source.json')
            if old_source is None and (out / 'tile-cache.json').exists():
                raise RuntimeError('This older slide cache has no source identity; start a new job. Saved exports were preserved.')
            if old_source is not None and old_source != source:
                raise RuntimeError('Slide source changed since this job started; start a new job')
            atomic_json(out / 'source.json', source)
        atomic_json(out / 'settings.json', settings)
        (out / 'complete.json').unlink(missing_ok=True)
        (out / 'cancel').unlink(missing_ok=True)
        store.status('running', 'Loading models')
        if cancelled:
            raise InterruptedError('Analysis cancelled before model loading')
        stage1, stage2 = load_predictors(a.backend, a.stage1_bundle, a.stage2_bundle)
        models = dict(stage1=model_info(1, stage1), stage2=model_info(2, stage2))
        if profile is not None and profile.get('model_sha256') != models['stage1']['sha256']:
            raise RuntimeError('Operating profile belongs to a different Stage 1 artifact; select its matching model')
        old_models = read_json(out / 'models.json', models)
        if old_models != models:
            raise RuntimeError('Model files changed since this job started; create a new job')
        atomic_json(out / 'models.json', models)
        atomic_json(out / 'effective-threshold.json', dict(threshold=a.threshold,
                    profile_name=a.profile_name if profile is not None else None,
                    profile_sha256=settings.get('profile_sha256'), model_sha256=models['stage1']['sha256']))
        print(json.dumps(models), flush=True)

        def infer(image):
            checkpoint()
            image = image.convert('RGB')
            if stain_method != 'none':
                from src.data_pipeline.stain_normalization import normalize_stain
                image = Image.fromarray(normalize_stain(np.asarray(image), stain_method))
            arr = np.asarray(image.resize((224, 224), Image.Resampling.BILINEAR), dtype=np.float32) / 255
            arr = (arr - np.array([.485, .456, .406], dtype=np.float32)) / np.array([.229, .224, .225], dtype=np.float32)
            tensor = np.ascontiguousarray(arr.transpose(2, 0, 1)[None])
            prob, cancer, latency1 = stage1.predict_image(tensor, threshold=a.threshold, **({"image": image} if a.backend == "general-v2" else {}))
            subtype, confidence, breakdown, latency2 = None, None, {}, 0.
            if cancer:
                before = time.perf_counter()
                if multiscale:
                    subtype, confidence, breakdown = predict_multiscale(stage2, image, tensor)
                else:
                    subtype, confidence, breakdown = stage2.predict_subtype(tensor)
                latency2 = (time.perf_counter() - before) * 1000
                if not breakdown:
                    raise RuntimeError('No subtype probabilities returned')
            if not np.isfinite(prob) or not 0 <= prob <= 1 or any(not np.isfinite(v) for v in breakdown.values()):
                raise RuntimeError('Model returned invalid probabilities')
            margin = abs(prob - a.threshold)
            reasons = []
            if margin <= .1:
                reasons.append('Near decision threshold')
            raw_top = subtype
            if selective and cancer:
                subtype = reportable_subtype(raw_top, confidence)
            if cancer and subtype is None:
                reasons.append('No subtype reached the reporting threshold')
            elif cancer and confidence is not None and confidence < .65:
                reasons.append('Low subtype confidence')
            return dict(cancer_probability=prob, is_cancerous=cancer, stage2_subtype=subtype,
                stage2_raw_top=raw_top, stage2_needs_review=bool(cancer and subtype is None),
                stage2_method=('multiscale' if multiscale else 'single') if cancer else None,
                stage2_confidence=confidence, subtype_breakdown=breakdown, threshold_used=a.threshold,
                stage1_ms=latency1, stage2_ms=latency2, latency_ms=latency1 + latency2,
                backend=models['stage1']['backend'], models=models,
                inference_status='cancer' if cancer else 'benign', decision_margin=margin,
                needs_review=bool(reasons), review_reasons=reasons,
                preprocessing=(stain_method.capitalize() + ' + ImageNet') if stain_method != 'none' else 'ImageNet')

        if is_batch:
            store.rebuild_journal()
            manifest = read_json(out / 'files.json')
            files = [Path(f) for f in manifest] if manifest is not None else collect_images([a.input])
            if manifest is None:
                atomic_json(out / 'files.json', [str(f.resolve()) for f in files])
            if not files:
                raise RuntimeError('No supported images found')
            if a.retry_failed:
                failed_paths = {r['file'] for r in store.values('error')}
                files = [f for f in files if str(f.resolve()) in failed_paths]
            completed = {r['file_path'] for r in store.values('result')}
            for index, file in enumerate(files):
                checkpoint()
                key = str(file.resolve())
                if key in completed:
                    progress(index + 1, len(files))
                    continue
                try:
                    identity = file_identity(file)
                    with Image.open(file) as image:
                        result = infer(image)
                    if identity != file_identity(file):
                        raise RuntimeError('Source changed during analysis; result was discarded')
                    store.publish_result(dict(result, file_path=key, file_name=file.name), identity)
                except InterruptedError:
                    raise
                except Exception as error:
                    store.put('error', key, dict(file=key, error=str(error)))
                    print(f'ERROR {file}: {error}', flush=True)
                progress(index + 1, len(files))
            store.snapshot()
            with (out / 'results.csv').open('w', newline='', encoding='utf-8') as stream:
                fields = ['file_path', 'file_name', 'cancer_probability', 'is_cancerous', 'stage2_subtype',
                          'stage2_method', 'stage2_raw_top', 'stage2_needs_review', 'stage2_confidence', 'threshold_used', 'stage1_ms', 'stage2_ms', 'latency_ms',
                          'backend', 'preprocessing', 'needs_review', 'decision_margin']
                writer = csv.DictWriter(stream, fieldnames=fields, extrasaction='ignore')
                writer.writeheader()
                writer.writerows(store.values('result'))
            if store.values('error'):
                raise RuntimeError(f"{len(store.values('error'))} files failed; successful results were preserved")
        else:
            from src.pipeline.wsi_processor import GigapixelSlide, WSIScanner, WSIHeatmapRenderer

            class Pipeline:
                def predict_batch_with_coords(self, images, coords):
                    decoded = []
                    for image, (row, col, x, y) in zip(images, coords):
                        checkpoint()
                        key = f'{x}:{y}:224:224'
                        result = store.get('tile', key)
                        if result is None:
                            result = infer(image)
                            store.put('tile', key, result)
                        decoded.append(dict(result, stage1_cancer_probability=result['cancer_probability'],
                            subtype_code=result['stage2_subtype'], subtype_confidence=result['stage2_confidence']))
                    return decoded

            with GigapixelSlide(a.input) as slide:
                result = WSIScanner(pipeline=Pipeline(), tile_size=224, stride=224).scan_slide(
                    slide, batch_size=8, progress_callback=progress)
                thumb = result['thumbnail']
                geometry = dict(x_coordinates=result['x_coordinates'], y_coordinates=result['y_coordinates'],
                                slide_dimensions=result['slide_dimensions'])
                heat = WSIHeatmapRenderer.render_cancer_heatmap(result['cancer_prob_grid'], thumb, **geometry)
                sub = WSIHeatmapRenderer.render_subtype_segmentation(result['subtype_grid'], thumb, **geometry)
                panel = WSIHeatmapRenderer.render_composite_diagnostic_panel(thumb, heat, sub, result)
                for name, image in [('thumbnail', thumb), ('heatmap', heat), ('subtype', sub), ('composite', panel)]:
                    image.save(out / f'{name}.png')
                from src.data_pipeline.taxonomy import REVERSE_ONCOTREE_SUBTYPES
                tiles = []
                rows, cols = result['cancer_prob_grid'].shape
                for row in range(rows):
                    for col in range(cols):
                        subtype = int(result['subtype_grid'][row, col])
                        probability = float(result['cancer_prob_grid'][row, col])
                        tiles.append(dict(id=row * cols + col, row=row, column=col,
                            x=result['x_coordinates'][col], y=result['y_coordinates'][row],
                            probability=probability if np.isfinite(probability) else None,
                            status=str(result['tile_status_grid'][row, col]),
                            subtype=REVERSE_ONCOTREE_SUBTYPES.get(subtype, 'None')))
                atomic_json(out / 'tiles.json', tiles)
                clean = {k: v for k, v in result.items() if not isinstance(v, (np.ndarray, Image.Image))}
                atomic_json(out / 'summary.json', clean)
        atomic_json(out / 'complete.json', dict(completed=True))
        store.status('complete', 'Analysis complete')
        return 0
    except InterruptedError as error:
        store.status('cancelled', str(error))
        print(str(error), flush=True)
        return 2
    except Exception as error:
        store.status('failed', str(error))
        raise
    finally:
        if is_batch and (store.has_records('result') or not (out / 'summary.json').exists()):
            store.snapshot()
        for number, handler in previous_handler.items():
            signal.signal(number, handler)


SUBTYPE_CODES = {'LUAD', 'LUSC', 'BRCA', 'CRC', 'GB', 'MEL', 'PRAD', 'AML', 'PAAD'}
BENIGN_TOKENS = {'benign', 'normal', 'negative', 'noncancer', 'non-cancer', 'noncancerous',
                 'non_cancer', 'non_cancerous', 'non-cancerous', 'healthy', 'no-tumor', 'notumor', 'no_cancer'}
CANCER_TOKENS = {'cancer', 'malignant', 'tumor', 'tumour', 'positive', 'cancerous'}
IMAGE_SUFFIXES = {'.png', '.jpg', '.jpeg', '.tif', '.tiff', '.bmp', '.webp'}


def parse_label(raw, subtype=None):
    token = (raw or '').strip().lower()
    if token in {'1', 'cancer', 'malignant', 'positive', 'tumor', 'tumour', 'cancerous'}:
        return 1, subtype
    if token in {'0', 'benign', 'normal', 'negative', 'healthy'}:
        return 0, None
    upper = (raw or '').strip().upper()
    if upper in SUBTYPE_CODES:
        return 1, upper
    raise ValueError(f'Unrecognized label {raw!r}; use benign/cancer, 0/1, or a subtype code')


def label_from_path(path, root):
    # Child folders win; the chosen folder's own name is the last hint so
    # selecting .../cancerous directly still labels its images.
    for part in [*reversed(path.relative_to(root).parts[:-1]), root.name]:
        token = part.lower().replace('-', '_')
        first = token.split('_')[0]
        if token in BENIGN_TOKENS or first in BENIGN_TOKENS:
            return 0, None
        if part.upper() in SUBTYPE_CODES:
            return 1, part.upper()
        if token in CANCER_TOKENS or first in CANCER_TOKENS:
            return 1, None
    return None, None


def collect_labeled(root):
    """Return (path, binary label, ground-truth subtype) for every image.

    ``labels.csv`` (columns file,label[,subtype]) wins when present; otherwise
    labels come from benign/cancer or subtype folder names.
    """
    manifest = root / 'labels.csv'
    if manifest.is_file():
        items = []
        with manifest.open(newline='', encoding='utf-8') as stream:
            for row in csv.DictReader(stream):
                raw = row.get('file') or row.get('file_path') or row.get('path') or ''
                path = Path(raw)
                if not path.is_absolute():
                    path = root / path
                if path.suffix.lower() not in IMAGE_SUFFIXES:
                    continue
                label, subtype = parse_label(row.get('label'), (row.get('subtype') or '').strip().upper() or None)
                items.append((path.resolve(), label, subtype))
        return items
    files = sorted(p for p in root.rglob('*') if p.is_file() and p.suffix.lower() in IMAGE_SUFFIXES)
    labeled, unlabeled = [], []
    for path in files:
        label, subtype = label_from_path(path, root)
        if label is None:
            unlabeled.append(path)
        else:
            labeled.append((path, label, subtype))
    if unlabeled:
        sample = ', '.join(str(p.relative_to(root)) for p in unlabeled[:5])
        raise ValueError(
            f'{len(unlabeled)} images have no label. Put images in benign/ or cancer/ folders, '
            f'use subtype folder names, or add labels.csv. Examples: {sample}')
    return labeled


def roc_auc(y_true, probability):
    import numpy as np
    positives = probability[y_true == 1]
    negatives = probability[y_true == 0]
    if positives.size == 0 or negatives.size == 0:
        return None
    order = np.argsort(probability, kind='mergesort')
    ranks = np.empty(probability.size, dtype=float)
    ordered = probability[order]
    index = 0
    while index < probability.size:
        end = index
        while end + 1 < probability.size and ordered[end + 1] == ordered[index]:
            end += 1
        ranks[order[index:end + 1]] = (index + end) / 2 + 1
        index = end + 1
    return float((ranks[y_true == 1].sum() - positives.size * (positives.size + 1) / 2)
                 / (positives.size * negatives.size))


def evaluate(a, root, out):
    import numpy as np
    from PIL import Image
    from src.workstation.store import atomic_json
    from src.workstation.runtime import load_predictors, model_info, load_operating_profile

    threshold = a.threshold
    profile = None
    if a.profile:
        profile, threshold = load_operating_profile(a.profile, a.profile_name)
    stain_method = a.stain_method or ('reinhard' if a.stain else 'none')
    items = collect_labeled(Path(a.input))
    if not items:
        raise RuntimeError('No supported images found in the selected folder')
    stage1, stage2 = load_predictors(a.backend, a.stage1_bundle, a.stage2_bundle)
    models = dict(stage1=model_info(1, stage1), stage2=model_info(2, stage2))
    if profile is not None and profile.get('model_sha256') != models['stage1']['sha256']:
        raise RuntimeError('Operating profile belongs to a different Stage 1 artifact; select its matching model')

    mean = np.array([.485, .456, .406], dtype=np.float32)
    std = np.array([.229, .224, .225], dtype=np.float32)
    rows = []
    started = time.perf_counter()
    for index, (path, label, gt_subtype) in enumerate(items):
        entry = dict(file=str(path), name=path.name, label=int(label), gt_subtype=gt_subtype)
        try:
            with Image.open(path) as image:
                image = image.convert('RGB')
                if stain_method != 'none':
                    from src.data_pipeline.stain_normalization import normalize_stain
                    image = Image.fromarray(normalize_stain(np.asarray(image), stain_method))
                array = np.asarray(image.resize((224, 224), Image.Resampling.BILINEAR), dtype=np.float32) / 255
                array = (array - mean) / std
                tensor = np.ascontiguousarray(array.transpose(2, 0, 1)[None])
                probability, cancer, stage1_ms = stage1.predict_image(
                    tensor, threshold=threshold,
                    **({'image': image} if a.backend == 'general-v2' else {}))
                subtype, confidence, stage2_ms = None, None, 0.
                if cancer:
                    before = time.perf_counter()
                    subtype, confidence, _ = stage2.predict_subtype(tensor)
                    stage2_ms = (time.perf_counter() - before) * 1000
            entry.update(probability=float(probability), predicted=int(bool(cancer)),
                         subtype=subtype, subtype_confidence=None if confidence is None else float(confidence),
                         stage1_ms=float(stage1_ms), stage2_ms=float(stage2_ms))
        except Exception as error:
            entry.update(probability=None, predicted=None, error=str(error))
        rows.append(entry)
        atomic_json(out / 'progress.json', dict(done=index + 1, total=len(items),
                                                elapsed=time.perf_counter() - started))

    scored = [row for row in rows if row.get('probability') is not None]
    if not scored:
        raise RuntimeError('No images could be scored; review the per-file errors')
    y_true = np.array([row['label'] for row in scored])
    probability = np.array([row['probability'] for row in scored])

    def point(value):
        predicted = probability >= value
        tp = int(np.sum(predicted & (y_true == 1)))
        fp = int(np.sum(predicted & (y_true == 0)))
        fn = int(np.sum(~predicted & (y_true == 1)))
        tn = int(np.sum(~predicted & (y_true == 0)))
        sensitivity = tp / (tp + fn) if tp + fn else 0.
        specificity = tn / (tn + fp) if tn + fp else 0.
        precision = tp / (tp + fp) if tp + fp else 0.
        f1 = 2 * precision * sensitivity / (precision + sensitivity) if precision + sensitivity else 0.
        return dict(threshold=round(float(value), 4), tp=tp, fp=fp, tn=tn, fn=fn,
                    sensitivity=sensitivity, specificity=specificity, precision=precision,
                    f1=f1, accuracy=(tp + tn) / len(y_true),
                    missed_cancers=fn, false_positives=fp)

    sweep = [point(value) for value in np.round(np.arange(.01, 1.0, .01), 2)]
    metrics = point(threshold)
    metrics['roc_auc'] = roc_auc(y_true, probability)
    roc = dict(fpr=[1 - item['specificity'] for item in sweep],
               tpr=[item['sensitivity'] for item in sweep],
               thresholds=[item['threshold'] for item in sweep])
    pr = dict(recall=[item['sensitivity'] for item in sweep],
              precision=[item['precision'] for item in sweep])

    subtype_rows = [row for row in scored if row.get('gt_subtype')]
    subtype = None
    if subtype_rows:
        per_class = {}
        for row in subtype_rows:
            truth = row['gt_subtype']
            predicted = row.get('subtype') or 'none'
            bucket = per_class.setdefault(truth, dict(total=0, correct=0, predicted={}))
            bucket['total'] += 1
            bucket['predicted'][predicted] = bucket['predicted'].get(predicted, 0) + 1
            if predicted == truth:
                bucket['correct'] += 1
        subtype = dict(total=len(subtype_rows), correct=sum(b['correct'] for b in per_class.values()),
                       per_class=per_class, stage2_only=True)

    result = dict(ok=True, threshold=threshold, backend=models['stage1']['backend'], models=models,
                  stain_method=stain_method,
                  counts=dict(files=len(rows), scored=len(scored), errors=len(rows) - len(scored),
                              cancer=int(y_true.sum()), benign=int((y_true == 0).sum())),
                  metrics=metrics, roc=roc, pr=pr, sweep=sweep, subtype=subtype, rows=rows)
    atomic_json(out / 'evaluation.json', result)
    with (out / 'evaluation.csv').open('w', newline='', encoding='utf-8') as stream:
        fields = ['file', 'name', 'label', 'gt_subtype', 'probability', 'predicted', 'subtype',
                  'subtype_confidence', 'stage1_ms', 'stage2_ms', 'error']
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction='ignore')
        writer.writeheader()
        writer.writerows(rows)
    print(json.dumps(dict(ok=True, files=len(rows), threshold=threshold,
                         sensitivity=metrics['sensitivity'], specificity=metrics['specificity'],
                         roc_auc=metrics['roc_auc'])), flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
