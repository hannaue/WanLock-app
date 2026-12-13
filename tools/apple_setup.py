#!/usr/bin/env python3
"""WanLock の開発用ビルドに必要な Apple 側の準備を、Mac なし(Windows)で行う補助スクリプト。

App Store Connect API キーを使って、次のことをします。
  check                 API キーが使えるか確かめる
  cert                  開発用の証明書を作り、GitHub に登録する値を書き出す
  device 名前 UDID      iPhone を開発用に登録する
  secrets               API キーなど、GitHub に登録する残りの値を書き出す

必要なもの(すべて .secrets/ に置く。.secrets/ は Git に入らない)
  .secrets/config.json        {"key_id": "...", "issuer_id": "...", "team_id": "..."}
  .secrets/AuthKey_<key_id>.p8 App Store Connect からダウンロードした API キー

GitHub に登録する値は .secrets/github-secrets/<名前>.txt に書き出します。
画面やログには表示しません。
"""
import argparse
import base64
import json
import os
import secrets
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEC = ROOT / ".secrets"
OUT = SEC / "github-secrets"
CONFIG = SEC / "config.json"
API = "https://api.appstoreconnect.apple.com/v1"

# Git for Windows の openssl が "/CN=..." を Windows のパスに書き換えないようにする
ENV = {**os.environ, "MSYS_NO_PATHCONV": "1", "MSYS2_ARG_CONV_EXCL": "*"}


def openssl() -> str:
    exe = shutil.which("openssl")
    if not exe:
        for cand in (r"C:\Program Files\Git\usr\bin\openssl.exe", r"C:\Program Files\Git\mingw64\bin\openssl.exe"):
            if Path(cand).exists():
                exe = cand
                break
    if not exe:
        sys.exit("openssl が見つかりません。Git for Windows を入れてください。")
    return exe


def ssl(args, data=None) -> bytes:
    result = subprocess.run([openssl(), *args], input=data, capture_output=True, env=ENV)
    if result.returncode != 0:
        sys.exit("openssl エラー: " + result.stderr.decode(errors="replace"))
    return result.stdout


def load_config() -> dict:
    # GitHub Actions などでは環境変数から読む
    if os.environ.get("ASC_KEY_PATH"):
        conf = {"key_id": os.environ["ASC_KEY_ID"], "issuer_id": os.environ["ASC_ISSUER_ID"],
                "team_id": os.environ.get("TEAM_ID", ""), "p8": Path(os.environ["ASC_KEY_PATH"])}
        return conf
    if not CONFIG.exists():
        sys.exit(f"{CONFIG} がありません。docs/DEV_BUILD.md の手順で作ってください。")
    conf = json.loads(CONFIG.read_text(encoding="utf-8"))
    for key in ("key_id", "issuer_id", "team_id"):
        if not conf.get(key):
            sys.exit(f"config.json に {key} がありません。")
    p8 = SEC / f"AuthKey_{conf['key_id']}.p8"
    if not p8.exists():
        sys.exit(f"{p8.name} が .secrets/ にありません。")
    conf["p8"] = p8
    return conf


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(sig: bytes) -> bytes:
    """openssl が返す DER 形式の ECDSA 署名を、JWT 用の r||s(64バイト)に直す。"""
    if sig[0] != 0x30:
        raise ValueError("unexpected signature format")
    i = 2 if sig[1] < 0x80 else 2 + (sig[1] & 0x7F)
    out = b""
    for _ in range(2):
        if sig[i] != 0x02:
            raise ValueError("unexpected signature format")
        length = sig[i + 1]
        value = sig[i + 2:i + 2 + length]
        i += 2 + length
        out += value.lstrip(b"\x00").rjust(32, b"\x00")
    return out


def token(conf: dict) -> str:
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": conf["key_id"], "typ": "JWT"}).encode())
    payload = b64url(json.dumps({"iss": conf["issuer_id"], "iat": now, "exp": now + 1000, "aud": "appstoreconnect-v1"}).encode())
    message = f"{header}.{payload}".encode()
    sig = ssl(["dgst", "-sha256", "-sign", str(conf["p8"])], data=message)
    return f"{header}.{payload}.{b64url(der_to_raw(sig))}"


def api(conf: dict, method: str, path: str, body: dict | None = None) -> dict:
    request = urllib.request.Request(
        API + path,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + token(conf), "Content-Type": "application/json"},
    )
    try:
        # Apple が返事をしないまま止まることがあるので、60秒で切って、3回までやり直す
        for attempt in range(3):
            try:
                with urllib.request.urlopen(request, timeout=60) as response:
                    raw = response.read()
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError:
                raise
            except (urllib.error.URLError, TimeoutError, OSError) as error:
                if attempt == 2:
                    sys.exit(f"App Store Connect に接続できませんでした: {error}")
                print(f"  App Store Connect の返事がないので、やり直します({attempt + 1}/3)", flush=True)
                time.sleep(5)
        return {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        try:
            detail = "; ".join(e.get("detail") or e.get("title", "") for e in json.loads(detail).get("errors", []))
        except ValueError:
            pass
        sys.exit(f"App Store Connect API エラー({error.code}): {detail}")


def write_secret(name: str, value: str) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.txt").write_text(value, encoding="utf-8")
    print(f"  {name}  ->  .secrets/github-secrets/{name}.txt")


# ---------------------------------------------------------------- commands

def cmd_check(conf: dict) -> None:
    result = api(conf, "GET", "/bundleIds?limit=200&fields[bundleIds]=identifier,name")
    ids = sorted(item["attributes"]["identifier"] for item in result.get("data", []))
    devices = api(conf, "GET", "/devices?limit=200&fields[devices]=name,status")
    print("API キーは使えます。")
    print(f"  登録済みの Bundle ID: {len(ids)} 件 {', '.join(ids) if ids else ''}")
    print(f"  登録済みの端末: {len(devices.get('data', []))} 台")
    for d in devices.get("data", []):
        print(f"    - {d['attributes']['name']} ({d['attributes']['status']})")


def cmd_cert(conf: dict, store: bool = False) -> None:
    """開発用(store=True なら TestFlight / App Store 配布用)の証明書を作る。"""
    tag, kind, label, secret = ("dist", "DISTRIBUTION", "WanLock Distribution", "DIST") if store \
        else ("dev", "DEVELOPMENT", "WanLock Development", "DEV")
    key = SEC / f"{tag}_key.pem"
    csr = SEC / f"{tag}.csr"
    if not key.exists():
        ssl(["genrsa", "-out", str(key), "2048"])
    ssl(["req", "-new", "-key", str(key), "-out", str(csr), "-subj", f"/CN={label}/C=US"])
    csr_body = "".join(line for line in csr.read_text().splitlines() if "-----" not in line)

    result = api(conf, "POST", "/certificates", {
        "data": {"type": "certificates", "attributes": {"certificateType": kind, "csrContent": csr_body}}
    })
    attrs = result["data"]["attributes"]
    cer = SEC / f"{tag}.cer"
    cer.write_bytes(base64.b64decode(attrs["certificateContent"]))
    pem = SEC / f"{tag}_cert.pem"
    ssl(["x509", "-inform", "DER", "-in", str(cer), "-out", str(pem)])

    password = secrets.token_urlsafe(24)
    p12 = SEC / f"{tag}.p12"
    # macOS のキーチェーンが読める古い暗号方式で書き出す
    ssl(["pkcs12", "-export", "-inkey", str(key), "-in", str(pem), "-out", str(p12),
         "-passout", "pass:" + password, "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha1"])

    print(f"{'配布用' if store else '開発用'}の証明書を作りました({attrs.get('name', '')}、期限 {attrs.get('expirationDate', '?')[:10]})。")
    print("GitHub の Secrets に登録する値:")
    write_secret(f"{secret}_CERT_P12", base64.b64encode(p12.read_bytes()).decode())
    write_secret(f"{secret}_CERT_PASSWORD", password)


def cmd_device(conf: dict, name: str, udid: str) -> None:
    udid = udid.strip()
    result = api(conf, "POST", "/devices", {
        "data": {"type": "devices", "attributes": {"name": name, "udid": udid, "platform": "IOS"}}
    })
    print(f"iPhone を登録しました: {result['data']['attributes']['name']}")


def cmd_secrets(conf: dict) -> None:
    print("GitHub の Secrets に登録する値:")
    write_secret("APPLE_TEAM_ID", conf["team_id"])
    write_secret("ASC_KEY_ID", conf["key_id"])
    write_secret("ASC_ISSUER_ID", conf["issuer_id"])
    write_secret("ASC_KEY_P8", base64.b64encode(conf["p8"].read_bytes()).decode())
    token_file = OUT / "INSTALL_PATH_TOKEN.txt"
    if not token_file.exists():
        write_secret("INSTALL_PATH_TOKEN", secrets.token_urlsafe(18))
    else:
        print("  INSTALL_PATH_TOKEN はすでにあります(変えません)")


# アプリ本体と拡張機能: (Bundle ID, 名前, 必要な機能, プロファイル名)
TARGETS = [
    ("com.wanlock.app", "WanLock", ["APP_GROUPS", "FAMILY_CONTROLS"], "WanLock Dev App"),
    ("com.wanlock.app.monitor", "WanLock Monitor", ["APP_GROUPS", "FAMILY_CONTROLS"], "WanLock Dev Monitor"),
    ("com.wanlock.app.report", "WanLock Report", ["FAMILY_CONTROLS"], "WanLock Dev Report"),
    ("com.wanlock.app.widgets", "WanLock Widgets", ["APP_GROUPS"], "WanLock Dev Widgets"),
    ("com.wanlock.app.shield", "WanLock Shield", ["APP_GROUPS", "FAMILY_CONTROLS"], "WanLock Dev Shield"),
    ("com.wanlock.app.shieldaction", "WanLock Shield Action", ["APP_GROUPS", "FAMILY_CONTROLS"], "WanLock Dev Shield Action"),
]


def bundle_ids(conf: dict) -> dict:
    result = api(conf, "GET", "/bundleIds?limit=200&fields[bundleIds]=identifier,name")
    return {item["attributes"]["identifier"]: item["id"] for item in result.get("data", [])}


def cmd_ids(conf: dict) -> None:
    """Bundle ID を登録して、必要な機能(App Groups / Family Controls)をオンにする。"""
    existing = bundle_ids(conf)
    for identifier, name, caps, _ in TARGETS:
        if identifier not in existing:
            r = api(conf, "POST", "/bundleIds", {
                "data": {"type": "bundleIds", "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}}
            })
            existing[identifier] = r["data"]["id"]
            print(f"登録: {identifier}")
        bid = existing[identifier]
        have = {c["attributes"]["capabilityType"] for c in api(conf, "GET", f"/bundleIds/{bid}/bundleIdCapabilities").get("data", [])}
        for cap in caps:
            if cap in have:
                continue
            if cap == "FAMILY_CONTROLS":
                # API では付けられないので、developer.apple.com の Identifiers で
                # 「Family Controls (Development)」にチェックを入れる
                print(f"  {identifier}: Family Controls は Web の画面でオンにしてください")
                continue
            api(conf, "POST", "/bundleIdCapabilities", {
                "data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": cap},
                         "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}
            })
            print(f"  {identifier}: {cap} をオン")
        print(f"OK: {identifier}")


def store_profile_name(pname: str) -> str:
    return pname.replace(" Dev ", " Store ")


def cmd_profiles(conf: dict, install_dir: str | None, store: bool = False) -> None:
    """プロファイルを作り直す。
    開発用: 登録済みの iPhone と開発用証明書をすべて含める。
    store=True: TestFlight / App Store 用(iPhone の登録はいらない。配布用証明書を使う)。"""
    ids = bundle_ids(conf)
    kinds = "DISTRIBUTION,IOS_DISTRIBUTION" if store else "DEVELOPMENT,IOS_DEVELOPMENT"
    certs = [c["id"] for c in api(conf, "GET", f"/certificates?limit=200&filter[certificateType]={kinds}").get("data", [])]
    devices = [] if store else [d["id"] for d in api(conf, "GET", "/devices?limit=200&filter[platform]=IOS&filter[status]=ENABLED").get("data", [])]
    if not certs:
        sys.exit("配布用の証明書がありません(dist-cert を先に)。" if store else "開発用の証明書がありません(cert を先に)。")
    if not store and not devices:
        sys.exit("登録された iPhone がありません(device を先に)。")
    old = api(conf, "GET", "/profiles?limit=200&fields[profiles]=name").get("data", [])
    for identifier, _, _, pname in TARGETS:
        if store:
            pname = store_profile_name(pname)
        if identifier not in ids:
            sys.exit(f"{identifier} が未登録です(ids を先に)。")
        for p in old:
            if p["attributes"]["name"] == pname:
                api(conf, "DELETE", f"/profiles/{p['id']}")
        r = api(conf, "POST", "/profiles", {
            "data": {"type": "profiles", "attributes": {"name": pname, "profileType": "IOS_APP_STORE" if store else "IOS_APP_DEVELOPMENT"},
                     "relationships": {
                         "bundleId": {"data": {"type": "bundleIds", "id": ids[identifier]}},
                         "certificates": {"data": [{"type": "certificates", "id": c} for c in certs]},
                         **({} if store else {"devices": {"data": [{"type": "devices", "id": d} for d in devices]}})}}
        })
        attrs = r["data"]["attributes"]
        print(f"プロファイル: {pname}({'配布用' if store else f'端末 {len(devices)} 台'}、期限 {attrs.get('expirationDate', '?')[:10]})")
        if install_dir:
            for d in install_dir.split(os.pathsep):
                Path(d).mkdir(parents=True, exist_ok=True)
                (Path(d) / f"{attrs['uuid']}.mobileprovision").write_bytes(base64.b64decode(attrs["profileContent"]))


def cmd_testflight_check(conf: dict) -> None:
    """TestFlight に送る前に、App Store Connect の準備ができているか確かめる。"""
    ok = True
    apps = api(conf, "GET", "/apps?limit=200&fields[apps]=bundleId").get("data", [])
    if any(a["attributes"]["bundleId"] == TARGETS[0][0] for a in apps):
        print("OK: App Store Connect にアプリがあります")
    else:
        ok = False
        print("まだ: App Store Connect にアプリがありません(「アプリ」の ＋ で、Bundle ID を com.wanlock.app にして作る)")
    certs = api(conf, "GET", "/certificates?limit=200&filter[certificateType]=DISTRIBUTION,IOS_DISTRIBUTION").get("data", [])
    if certs:
        print("OK: 配布用の証明書があります")
    else:
        ok = False
        print("まだ: 配布用の証明書がありません(python tools/apple_setup.py dist-cert)")
    print("(スクリーンタイムの配布許可は API では確かめられません。アップルからのメールで確認してください)")
    if not ok:
        sys.exit(1)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check")
    sub.add_parser("cert")
    sub.add_parser("dist-cert", help="TestFlight / App Store 配布用の証明書を作る")
    sub.add_parser("testflight-check", help="TestFlight に送る準備ができているか確かめる")
    device = sub.add_parser("device")
    device.add_argument("name")
    device.add_argument("udid")
    sub.add_parser("secrets")
    sub.add_parser("ids")
    prof = sub.add_parser("profiles")
    prof.add_argument("--install", help="プロファイルを書き出すフォルダ(OS のパス区切りで複数可)")
    prof.add_argument("--store", action="store_true", help="TestFlight / App Store 用のプロファイルを作る")
    args = parser.parse_args()

    conf = load_config()
    if args.command == "check":
        cmd_check(conf)
    elif args.command == "cert":
        cmd_cert(conf)
    elif args.command == "dist-cert":
        cmd_cert(conf, store=True)
    elif args.command == "testflight-check":
        cmd_testflight_check(conf)
    elif args.command == "device":
        cmd_device(conf, args.name, args.udid)
    elif args.command == "secrets":
        cmd_secrets(conf)
    elif args.command == "ids":
        cmd_ids(conf)
    elif args.command == "profiles":
        cmd_profiles(conf, args.install, args.store)


if __name__ == "__main__":
    main()
