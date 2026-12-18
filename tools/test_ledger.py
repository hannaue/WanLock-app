from pathlib import Path
import subprocess, tempfile
from swift_model_source import model_source
root=Path(__file__).resolve().parents[1]
source=model_source(root)
with tempfile.TemporaryDirectory() as folder:
 p=Path(folder)/'main.swift'; p.write_text(source+('func visibleRecords'+(root/'Tsumilog/DarkViews.swift').read_text().split('func visibleRecords',1)[1].split('struct RootView',1)[0])+(root/'tests/LedgerTests.swift').read_text())
 subprocess.run(['swift',str(p)],check=True)
