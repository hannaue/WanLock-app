"""Check shared-note isolation, rich block round trips and private-copy identities."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
models = (root / 'Tsumilog/Memo.swift').read_text().split('@MainActor final class MemoStore', 1)[0]
models = '\n'.join(line for line in models.splitlines() if not line.startswith('import '))
source = 'import Foundation\n' + models + '\n'
source += (root / 'Tsumilog/MemoShareData.swift').read_text()
source += (root / 'tests/MemoSharingTests.swift').read_text()
with tempfile.TemporaryDirectory() as folder:
    path = Path(folder) / 'main.swift'
    path.write_text(source)
    subprocess.run(['swift', str(path)], check=True)
