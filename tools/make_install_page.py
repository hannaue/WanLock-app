#!/usr/bin/env python3
"""開発用ビルドを iPhone の Safari から入れるためのページを作る。

使い方:
  python3 tools/make_install_page.py --ipa build/export/WanLock.ipa --out dist \
      --base-url https://example.vercel.app/<token> --version 1.0 --build 12

dist/<token>/ に WanLock.ipa、manifest.plist、index.html を置く。
iPhone で index.html を開いて「インストール」を押すと入る(登録済みの iPhone だけ)。
"""
import argparse
import html
import shutil
from datetime import datetime, timezone, timedelta
from pathlib import Path
from urllib.parse import quote, urlparse
from xml.sax.saxutils import escape

BUNDLE_ID = "com.wanlock.app"
TITLE = "WanLock"


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--ipa", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--base-url", required=True, help="https://<domain>/<token>(最後の / なし)")
    p.add_argument("--version", default="1.0")
    p.add_argument("--build", default="1")
    a = p.parse_args()

    base = a.base_url.rstrip("/")
    path = urlparse(base).path.strip("/")
    target = Path(a.out) / path if path else Path(a.out)
    target.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(a.ipa, target / "WanLock.ipa")

    manifest = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>items</key>
  <array>
    <dict>
      <key>assets</key>
      <array>
        <dict>
          <key>kind</key><string>software-package</string>
          <key>url</key><string>{escape(base)}/WanLock.ipa</string>
        </dict>
      </array>
      <key>metadata</key>
      <dict>
        <key>bundle-identifier</key><string>{BUNDLE_ID}</string>
        <key>bundle-version</key><string>{escape(a.version)}</string>
        <key>kind</key><string>software</string>
        <key>title</key><string>{TITLE}</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
"""
    (target / "manifest.plist").write_text(manifest, encoding="utf-8")

    install = "itms-services://?action=download-manifest&url=" + quote(base + "/manifest.plist", safe="")
    built = datetime.now(timezone(timedelta(hours=9))).strftime("%Y-%m-%d %H:%M")
    size_mb = (target / "WanLock.ipa").stat().st_size / 1_000_000
    page = f"""<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>WanLock 開発用ビルド</title>
<style>
  :root {{ color-scheme: light dark; --bg: #f6f3ee; --fg: #1d1a16; --muted: #6f675d; --card: #ffffff; --accent: #2f8f4e; }}
  @media (prefers-color-scheme: dark) {{ :root {{ --bg: #121212; --fg: #f1efe9; --muted: #a59d92; --card: #1e1e1e; --accent: #5cc97f; }} }}
  body {{ margin: 0; font-family: -apple-system, "Hiragino Sans", sans-serif; background: var(--bg); color: var(--fg); }}
  main {{ max-width: 480px; margin: 0 auto; padding: 40px 20px 60px; display: grid; gap: 20px; }}
  h1 {{ margin: 0; font-size: 1.8rem; }}
  .meta {{ color: var(--muted); font-size: .9rem; margin: 4px 0 0; }}
  a.install {{ display: block; text-align: center; background: var(--accent); color: #fff; text-decoration: none;
              font-weight: 700; font-size: 1.1rem; padding: 16px; border-radius: 14px; }}
  section {{ background: var(--card); border-radius: 14px; padding: 16px 18px; line-height: 1.7; font-size: .95rem; }}
  h2 {{ font-size: 1rem; margin: 0 0 6px; }}
  ol {{ margin: 0; padding-left: 1.3em; }}
</style>
</head>
<body>
<main>
  <div>
    <h1>WanLock</h1>
    <p class="meta">開発用ビルド {html.escape(a.version)} ({html.escape(a.build)}) · {built} · {size_mb:.1f} MB</p>
  </div>
  <a class="install" href="{html.escape(install)}">インストール</a>
  <section>
    <h2>入らないとき</h2>
    <ol>
      <li>このページは iPhone の <b>Safari</b> で開いてください。</li>
      <li>入るのは、開発用に登録した iPhone だけです。</li>
      <li>初めてのときは「設定 → プライバシーとセキュリティ → デベロッパモード」をオンにして、iPhone を再起動します。</li>
    </ol>
  </section>
</main>
</body>
</html>
"""
    (target / "index.html").write_text(page, encoding="utf-8")

    (Path(a.out) / "vercel.json").write_text("""{
  "headers": [
    { "source": "/(.*)", "headers": [ { "key": "X-Robots-Tag", "value": "noindex, nofollow" } ] },
    { "source": "/(.*)\\\\.plist", "headers": [ { "key": "Content-Type", "value": "application/xml" } ] },
    { "source": "/(.*)\\\\.ipa", "headers": [ { "key": "Content-Type", "value": "application/octet-stream" } ] }
  ]
}
""", encoding="utf-8")
    (Path(a.out) / "index.html").write_text("<!doctype html><meta name=robots content=noindex><title>Not found</title>", encoding="utf-8")
    print(f"install page: {base}/")


if __name__ == "__main__":
    main()
