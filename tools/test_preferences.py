"""Check preference migration, weekly totals, and timer notification boundaries on macOS."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
shared = (root / 'Tsumilog/Shared.swift').read_text().split('enum StudyDisk')[0]
shared = '\n'.join(line for line in shared.splitlines() if not line.startswith('import '))
helpers = 'func visibleRecords' + (root / 'Tsumilog/DarkViews.swift').read_text().split('func visibleRecords', 1)[1].split('struct RootView', 1)[0]
source = 'import Foundation\nstruct FamilyActivitySelection: Codable {}\n' + shared + helpers
source += (root / 'Tsumilog/TimerNotifications.swift').read_text()
source += (root / 'tests/PreferencesTests.swift').read_text()
with tempfile.TemporaryDirectory() as folder:
    path = Path(folder) / 'main.swift'
    path.write_text(source)
    subprocess.run(['swift', str(path)], check=True)
