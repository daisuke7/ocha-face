# Ocha Face（vívoactive 5 用ウォッチフェイス）

Muse アバター「おちゃ」を大きく表示するウォッチフェイス。サーバーから取得したセリフを吹き出しで表示し、表示中はおちゃがアニメーションする。

解説記事（Zenn）: [Muse CharmっぽくアバターをGarminで出してみた](https://zenn.dev/daisuke7/articles/95d0107862f93c)

アバター画像（`resources/drawables/` の `ocha.png`・`launcher_icon.png`・`working/w00〜w47.png`）は Muse（Meta AI）で生成。権利は主張しない。

コードは MIT License（`LICENSE`）。

レイアウト（390×390 前提、定数は `OchaFaceView.mc` 冒頭）:

- 上部: 心拍・歩数（y=34）
- 左: おちゃ（189×240、x=`AVATAR_X`=26、縦中央）
- 右: 日付・時刻パネル（x=`PANEL_X`=218、幅 `PANEL_W`=156、縦中央）。セリフを受信すると吹き出しに切り替わる。時刻フォントは NUMBER_MEDIUM → NUMBER_MILD → LARGE の順で幅に収まるものを選ぶ
- 下部: バッテリー・通知件数（y=322）

- 対象: `vivoactive5`（390×390 AMOLED、CIQ 5.2.0、watchFace メモリ上限 128 KB）
- SDK: connectiq-sdk-mac-9.3.0
- 画像（元素材はリポジトリ外。以下のパスは作者の手元の配置）: `../ocha-avatar/ocha-avatar-darkmode.webp`（1600×1600、背景 #000000）を `crop=960:1220:320:180` で切り出し、高さ 240px（189×240）に縮小
- セリフ表示中のアニメーション `resources/drawables/working/w00〜w47.png`: `../ocha-avatar/ocha-darkmode-working.mp4`（720×720、24fps、8 秒）を 6fps で 48 枚（8 秒ループ。`../ocha-gif/ocha-working-dark-120-lite.gif` と同じ fps・枚数）に間引き、`crop=520:660:90:60` → 189×240。机の白が黒画面で切れないよう、左 28px・右 20px・下 28px を黒へフェード。
  120px の GIF を 189×240 に拡大するとぼやけるため、GIF ではなく元の MP4 から切り出している。リソースは `packingFormat="jpg"`（`working/working.xml`）:

  ```sh
  F="min(1,X/28)*min(1,(W-1-X)/20)*min(1,(H-1-Y)/28)"
  ffmpeg -i ../ocha-avatar/ocha-darkmode-working.mp4 -vf "fps=6,crop=520:660:90:60,scale=189:240:flags=lanczos,format=rgb24,geq=r='r(X,Y)*$F':g='g(X,Y)*$F':b='b(X,Y)*$F'" -start_number 0 resources/drawables/working/w%02d.png
  ```

  | packingFormat | .prg サイズ（48 枚込み） |
  |---|---|
  | default（`dithering="none"`） | 2,778,284 bytes |
  | **jpg（採用）** | 847,676 bytes |
  | yuv | 1,236,332 bytes |
  | png | 3,888,172 bytes |

  jpg は SDK ドキュメント（Core_Topics/Resources.html「Bitmap Packing Formats」）で「fast to load」、png は「Slowest to load」。毎フレーム `loadResource` するので jpg を選んだ。

## Connect IQ SDK の用意

[Connect IQ の公式サイト](https://developer.garmin.com/connect-iq/overview/) から SDK Manager をダウンロードし、SDK Manager で次を入れる:

- SDK（このリポジトリは 9.3.0 で確認）
- Devices タブで vívoactive 5。デバイスと一緒にシミュレータ用フォント（Kosugi・Roboto）が `~/Library/Application Support/Garmin/ConnectIQ/Fonts/` に入り、吹き出しフォントの生成に使う

下のコマンド例の `SDK=` は、SDK Manager が入れた `~/Library/Application Support/Garmin/ConnectIQ/Sdks/` 以下の実際のフォルダ名に合わせる。

## ビルド

リポジトリに含めていないものを先に用意する:

1. `cp Secrets.mc.example source/Secrets.mc` して、`LINE_URL`（セリフ取得先）と必要なら `BASIC_USER` / `BASIC_PASS` を書き換える
2. 吹き出しフォントを生成する（「吹き出しフォント」の節の「再生成」。Connect IQ SDK Manager でデバイスのフォントをダウンロード済みであること）
3. 署名鍵を作る（既にあれば不要）:

   ```sh
   mkdir -p keys
   openssl genrsa -out keys/developer_key.pem 4096
   openssl pkcs8 -topk8 -inform PEM -outform DER -in keys/developer_key.pem -out keys/developer_key.der -nocrypt
   ```

```sh
SDK=~/Library/Application\ Support/Garmin/ConnectIQ/Sdks/connectiq-sdk-mac-9.3.0-2026-10-20-95888f262
"$SDK/bin/monkeyc" -f monkey.jungle -d vivoactive5 -o bin/ochaface.prg -y keys/developer_key.der -l 2 -w
```

シミュレータで動かすには、`"$SDK/bin/connectiq"` を起動してから `"$SDK/bin/monkeydo" bin/ochaface.prg vivoactive5`。

`keys/developer_key.der` はこのプロジェクト用に生成した署名鍵で、.gitignore 済み。後でストアに公開する場合は同じ鍵で署名し続ける必要があるので、バックアップしておくこと。

## 実機への転送（サイドロード）

1. vívoactive 5 を USB で Mac に接続する（MTP なので [OpenMTP](https://openmtp.ganeshrvel.com/) などが必要）
2. `bin/ochaface.prg` を時計の `GARMIN/APPS/` にコピーする
3. 切断後、時計の「ウォッチフェイス」設定で Ocha Face を選ぶ

## 表示仕様

| 項目 | 取得元 |
|---|---|
| 心拍 | `Activity.getActivityInfo().currentHeartRate`。null なら `ActivityMonitor.getHeartRateHistory` の最新サンプル |
| 歩数 | `ActivityMonitor.getInfo().steps` |
| バッテリー | `System.getSystemStats().battery`（30% 超で緑、15% 超で黄、それ以下で赤） |
| 通知 | `DeviceSettings.notificationCount`（1 件以上のときだけ表示）。`phoneConnected == false` なら「phone off」 |
| AOD | `requiresBurnInProtection` のときだけ、時刻のみを DK_GRAY で描き、毎分位置をずらす |

Android の通知は Garmin Connect アプリと時計の OS が処理しており、ウォッチフェイスとは無関係に動く。

## セリフ吹き出し（案A: ウォッチフェイスが直接取得）

- `source/OchaServiceDelegate.mc`: バックグラウンドサービス。`LINE_URL`（`source/Secrets.mc` で定義）を GET（`HTTP_RESPONSE_CONTENT_TYPE_JSON`）し、`{"code","id","text"}` を `Background.exit` で返す
- 取得間隔: 初回は `registerForTemporalEvent(Time.now())`（`getLastTemporalEventTime() == null` のとき）、以後 `Duration(5 * 60)`。5 分が API 上の最小値（Toybox.Background の registerForTemporalEvent）
- ウォッチフェイスでは起動時にも「前回実行から 5 分」の制限は解除されない（シミュレータで `InvalidBackgroundTimeException: Background time cannot be set less than 5 minutes since the last run` を確認）。`scheduleFetch()` はこれを catch して Duration 登録にフォールバックする
- `OchaFaceApp.onBackgroundData`: `id` が前回と違うときだけ `Storage` の `lineId` / `lineText` / `lineAt` を更新。HTTP コードは `lastCode` に保存（エラー時 -1 以外の負値等）
- 表示: `lineAt` から `BUBBLE_SECONDS`（180 秒）の間、右パネルを吹き出し＋小さい時刻に切り替え、左のおちゃを working のアニメーションに差し替える。サーバー側で `id` を変えれば再表示される
- アニメーション: ウォッチフェイスで `Timer` が使えるのは高電力モード（`onExitSleep`〜`onEnterSleep`、手首を上げて画面が点いている間）だけ（SDK `docs/Connect_IQ_Basics/App_Types.html`）。その間だけ `Timer` 167ms 周期で `requestUpdate` し、フレーム番号は `System.getTimer() / 167 % 48` で決める（描画が遅れても再生速度が変わらない）。低電力モード中は止め、AOD は従来どおり時刻のみ。フレームは表示中の 1 枚だけを保持する（前の参照を外してから次を `loadResource`）。シミュレータでのメモリ使用 17.0/123.8 KB（ピーク 18.7 KB）
- 毎フレーム全画面を描き直すため、折り返し結果（`wrapText`）とフォント選択（`bubbleFontFor`）は直前の 1 件をキャッシュしている
- 吹き出しが無いとき: 日付・時刻（位置・サイズは従来どおり）の下に、前回のセリフ（`lineText`）を吹き出しフォント 18px・LT_GRAY・幅 `LAST_LINE_W`=128px・最大 2 行（超過は「…」）で出す。同梱フォントに無い文字を含むセリフは出さない（FONT_XTINY だと大きすぎるため）
- 折り返し: 日本語は空白で区切れないため、1 文字ずつ `getTextWidthInPixels` で測って折り返す。行数超過時は末尾を「…」
  - 行頭禁則（`NO_START`: 、。）」！？ー…・ 小書き仮名など）: 追い出し。前の行の末尾の文字を一緒に次の行へ送る（送る文字も行頭禁則ならさらに遡る）。ぶら下げは吹き出しの枠からはみ出すため使わない
  - 行末禁則（`NO_END`: （「『【 など）: 次の行へ送る
  - 日本語の最終行が 1 文字だけになったら、前の行の末尾 1 文字（それが行頭禁則文字なら 2 文字）を送る。改行文字で終わった行と英単語には適用しない
  - 英単語の途中では直前の空白で折り返す（折り返す文字が ASCII のときだけ）
- 権限: `Background`, `Communications`
- BASIC 認証: `source/Secrets.mc`（.gitignore 済み）の `BASIC_USER` / `BASIC_PASS` を設定すると、`:headers` に `"Authorization" => "Basic " + StringUtil.encodeBase64(user + ":" + pass)` を付ける。`BASIC_USER` が空なら付けない。新しく clone したときは `cp Secrets.mc.example source/Secrets.mc`（無いとビルドが通らない）
  - 2026-12-08 にシミュレータで `https://httpbin.org/basic-auth/u/p` に対して確認: 正しい資格情報で `code=200`、誤ったパスワードで `code=-400`（401 応答の本文が JSON でないため、HTTP コードではなく `INVALID_HTTP_BODY_IN_NETWORK_RESPONSE` になる）
  - URL と資格情報は .prg に平文の定数として入る。.prg を配布しないこと
- 取得状態の表示（下段、バッテリーの右）: 直近の取得が失敗なら吹き出しアイコン＋応答コード（赤。例: 401、-400、-104）。成功しているが最後の成功（`okAt`）から 15 分（`FETCH_STALE_SECONDS`、取得 3 回分）以上経っていれば経過時間（灰。例: 25m、3h）。正常時と、まだ一度も取得していないときは出さない。スマホ未接続時は「phone off」があるので出さない
- 実機では Garmin Connect アプリ（Android）経由で通信するため、スマホ未接続時は取得されない

サーバーの応答形式（2026-12-08 時点）:

```json
{"id":3,"text":"接続できました。時計のおちゃ、稼働中です","updated_at":"2026-12-08T14:11:22+09:00","unchanged":false}
```

`id` と `text` だけを使う。`updated_at` と `unchanged` は未使用。

シミュレータ確認時の注意: Settings > Language が English のままだと `ww` フォントセットになり日本語が豆腐になる。Japanese (jpn) にすると `apac_jpn`（Kosugi）が使われる。

## 吹き出しフォント

vivoactive5 のシステムフォントは日本語の最小が FONT_XTINY = Kosugi 25px で、Scalable Font（`Graphics.getVectorFont`）も非対応（SDK 9.3.0 同梱 Device Reference の vivoactive5 にフォント表の Scalable 行が無い）。
そのため 18px のビットマップフォントを 2 つ作って .prg に同梱している。生成物（`resources/fonts/bubble_*.fnt` / `.png`）はリポジトリに含めないので、ビルド前に下の「再生成」を実行すること。

| リソース | 元フォント | 収録 | 用途 |
|---|---|---|---|
| `BubbleJp`（`bubble_jp.fnt`） | Kosugi Regular 18px | ASCII + JIS X 0208 非漢字（1〜8 区）+ 第 1 水準漢字 + `…〜～！？♪♡`、3,580 字 | 日本語を含むセリフ |
| `BubbleEn`（`bubble_en.fnt`） | Roboto Regular 18px | ASCII + `…`、96 字 | 英数字だけのセリフ |

- フォント選択（`bubbleFontFor`）: 全文字 ASCII（+改行・`…`）なら BubbleEn → BubbleJp に全文字あれば BubbleJp → それ以外（第 2 水準漢字・絵文字など）は FONT_XTINY。収録判定は `getTextWidthInPixels == 0`
- 折り返し: 1 文字ずつ測り、英単語の途中なら直前の空白で折り返す（禁則は「セリフ吹き出し」の節）
- アトラスは **8bit グレースケール（黒地に白）** で出すこと。RGBA（白＋アルファ）だと `antialias="true"` でも 1bit 相当に潰れる（SDK 同梱 `doc/docs/Core_Topics/Resources.html` の BMFont 推奨設定が 8bit・全チャンネル glyph）
- 1 行の字数: 日本語 7 字前後（XTINY では 5 字）
- .prg サイズ: 約 803 KB（フォント同梱前は約 144 KB、アニメーション追加前は約 512 KB）

再生成:

```sh
/usr/bin/python3 tools/make_charset.py > tools/charset.txt
FONTS=~/Library/Application\ Support/Garmin/ConnectIQ/Fonts
swift tools/mkfont.swift "$FONTS/Kosugi-Regular.ttf" 18 tools/charset.txt resources/fonts bubble_jp
swift tools/mkfont.swift "$FONTS/Roboto-Regular.ttf" 18 tools/charset_en.txt resources/fonts bubble_en
```

TTF は Connect IQ SDK Manager がダウンロードしたシミュレータ用フォント（Kosugi・Roboto とも Apache License 2.0）。

## 振動について

ウォッチフェイスからは振動できない。`Toybox.Attention`（`vibrate` を含む）の App Types は Audio Content Provider / Data Field / Glance / Watch App / Widget で、Watch Face は含まれない（SDK 9.3.0 同梱 `doc/Toybox/Attention.html`）。バックグラウンドの `Background.requestApplicationWake` もウォッチフェイスでは無視される（Toybox.Background API リファレンス）。

## デモ動画の心拍・歩数マスク

実機を撮った動画から上段の心拍・歩数（アイコンと数字）を毎フレーム追跡して塗りつぶす。ffmpeg / ffprobe のみで動く（numpy 不要）。

```sh
/usr/bin/python3 tools/mask_stats.py demo.mp4   # → demo_masked.mp4
```

赤いハート → 同じ高さの緑の靴 → その右の白い数字、の順に検出して矩形を決め、矩形のすぐ上の画面色で塗る（縁 6px をぼかす）。検出範囲（`SEARCH_X` / `SEARCH_Y`）は 808×844 の縦撮り動画に合わせてあるので、撮り方が大きく違えば調整する。終了時に「検出できず直前の矩形を使ったフレーム数」を出す。
