from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'main.swift';p.write_text((root/'Tsumilog/WidgetData.swift').read_text()+(root/'tests/WidgetTests.swift').read_text())
 subprocess.run(['swift',str(p)],check=True)
