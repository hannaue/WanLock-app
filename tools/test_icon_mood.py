from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    test = Path(tmp)/'main.swift'
    test.write_text((root/'Tsumilog/IconMood.swift').read_text() + (root/'tests/IconMoodTests.swift').read_text())
    subprocess.run(['swift', str(test)], check=True)
