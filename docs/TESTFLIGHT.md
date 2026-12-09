# TestFlight で友達に配る

開発用ビルド(docs/DEV_BUILD.md)は、登録した iPhone にしか入りません。
TestFlight なら、リンクを開いた人が「TestFlight」アプリから入れられます(最大 1 万人)。

```
アップルの配布許可 + App Store Connect のアプリ + 配布用証明書
   ──▶ GitHub Actions「TestFlight」 ──▶ App Store Connect ──▶ TestFlight のリンク
```

## 1. スクリーンタイムの配布許可をもらう(いちばん時間がかかる)

WanLock はスクリーンタイムの仕組み(Family Controls)でアプリをブロックするので、
App Store や TestFlight で配るには、アップルの許可が必要です。

1. https://developer.apple.com/contact/request/family-controls-distribution を開く
2. 次の 5 つを、それぞれ申請する(1 つずつ送る)
   - `com.wanlock.app`
   - `com.wanlock.app.monitor`
   - `com.wanlock.app.report`
   - `com.wanlock.app.shield`
   - `com.wanlock.app.shieldaction`
3. 許可のメールが来るまで待つ(数日〜数週間)

許可が出ると、Certificates, Identifiers & Profiles の各 Identifier で
「Family Controls (Distribution)」が使えるようになります。

## 2. App Store Connect にアプリを作る

1. https://appstoreconnect.apple.com の「アプリ」→「＋」→「新規 App」
2. プラットフォーム: iOS / 名前: WanLock(使われていたら少し変える) / 言語: 日本語
3. バンドル ID: `com.wanlock.app` / SKU: `wanlock`(何でもよい)

## 3. 配布用の証明書と GitHub の Secrets

```powershell
python tools/apple_setup.py dist-cert
python tools/apple_setup.py testflight-check
```

`.secrets/github-secrets/` にできた 2 つを、
https://github.com/hannaue/WanLock-app/settings/secrets/actions の「New repository secret」で登録します。

| 名前 | 中身 |
|---|---|
| `DIST_CERT_P12` | 配布用証明書(base64) |
| `DIST_CERT_PASSWORD` | 証明書のパスワード |

(`APPLE_TEAM_ID` `ASC_KEY_ID` `ASC_ISSUER_ID` `ASC_KEY_P8` は開発用ビルドと同じものを使います)

## 4. iCloud を配布用に切りかえる(友達機能と iCloud の控え)

TestFlight のアプリは、iCloud の「本番(Production)」を使います。
開発用で使っている形(レコードの種類)を、本番にも作っておきます。

1. 開発用ビルドで、友達機能と記録の保存を一度使っておく(形が作られる)
2. https://icloud.developer.apple.com の CloudKit Console で `iCloud.com.wanlock.app` を開く
3. 「Deploy Schema Changes...」で、開発用の形を本番へ送る

## 5. ビルドして送る

1. https://github.com/hannaue/WanLock-app/actions/workflows/testflight.yml の「Run workflow」
2. 終わったら、App Store Connect の「TestFlight」に出るまで 10〜30 分待つ

## 6. 友達を招待する

1. App Store Connect の「TestFlight」→「外部テスト」の ＋ でグループを作る
2. ビルドを追加して、テスト内容を書いて「審査へ提出」(初回はアップルの確認が 1 日ほど)
3. 通ったら「公開リンク」をオンにして、そのリンクを友達に送る
4. 友達は App Store の「TestFlight」アプリを入れてから、リンクを開く

## うまくいかないとき

- 「Check App Store Connect」で止まる: 2 か 3 がまだです
- 「Archive」で family-controls のエラー: 1 の許可がまだです
- 「Upload」で止まる: 同じ番号のビルドがすでにあるときは、もう一度 Run workflow すると番号が進みます
