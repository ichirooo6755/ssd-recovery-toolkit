# 外付けSSDから消した写真1万枚を、AIと自動化スクリプトで全部Google Driveに逃した話

誤って消したフォルダを、同じSSDには戻さず、空きのあるGoogle Driveへ流し込んだ記録です。
最初は「400枚くらい」と思っていた復旧が、蓋を開けたら1万枚・160GB規模だった、というオチ付きです。

同じ状況になった人の参考になれば。

---

## 何が起きたか

外付けSSD（約500GB・exFAT）に、Canon R10 で撮った写真のフォルダが入っていました。
Lightroom で `2025_08_07` のような日付フォルダに RAW（`.CR3`）を分けて管理していたやつです。

これを **親フォルダごと誤って削除** しました。

ゴミ箱にも残っていない。Mac 本体の空きはわずか。同じ SSD に書き戻すのは論外（未復旧データを
上書きして壊す）── という状態からのスタートでした。

---

## 最初に決めたルール

復旧でいちばん大事なのは、**焦って元のディスクに書き込まないこと** です。

今回守ったルールはこれ:

1. **元の外付けSSDには復旧データを書かない**（読み取り専用／できればアンマウント）
2. **復旧先は別メディア**（今回は Google Drive の空きを利用）
3. Finder の Google Drive アプリ経由は使わない（アップロード前に内蔵SSDへキャッシュされ、空き不足で詰む）
4. スリープしない・SSDを抜かない・ネットは切らない

復旧作業自体は、AI（Claude Code）に Terminal 操作を任せて、私は「管理者パスワードを入れる」
「進捗を眺める」「文句を言う」役に回りました。おかげで **夜も走りっぱなし** で回せて、
半日で全件救出できています。

---

## 使った道具

| 役割 | ツール |
|------|--------|
| 削除済みファイルの探索 | TestDisk（Undelete） |
| ファイルの中身をシグネチャから掘る | **PhotoRec 7.2**（本命） |
| Google Drive へ直接アップロード | **rclone**（API 経由・カスタム OAuth） |
| ディスク管理・並行実行の司令塔 | **bash スクリプト**（SIGSTOP/CONT 制御） |
| 一時置き場 | Mac 内蔵 SSD の staging（100GB前後を回転） |

最初は TestDisk で「名前付きのフォルダ構造」で取ろうとしましたが、深い階層の削除エントリまでは
すくえず、**最終的には PhotoRec のシグネチャカービング + rclone 自動アップロード** の
組み合わせで全件回収しました。

---

## やってみて分かったこと（前半戦: TestDisk 編）

### 1. 名前で思い当たるフォルダが、写真庫とは限らない

最初に目についた削除済みフォルダ `!22` を復旧してみたら、中身は Web 用の小さなファイルだけ
（十数MB）。次に「本番」というフォルダも上げてみたら、こちらもパーティー用の HTML/CSS/画像で、
**Lightroom の RAW 庫ではありませんでした**。

「名前が怪しい＝写真が入っている」ではない、という地味に痛い学びです。

### 2. 「数万ヒットの CR3」は、枚数そのものではない

ディスクを生で読み、`.CR3` という文字列の出現を数えると、数万ヒット出ました。ただしこれは:

- 実ファイル本体
- Lightroom カタログ／索引に書かれたファイル名
- 同じ名前の重複

が混ざった数字です。「4万枚見つかった！」ではなかった、と後から整理しました。

一方で、索引の近くには確かに `2025_08_07` と `_MG_xxxx.CR3` / `IMG_xxxx.CR3` が並んでいて、
**かつてのライブラリ構成の痕跡** としては十分でした。

### 3. Lightroom の日付フォルダ名は手がかりになる

索引から拾えた規模の目安:

- 日付フォルダ名: 約 **224種**
- CR3ファイル名: 約 **9,900件**
- DNG: 約 **225件**

「400枚くらいかな」の申告に対して、実態は約1万枚。ここで方針を「全件救出」に切り替えました。

### 4. 構造を保つ復旧と、中身だけの復旧

理想は TestDisk で親フォルダごと Undelete し、そのまま Drive へ上げることです。実際には、
浅い階層のフォルダだけ取れて、本当に欲しい日付フォルダが深い削除エントリ側に残っている、
というズレがありました。

そこで **PhotoRec 中心に切り替え** ました。名前やフォルダ構成は失われますが、
「写真そのものが戻る」意味では効きます。あとから EXIF の撮影日で日付フォルダに振り分ければ、
おおむね元の構造に戻せます。

---

## 後半戦: PhotoRec + rclone 自動化

ここからが今回の本題です。

### 課題

- PhotoRec は 500GB SSD をなめると **数百 GB のローカル領域** を食う
- Mac の内蔵 SSD にそんな空きは無い（せいぜい 100 GB）
- 手動で「PhotoRec 止める → Drive にアップロード → 消す → PhotoRec 再開」を繰り返すのは非現実

### 設計

```
元SSD (RO, /dev/rdisk6)
   ↓ PhotoRec がシグネチャカービング
Mac ローカル staging (~/SSD-Recovery-Staging/photorec.N/)
   ↓ rclone が並行して即アップロード
Google Drive (SSD復旧/all-files/)
```

- **PhotoRec と rclone を並行**動作させる
- **ディスク空きが 10GB を切ったら photorec を `SIGSTOP` で一時停止**（スキャン位置を保持したまま）
- **50GB に回復したら `SIGCONT` で再開**
- rclone は `--min-age 60s` で PhotoRec が書き込み中のファイルを触らない
- Drive に上げ終わったファイルは即ローカルから削除（`rclone move`）

これを bash スクリプトでオーケストレーションします。

---

## 中核スクリプト（抜粋）

全部 GitHub に上げてありますが、ポイントだけ抜き出します。

### PhotoRec 起動

```bash
nohup photorec \
  /log /logname ~/SSD-Recovery-Staging/logs/photorec.log \
  /d ~/SSD-Recovery-Staging/photorec \
  /cmd /dev/rdisk6 \
  partition_gpt,2,options,fileopt,everything,disable,mov,enable,jpg,enable,tif,enable,search &
```

- `mov,enable` を必ず入れる（Canon CR3 は MOV/ISOBMFF コンテナ）
- `cr3,enable` は PhotoRec のオプションに **存在しません**（罠1）

### ディスク監視ループ

```bash
free_gb() { df -k / | awk 'NR==2{printf "%.1f",$4/1048576}'; }

while kill -0 "$PHOTOREC_PID" 2>/dev/null; do
  FREE=$(free_gb)
  if (( $(echo "$FREE < 10" | bc -l) )); then
    kill -STOP "$PHOTOREC_PID"    # 空き < 10GB で停止
  elif (( $(echo "$FREE >= 50" | bc -l) )); then
    kill -CONT "$PHOTOREC_PID"    # 空き ≥ 50GB で再開
  fi
  sleep 5
done
```

- `df /` は 512バイトブロック、`df -k /` は 1KiB ブロック。**忘れると空き容量が2倍に見えます**（罠2）

### 並行アップローダー

```bash
while true; do
  for dir in ~/SSD-Recovery-Staging/photorec*/; do
    [ -d "$dir" ] || continue
    rclone move "$dir/" "ssd-recovery:SSD復旧/all-files/" \
      --transfers 8 --min-age 60s --ignore-existing \
      --delete-empty-src-dirs --drive-chunk-size 64M
  done
  sleep 10
done &
```

### 重複スキップ（超重要）

PhotoRec のファイル名 `f<バイトオフセット>.cr3` は **セクタ由来で決定的** です。
同じ SSD を何度スキャンしても同じ名前が出ます。この性質を利用して basename で突合すれば、
再スキャン時の重複を弾けます。

```bash
# Drive上の全ファイル名を basename 化して取得
rclone lsf ssd-recovery:SSD復旧/ --recursive --files-only | \
  sed 's|.*/||' | sort -u > /tmp/drive-names.txt

# ローカルの同名ファイルを削除
find ~/SSD-Recovery-Staging/photorec.N/ -type f -mmin +1 | while read f; do
  grep -qxF "$(basename "$f")" /tmp/drive-names.txt && rm "$f"
done
```

`--ignore-existing` は **パス一致** で判定するため、`photorec.1/f123.cr3` と
`photorec.78/f123.cr3` を別物とみなしてしまうことに注意（罠3）。全部フラットな
`all-files/` に集約して basename 突合が正解です。

---

## 技術的にハマったところ（10連発）

1. **`cr3,enable` は無い** → `mov,enable` を使う
2. **`df` の単位問題** → 必ず `df -k`
3. **`nohup` は SIGHUP のみ保護** → SIGTERM は伝播する。プロセスグループに要注意
4. **photorec のログはターミナルエスケープ混じり** → `strings` で剥がしてから grep
5. **macOS には `timeout` コマンドが無い** → `brew install coreutils` で `gtimeout`
6. **rclone 共有 OAuth のレート制限** → 13 MB/s が数十 KB/s に落ちる。カスタム OAuth 一択
7. **sudo + 背景プロセスは `nohup` 必須** → TTY 閉じると即死
8. **PhotoRec のファイル名は決定的（セクタ由来）** → 再スキャン重複を basename で弾ける
9. **Drive API のパス一致判定** → フラットディレクトリ集約 + basename 突合が必要
10. **`caffeinate -dim` でスリープ防止** → 夜通し走らせるなら必須

一番痛かったのは **3の photorec 道連れ死亡**。親 bash を kill したときに、`nohup` してあった
photorec も一緒に死んで、**スキャンを 4回やり直しました**。合計で数時間ロス。
対策は `nohup` + `setsid` で別セッションにする、または `disown`。

---

## rclone のカスタム OAuth 設定（別記事並みに重要）

rclone のデフォルト設定は Google が全ユーザーに配布する **共有 client_id** を使います。
これが混雑しているとレート制限に引っかかり、アップロード速度が **13MB/s → 数十KB/s** まで
落ちます。「自分の回線遅いのかな…」と延々悩む前に、最初にカスタム OAuth を作りましょう。

手順:

1. https://console.cloud.google.com/ でプロジェクト作成
2. 「Google Drive API」を有効化
3. OAuth 同意画面 → External、テストユーザーに自分の Gmail を追加
4. 認証情報 → OAuth クライアントID → **デスクトップアプリ**
5. `client_id` と `client_secret` を控える
6. `rclone config` で remote 作成時に貼り付け

これだけで安定して 10-15 MiB/s 出ます。

---

## いま手元にあるもの（結果）

Google Drive 側に:

- **`SSD復旧_全件_2026-08-16/photorec_raw/all-files/`**: PhotoRec で回収した約1万枚の CR3 + JPG + TIF（約160GB）
- **`SSD復旧_全件_2026-08-16/undelete/`**: TestDisk で構造ごと救えた分（少数）
- **`SSD復旧_全件_2026-08-16/by-date/`**: EXIF 撮影日で日付フォルダに振り分けた分

元の外付けSSDは、復旧作業後に通常の読み書きマウントへ戻しています。
**消したデータの正式な保管場所は、元 SSD ではなく Drive 側** という整理です。

---

## 数字で振り返る

- **スキャン**: 実質フルスキャン1回 = 約 2-2.5 時間（500GB SSD）
- **アップロード**: 160GB を平均 12 MiB/s で約 4 時間
- **合計**: 半日で全件救出
- **ローカル使用量**: ピークで 50-60GB を回転（Mac 内蔵 SSD で足りた）

---

## 同じことをする人へ：最短の心得

1. 消した直後ほど、**元ディスクに何も書かない**
2. 復旧先は、元より余裕のある別メディア（クラウドでも可。ただしキャッシュ方式に注意）
3. まずはゴミ箱と、ファイル名が残る Undelete を試す
4. 名前で飛びつかず、中身を少量確認してから本番コピー
5. 構造が取れなければ、シグネチャ復旧＋撮影日フォルダで「使える状態」を作る
6. rclone は **最初に必ずカスタム OAuth** を作る（レート制限で泣かない）
7. 長時間かかるので、**電源・ネット・スリープ対策** をして放置する
8. `nohup` を過信しない（SIGHUP しか守らない）

---

## スクリプト一式（GitHub）

今回の自動化スクリプト・ステータス確認スクリプト・トラブルシューティングメモは
GitHub にまとめてあります:

```
https://github.com/ichirooo6755/ssd-recovery-toolkit
```

そのままコピペで動くはずです（デバイス番号とパスだけ書き換え）。

---

## おわりに

「消した写真を戻す」は、ドラマみたいに一発で終わることもあれば、フォルダ名の罠や索引の残骸と
格闘する地味な作業になることもあります。

今回は、AI に Terminal 操作を手伝わせながら、TestDisk / PhotoRec / rclone で
**構造があるものは構造のまま、無いものは日付フォルダに寄せて** Google Drive へ逃がす、
という進め方になりました。

途中で photorec を 4回死なせて泣きそうになりましたが、最終的には **1万枚・160GB を全件**
Drive に保存できています。

完全再現を保証するものではありませんが、「同じ SSD に書き戻すな」「別の広い場所へ流せ」
「並行動作とディスク管理は自動化しろ」は、かなり強い原則だと改めて感じました。

同じミスをした人の、少しでも助けになればうれしいです。

---

**免責**: 復旧作業は自己責任で。書き込み対象のデバイスを間違えると復旧不可能になります。
`diskutil list` を何度も確認してください。

**環境メモ**:
- 機種: Canon R10 / RAW は CR3
- ファイルシステム: exFAT の外付けSSD 500GB
- Mac: Apple Silicon MacBook Pro（内蔵SSD 約160GB空き）
- 復旧日: 2026-08-16 〜 2026-08-17
