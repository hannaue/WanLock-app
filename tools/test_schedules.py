from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[1]
source=(root/'Tsumilog/Shared.swift').read_text().split('enum StudyDisk')[0]
source='\n'.join(x for x in source.splitlines() if not x.startswith('import '))
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'main.swift';p.write_text('import Foundation\nstruct FamilyActivitySelection: Codable {}\n'+source+(root/'tests/ScheduleTests.swift').read_text())
 subprocess.run(['swift',str(p)],check=True)
