from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Tsumilog/Shared.swift').read_text().split('enum StudyDisk')[0]
source='\n'.join(line for line in source.splitlines() if not line.startswith('import '))
# Framework selection tokens are irrelevant to ledger tests on macOS.
stub='import Foundation\nstruct FamilyActivitySelection: Codable {}\n'
with tempfile.TemporaryDirectory() as folder:
 p=Path(folder)/'main.swift'; p.write_text(stub+source+('func visibleRecords'+(root/'Tsumilog/DarkViews.swift').read_text().split('func visibleRecords',1)[1].split('struct RootView',1)[0])+(root/'tests/LedgerTests.swift').read_text())
 subprocess.run(['swift',str(p)],check=True)
