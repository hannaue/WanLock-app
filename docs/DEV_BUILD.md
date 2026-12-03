# 開発用ビルドを自分の iPhone に入れる(Mac なし)

審査も Family Controls の配布申請もいらない方法です。入れられるのは登録した iPhone だけです。

```
Windows(このフォルダ)            GitHub Actions(クラウドの Mac)          Vercel            iPhone
tools/apple_setup.py  ──Secrets──▶  署名してビルド(Dev Build)  ──▶  インストールページ ──▶ Safari で入れる
```

## 1. App Store Connect の API キー(最初の1回)

1. https://appstoreconnect.apple.com/access/integrations/api を開く
2. 「Team Keys」でキーを作る。名前は `WanLock CI`、アクセスは **Admin**
3. **Key ID** と、ページ上部の **Issuer ID** を控える
4. 「Download」で `AuthKey_XXXXXXXXXX.p8` を保存(1回しかダウンロードできない)
5. このフォルダに `.secrets/` を作り、`.p8` を入れる
6. `.secrets/config.json` を作る(Team ID は https://developer.apple.com/account の Membership details にある)

```json
{ "key_id": "XXXXXXXXXX", "issuer_id": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", "team_id": "XXXXXXXXXX" }
```

`.secrets/` は Git に入りません。中身は人に見せないでください。

## 2. iPhone を登録する

1. iPhone を USB で PC につなぎ、「Apple Devices」アプリ(または iTunes)で iPhone を開く
2. シリアル番号の表示をクリックすると UDID に切り替わるので、コピーする
3. 次を実行する

```powershell
python tools/apple_setup.py check
python tools/apple_setup.py device "My iPhone" 00008110-XXXXXXXXXXXXXXXX
```

## 3. 開発用の証明書と GitHub の Secrets

```powershell
python tools/apple_setup.py cert
python tools/apple_setup.py secrets
```

`.secrets/github-secrets/` に、GitHub に登録する値がファイルで出てきます。
https://github.com/hannaue/WanLock-app/settings/secrets/actions の「New repository secret」で、
ファイル名(`.txt` を除く)を名前、ファイルの中身を値として登録します。

| 名前 | 中身 |
|---|---|
| `APPLE_TEAM_ID` | Team ID |
| `ASC_KEY_ID` | API キーの Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8` | API キー(base64) |
| `DEV_CERT_P12` | 開発用証明書(base64) |
| `DEV_CERT_PASSWORD` | 証明書のパスワード |
| `INSTALL_PATH_TOKEN` | インストールページの URL の一部(推測されにくい文字列) |
| `VERCEL_TOKEN` | Vercel のアクセストークン(4 で作る) |
| `VERCEL_ORG_ID` | Vercel のチーム ID(4 で調べる) |
| `VERCEL_PROJECT_ID` | Vercel のプロジェクト ID(4 で作る) |
| `INSTALL_DOMAIN` | 例: `example.vercel.app` |

## 4. インストールページの置き場所(Vercel)

1. Vercel にプロジェクトを作る
2. https://vercel.com/account/settings/tokens でトークンを作り、`VERCEL_TOKEN` に登録
3. プロジェクトの Settings で Project ID と Team ID を確認して登録
4. `INSTALL_DOMAIN` に実際のドメインを登録

## 5. ビルドして入れる

1. https://github.com/hannaue/WanLock-app/actions/workflows/dev-build.yml の「Run workflow」
2. 終わったら、iPhone の Safari で `https://<INSTALL_DOMAIN>/<INSTALL_PATH_TOKEN>/` を開いて「インストール」
3. 初回だけ: 設定 → プライバシーとセキュリティ → **デベロッパモード** をオン → 再起動

## 注意

- 開発用ビルドの期限は、証明書と開発用プロファイルの期限(最長1年)までです
- 新しい iPhone を足したら `device` で登録して、もう一度 Dev Build を動かします
- Family Controls(アプリのブロック)は開発用でも動きます。TestFlight / App Store には配布用の申請が別に必要です
