# macOS GUI validation — 2026-11-15

Performed on this Apple Silicon Mac using the built Swift executable and native
macOS accessibility actions. No web preview was used.

| Flow | Result |
| --- | --- |
| Navigate all seven workspaces through native menus | Passed |
| Open a real tile through NSOpenPanel and run analysis | Passed; both stages reported MLX / Metal and model SHA-256 fingerprints |
| Native CSV save panel | Passed; saved file exists with the analyzed row |
| Native export-folder picker | Passed; copied reports/results into the chosen directory |
| Edit case notes and open saved-session picker | Passed; notes written to the session directory |
| Relaunch and restore previous session | Passed; saved results and settings restored |
| Missing source during restore | Passed; warning shown while saved results remained available |
| Run an 80-image folder through the GUI | Passed; 80 rows completed |
| Pause/resume during GUI batch | Passed; paused at 12/80, resumed to completion |
| Cancel paused GUI batch and resume saved job | Passed; resumed job completed all 80 rows |
| Run a real slide through the GUI | Passed; 4×4 tile grid and four image layers produced |
| Select slide tile row 6 | Passed; original 224×224 image crop generated at pixel (224,224) |
| Light/Dark appearance, 1100×740 window | Reviewed overview, real analysis, and sample workspaces; compact controls and scrollable results remain usable |
| End of testing | Test applications and workers terminated |

The integration test additionally verifies mixed valid/corrupt files,
retry-failed-only without rerunning a successful image, immutable job settings,
model fingerprints, MLX slide inference, and original tile cropping. The native
MLX suite passed 10 tests with installed bundles/checkpoints; Swift CSV tests
passed 4 tests.

## Limits of this validation

The slide test used a 768×768 PNG, not a clinical gigapixel SVS corpus. Table
selection and original-pixel inspection were exercised; pointer selection in
the spatial Chart and a full VoiceOver audit were not exhaustively tested.
No clinical-performance conclusion follows from these application checks.
