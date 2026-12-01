"""Runs the desk page's laser chase scoring tests (tests/laser_score_test.cjs) under node."""
import shutil
import subprocess
from pathlib import Path

import pytest


@pytest.mark.skipif(shutil.which("node") is None, reason="node isn't installed")
def test_laser_score_js():
    r = subprocess.run(["node", str(Path(__file__).with_name("laser_score_test.cjs"))], capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stdout + r.stderr
