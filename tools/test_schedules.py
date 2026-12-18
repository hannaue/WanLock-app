from pathlib import Path
import tempfile,subprocess
from swift_model_source import model_source
root=Path(__file__).resolve().parents[1]
source=model_source(root)
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'main.swift';p.write_text(source+(root/'tests/ScheduleTests.swift').read_text())
 subprocess.run(['swift',str(p)],check=True)
