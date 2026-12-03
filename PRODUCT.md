# WanLock
<!-- impeccable:product-schema 1 -->
## Platform
ios
## Stack
SwiftUI, iOS 17+, Swift Charts, FamilyControls / ManagedSettings / DeviceActivity. Native iPhone target inferred from TestFlight request and existing development workflow.
## Users
勉強中のスマホ利用を制限し、学習の積み重ねを残したい人。
## Product Purpose
25分勉強・5分休憩を区切り、それぞれで許可したアプリを利用できる。学習時間を日別・累計グラフで記録する。
## Capabilities and Constraints
端末内保存。Screen Time認可が必要。配布にはFamily Controls distributionのApple承認が必要。OSの必須アプリやユーザーによる認可解除まで禁止する保証はしない。記録はタイマーの経過時間で、実際の勉強行動を判定しない。1セット後は次の勉強を本人が開始する。
## Brand Commitments
ユーザー承認済み名称「WanLock」。最新指定は添付4画面の黒/紺/黄緑のUIを忠実に再現し、不要な文章を削除。自然で短い日本語を使う。

## Current Distribution
2026-11-28の最新指示で一般向けTestFlightへ変更。公開ベータのリンクから参加する。外部TestFlightのベータ審査を提出する。App Store本公開の依頼ではない。
## Widgets and Usage
アプリ内の実スクリーンタイムと学習ウィジェットを用意。ホームでは純正Screen Timeウィジェットを併用する方針をユーザーが承認済み。

## 最新の変更（2026-11-28）
最新の参考画像に合わせた丸いマスコット。タイマー文字色を変えると体色も変化。集中画面で穏やかな動きとまばたき。視差効果を減らす設定に対応。
時間帯と曜日ごとのアプリブロック。ホームで時間と対象アプリのアイコンを一覧表示。透過素材の下部ナビ。タイマーの文字・円・学習ウィジェットの色を設定から変更できる。
円は残り時間に連動。日本語表示。白と黒の昼夜自動切替（7〜19時が白）と固定モード。白黒の丸い犬。目標・達成率は不要との指定により撤去。ウィジェットは左が今日の時間帯別棒グラフ、右が今週の日別棒グラフ（月〜日）。
