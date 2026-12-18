"""Check preference migration, weekly totals, and timer notification boundaries on macOS."""
from pathlib import Path
import subprocess
import tempfile
from swift_model_source import model_source

root = Path(__file__).resolve().parents[1]
shared = model_source(root)
helpers = 'func visibleRecords' + (root / 'Tsumilog/DarkViews.swift').read_text().split('func visibleRecords', 1)[1].split('struct RootView', 1)[0]
source = shared + helpers
source += (root / 'Tsumilog/TimerLayout.swift').read_text()
source += (root / 'Tsumilog/TimerNotifications.swift').read_text()
source += '\nfunc timeLabel' + (root / 'Tsumilog/Views.swift').read_text().split('func timeLabel', 1)[1].split('struct SettingsView', 1)[0]
source += '\nfunc clockText' + (root / 'Tsumilog/DarkViews.swift').read_text().split('func clockText', 1)[1].split('func visibleRecords', 1)[0]
source += (root / 'tests/PreferencesTests.swift').read_text()
with tempfile.TemporaryDirectory() as folder:
    path = Path(folder) / 'main.swift'
    path.write_text(source)
    subprocess.run(['swift', str(path)], check=True)
