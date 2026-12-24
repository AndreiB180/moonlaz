"""Puts the page together in _build/viewer. Run it at the top of the repository:

    python viewer/build.py
    python -m http.server --directory _build/viewer
"""

import pathlib
import shutil
import subprocess

SITE = pathlib.Path("_build/viewer")

subprocess.run(["moon", "build", "--release", "--target", "js", "viewer/app"], check=True)
shutil.rmtree(SITE, ignore_errors=True)
shutil.copytree("viewer/web", SITE)
shutil.copy("_build/js/release/build/AndreiB180/laz-viewer/app/app.js", SITE / "moonlaz.js")
shutil.copy("viewer/data/grand-teton-river.laz", SITE)
