# WanLock

勉強中のアプリ利用を制限し、学習時間を積み重ねるiPhoneアプリです。

- 25分の勉強と5分の休憩。各フェーズで使えるアプリを選択
- 時間帯・曜日ごとのアプリブロック
- 学習記録、日・週・月・年のグラフ、CSV書き出し
- 今日の時間帯別グラフと今週の日別グラフのウィジェット
- 状況で表情が変わるマスコット、白と黒の昼夜切替
- ログイン不要。学習記録は端末内に保存

SwiftUI / Swift Charts / FamilyControls / DeviceActivity / ManagedSettings / WidgetKit。iOS 17以降、iPhone向け。

## ID

| 対象 | Bundle ID |
|---|---|
| アプリ | `com.wanlock.app` |
| モニター拡張 | `com.wanlock.app.monitor` |
| 利用状況レポート拡張 | `com.wanlock.app.report` |
| ウィジェット | `com.wanlock.app.widgets` |
| App Group | `group.com.wanlock.app` |

内部のプロジェクト名(フォルダ名・ターゲット名)は `Tsumilog` のままです。

## ビルド

Xcode プロジェクトは `tools/genproj.py` が生成します(`Tsumilog.xcodeproj` は Git に入れません)。

```
python3 tools/genproj.py                 # 署名なし
TEAM_ID=自分のTeamID python3 tools/genproj.py   # 自分のチームで署名
```

GitHub Actions の「iOS Build」を手動で動かすと、署名なしでビルドして、コンパイルが通るか確認します。

## 検証

```
python3 tools/test_ledger.py
python3 tools/test_widget.py
python3 tools/test_schedules.py
python3 tools/test_icon_mood.py
```

## 自分の iPhone に入れる(開発用ビルド)

Mac なしで、審査なしに自分の iPhone へ入れる手順は [docs/DEV_BUILD.md](docs/DEV_BUILD.md) にあります。
署名とビルドは GitHub Actions の「Dev Build」が行い、Bundle ID・App Group・開発用プロファイルは
ビルドのときに Xcode が自動で登録します。

## これから

- [x] Apple Developer Program に登録(有効になるのを待っている)
- [ ] 開発用ビルドを自分の iPhone に入れる
- [ ] Family Controls 配布用の申請 → TestFlight → App Store
