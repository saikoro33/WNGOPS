# WNGOPS（WebNewGOPS） · Lv.4 GDScript / Web

Godot 4.4.1 を対象にした純GDScript版。Python、外部AIプロセス、サーバー、Web Workerは不要です。既存のゲームルール・Lv.4 AI・リザルトを維持し、対戦モードを1つに統一しています。未公開配点の区分別個数は公開しません。

## PCで開く

1. Godot 4.4.1（Standard版、.NET版不要）で `project.godot` をインポート。
2. F6ではなくF5（メインシーン実行）で開始。
3. 対戦開始をクリックするか Enter キーを押し、カードをクリックまたは数字キー1〜9で選択。引き分けのみその場で相手札を表示し、全9戦後に全札を公開します。

## BGM

提供されたWNGOPSの音源をWeb向けOgg Vorbisに圧縮し、対局開始時に先頭から再生します。対局中は曲全体をループし、第9戦の終了時に停止します。タイトル・リザルトは無音です。再戦時は曲の先頭から再開します。

## GitHub Pagesで公開する

1. ZIPを展開し、`project.godot` と `.github` がリポジトリの直下に来るよう **中身全部（隠しファイル含む）** を GitHub の新しいリポジトリの main ブランチへ追加。
2. GitHubの Settings → Pages → Build and deployment → Source を **GitHub Actions** に設定。
3. Actions の **Test and publish WNGOPS** を実行（mainへのpushでも起動）。Godot取得、インポート、AI検証、ゲームシーン検証、旧Lv.3比較、Web書き出し、公開の順です。失敗時は公開しません。
4. 成功後は https://USERNAME.github.io/REPOSITORY/ でプレイできます。比較結果はActionsの ai-benchmark アーティファクトから取得できます。

Webプリセットは Compatibility (WebGL 2.0)・シングルスレッド。共有メモリ、COOP/COEPなどの専用HTTPヘッダを必要としない設定です。Web版は日本語の同梱フォントを使用します（ライセンスは fonts/）。グラフィックは既存UIのまま。GitHub Pagesへの実際のアップロードはまだ行っていません。

## 自分でWebを書き出す

Godotエディタで同じバージョンのエクスポートテンプレートをインストールし、Project → Export → Web で Export Project。出力は build/web/index.html と同じフォルダの wasm、pck、js 等です。ローカルのHTTPサーバーで開いてください（file:// で開かない）。GitHub Pagesには出力一式が必要です。

CLIの場合：

```sh
mkdir -p build/web
godot --headless --path . --editor --import
godot --headless --path . --export-release Web build/web/index.html
```

## AI設定

`ai/config.json` を変更します。デバッグ表示はゲーム画面にはありません。

| 設定 | 初期値 | 意味 |
|---|---:|---|
| trials | 384 | Lv.4の最大モンテカルロ試行回数（R1〜R6）|
| ms | 550 | 探索の概算アクティブ時間上限、0で固定試行。推定と終盤全列挙は別途必要、早期ラウンドは最低16試行を優先 |
| slice_usec | 5000 | フレームへ協調的に制御を戻す目安（マイクロ秒） |
| seed | null | 整数なら再現用の探索種。再現比較は ms=0 と組み合わせる |
| log | false | trueで候補・推定・選択理由をGodot出力にJSON表示 |
| legacy | false | trueで旧Lv.3 AI |
| legacy_trials | 768 | 旧Lv.3の試行回数 |

## 検証

```sh
godot --headless --path . --editor --import
godot --headless --path . --script res://tests/test_ai.gd
godot --headless --path . --script res://tests/test_ui.gd
godot --headless --path . --script res://tests/benchmark.gd -- --matches=8 --trials=48 --legacy-trials=256 --reference=true --paired=false
```

比較用配点は旧Python版でも使用した8セット（今回は全試合で未公開個数を伏せます）。同一配点での席交換試験は `--paired=true`（既定）を使用。新規の再現可能な配点セットは `--reference=false`。出力は benchmark.json。試合数や計算予算を増やせます。

**検証状況と制限**は同梱の Update-Report.md を参照してください。Godot本体がこの作業環境にないため、GDScript実行・描画・Webエクスポートは未実施です。GitHub Actionsの実行結果が移植版の最初のネイティブ検証となります。
