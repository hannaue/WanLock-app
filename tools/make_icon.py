"""Render app icons from the same native mascot used inside the timer."""
from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    binary = Path(tmp)/'render-icons'
    subprocess.run(['swiftc', '-parse-as-library', str(root/'Tsumilog/IconMood.swift'), str(root/'Tsumilog/DogFace.swift'), str(root/'tools/render_mascot_icons.swift'), '-o', str(binary)], check=True)
    subprocess.run([str(binary), str(root)], check=True)
for icon in (root/'Tsumilog/Assets.xcassets').glob('AppIcon*.appiconset'):
    source = icon/'Rendered.png'
    subprocess.run(['swift', str(root/'tools/make_icon.swift'), str(source), str(icon/'AppIcon.png')], check=True)
    source.unlink()
