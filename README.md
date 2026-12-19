<p align="center">
  <a href="Aegis.png"><img src="Aegis.png" width="160" height="160" alt="Aegis app icon"></a>
</p>
<h1 align="center">Aegis for macOS</h1>

Native SwiftUI research workstation for macOS 15+. Real analysis and demo
workspaces are explicitly separated in the sidebar.

## Install

Download the Apple Silicon DMG from [Releases](https://github.com/AegisOSS/Aegis-macOS/releases/latest). Open it and drag Aegis into Applications. The development-signed build is unnotarized and macOS may block it. The simulated demos run without a Python environment.

## Build from source

From the Swift package directory, run the app and its simulated demos with
Swift 6 on macOS 15 or later.

```sh
swift run
```

To build a signed local app with the icon, use Xcode 26 and run
`./build-local-app.sh`, then `open .build/Aegis.app`.

## Enable local inference

Clone the [Aegis model backend](https://github.com/AegisOSS/Aegis) into a writable folder. With `uv` installed, run the following from its parent folder.

```sh
git clone https://github.com/AegisOSS/Aegis.git
cd Aegis
uv venv --python 3.13 .venv-swift
uv pip install --python .venv-swift/bin/python -e ".[macos]"
```

Open **Analysis Settings → Runtime configuration → Check Runtime and Models**. Aegis downloads missing default weights from pinned AegisOSS revisions on Hugging Face during the check or first analysis. The default MLX download is about 51 MB. The worker verifies SHA-256 before installing files under `models/stage*/artifacts`. Existing files and custom MLX paths are preserved. Once the models are installed, inference runs locally. Images are never sent to the model host.

In Analysis Settings, select the project folder and Python
executable if they differ from `~/Developer/aegis` and its `.venv-swift` environment.
Dependencies, checkpoints, and generated model bundles are not embedded in the
Mac binary. MLX requires Apple Silicon. ONNX and PyTorch remain available.
Explicit MLX selection fails visibly if either native model cannot load.

## Native analysis

Choose a tile, recursive image folder, or whole slide. Threshold and stain
normalization are captured when the job starts. Real analysis jobs belong to the
application and continue when navigating between workspaces; quitting cancels
the active worker. Draft settings do not change the captured job settings.
Runtime configuration offers native file pickers for the Python executable,
project folder, selected Stage 1/2 MLX bundles and optional operating profile.
Check Runtime and Models validates the configured runtime and reports measured
probe timings without training. Fingerprint-bound operating profiles expose
their effective threshold after validation. Results display actual backend,
loaded model filenames and SHA-256 fingerprints, measured stage timings,
binary probabilities, subtype probabilities, and per-file errors. Native
Tables, Charts, Forms, image views, and save panels follow system appearance.

Results can be reviewed in order of distance from the effective decision
threshold, with per-file review/follow-up markers and session review state.
Skipped background slide cells show "Not inferred" rather than a measured zero.
Live results are read incrementally off the UI thread; completed sessions are
loaded once.

Jobs support cooperative pause/resume between tiles, cancellation, approximate
remaining time, and retry-failed-only. Resuming validates settings and model
fingerprints and skips successful files; whole-slide jobs cache completed tile
inference. Pause/cancel can wait for the current model operation. Cancelling
while loading a model may occur before any checkpoint is written.

The slide workspace provides thumbnail, heatmap, subtype, and composite layers,
a spatial Chart, and an accessible coordinate Table. Select a tile in the map
or tile picker to inspect its original 224×224 crop, coordinates, probability, and
subtype. Crops are loaded through the Python slide reader on demand.

CSV uses a native save dialog. Export Session writes a portable session folder
containing results without legacy HTML files. Import Session adds
it to the local library. Source images remain external. Relink Source validates
source identity before accepting a moved source. Raw image sources are referenced
by path, not duplicated into the archive.

## Saved cases and session recovery

Analyses are saved automatically under
`~/Library/Application Support/Aegis/Sessions/<job-id>/`. Each folder contains
versioned session settings, model identity, results, progress, file manifest,
errors, and editable case notes. Saved Sessions searches filenames, mode, backend and job status, with an
unreviewed-only filter. Saved Sessions restores earlier jobs; launch starts with an empty Single Tile workspace. Missing sources leave saved
results intact and prevent rerunning until a valid source is chosen. Unknown
session versions are rejected without changing their files. Source images must
remain at their recorded paths to inspect their original pixels.

Session schema 1 is the initial persisted format. Simulated demonstrations are not represented as real analyses. No destructive
migration is applied to unsupported session formats.

## Demo workspaces

Tile, batch, slide, and runtime demonstrations live in the collapsible
Demonstrations sidebar group. The app opens directly to Single Tile with MLX selected; the
Overview and simulated Case Archive have been removed. Analysis settings use
a separate native sheet. Batch images use a resizable image browser alongside
a large preview, with predictions and review in the trailing results inspector,
and subtype distributions expand on demand. Real saved analyses remain
available through the Analysis Actions toolbar menu. Demo predictions and timings are simulated and
labeled. No Grad-CAM output is fabricated. Aegis is a research prototype, not a
certified medical device.

## Verification

```sh
swift build
swift test

# Optional integration checks from the full backend checkout
.venv-swift/bin/python -m pytest tests/test_mlx_backend.py -q
.venv-swift/bin/python ../Aegis-macOS/IntegrationTests/verify_worker.py "$PWD"
```

The integration test requires exported bundles and the bundled sample tiles.
It verifies pause/resume, mixed success/failure, retry without rerunning good
files, immutable settings, MLX slide inference, spatial metadata, and original
tile cropping. See `GUI_VALIDATION.md` for the manual GUI checks and limits.

For region-backed large slides, also install `.[wsi]`; ordinary PIL fallback is
limited to 16 million pixels. Background, QC rejection and unscanned tiles have
no measured cancer probability. Tile percentages are not physical tumor areas.

Portable exports omit original images and verify archive contents on import.
Relink Source validates identical successful-source content. To move an imported
session to a different Python/project location, choose matching local models and
Use Runtime for Saved Session; fingerprints must match. Older sessions without
source identities remain viewable/exportable, with new analysis required for
safe inference.

## License

Copyright © 2026 Ranveer Soni. Aegis for macOS is distributed under the [GNU General Public License version 3 only](LICENSE) (`GPL-3.0-only`), without warranty. The separate [Aegis model repository](https://github.com/AegisOSS/Aegis) remains MIT-licensed. Model weights have their own terms.
