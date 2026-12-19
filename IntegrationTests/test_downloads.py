import hashlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources/Aegis/Resources"))
from workstation import ensure_weights, fetch_weight, parser


class DownloadTests(unittest.TestCase):
    def test_install_and_reuse(self):
        with tempfile.TemporaryDirectory() as root, patch("urllib.request.urlopen", return_value=io.BytesIO(b"test")) as fetch:
            target = Path(root) / "weights"
            fetch_weight("https://example.org", target, hashlib.sha256(b"test").hexdigest())
            fetch_weight("https://example.org", target, "different")
            self.assertEqual(target.read_bytes(), b"test")
            fetch.assert_called_once()

    def test_corruption_leaves_no_files(self):
        with tempfile.TemporaryDirectory() as root, patch("urllib.request.urlopen", return_value=io.BytesIO(b"broken")):
            with self.assertRaises(ValueError):
                fetch_weight("https://example.org", Path(root) / "weights", "wrong")
            self.assertEqual(list(Path(root).iterdir()), [])

    def test_custom_paths_are_never_substituted(self):
        with tempfile.TemporaryDirectory() as root, patch("urllib.request.urlopen") as fetch:
            args = parser().parse_args(["--project", root, "--input", root, "--output", root,
                                        "--mode", "tile", "--backend", "mlx",
                                        "--stage1-bundle", "custom1.npz", "--stage2-bundle", "custom2.npz"])
            ensure_weights(Path(root), args)
            fetch.assert_not_called()
