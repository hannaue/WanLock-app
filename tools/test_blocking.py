"""Execute the real shield-application function against in-memory settings stores."""
from pathlib import Path
import subprocess
import tempfile
from swift_model_source import model_source

root = Path(__file__).resolve().parents[1]
stub = (root / 'tests/ManagedSettingsStub.swift').read_text()
shared = (root / 'Tsumilog/Shared.swift').read_text()
apply = '    static func apply(' + shared.split('    static func apply(', 1)[1].split('\n}\n', 1)[0]
stores = '\n'.join(f'    static let {name} = MockSettingsStore()' for name in ['shield', 'scheduledShield', 'limitShield', 'removal'])
source = model_source(root, frameworks_stub=stub)
source += '\nenum StudyDisk {\n' + stores + '\n' + apply + '\n}\n'
source += (root / 'tests/BlockingTests.swift').read_text()
with tempfile.TemporaryDirectory() as folder:
    path = Path(folder) / 'main.swift'
    path.write_text(source)
    subprocess.run(['swift', str(path)], check=True)
