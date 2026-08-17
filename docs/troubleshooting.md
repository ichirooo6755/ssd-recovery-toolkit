# つまずきポイント集（実体験）

## 1. `cr3,enable` は存在しない

PhotoRec の options に Canon CR3 は独立エントリとして無い。CR3 は MOV(ISOBMFF) コンテナなので、
`mov,enable` にすれば拾える。

```
# NG
partition_gpt,2,options,fileopt,everything,disable,cr3,enable,search

# OK
partition_gpt,2,options,fileopt,everything,disable,mov,enable,jpg,enable,search
```

## 2. macOS には `timeout` コマンドが無い

`brew install coreutils` で `gtimeout` が入るが、スクリプトから外すのが簡単。

## 3. `df /` は 512バイトブロック、`df -k /` は 1KiBブロック

GB 換算するときは必ず `df -k`。忘れるとサイズが2倍表示される。

```bash
# 誤: FREE=$(df / | awk 'NR==2{printf "%.1f",$4/1048576}')  # 実際の2倍
# 正: FREE=$(df -k / | awk 'NR==2{printf "%.1f",$4/1048576}')
```

## 4. photorec が親プロセス道連れで死ぬ問題

- 症状: bash スクリプトを `kill` すると子の photorec も死ぬ → スキャン最初からやり直し
- 原因: `nohup` は **SIGHUP は防ぐが SIGTERM は防がない**。プロセスグループが同じなら SIGTERM が伝播
- 対策: `nohup` + `setsid` で新セッションを切る、または `disown` する

```bash
# より確実な起動法
nohup setsid photorec ... &
disown
```

## 5. photorec のログはターミナルエスケープコードだらけ

進捗パースするなら `strings` で剥がしてから grep。

```bash
strings "$LOG.photorec" | grep -oE '[0-9]{7,9}-[0-9]{7,9}' | tail -1
```

## 6. rclone `--ignore-existing` はパス一致で判定する

同名ファイルでもパスが違えば別物と判定される。

- 前回: `photorec_raw/photorec.1/f123.cr3`
- 今回: `photorec_raw/photorec.78/f123.cr3` → **重複扱いされず再アップロード**

対策: 全ファイルを **フラットなディレクトリ** (`all-files/`) に集約する、または
Drive の全ファイル名リストを取ってきて basename 突合で事前削除する。

```bash
# Drive の全ファイル名を basename 化して取得
rclone lsf remote:path/ --recursive --files-only | \
  sed 's|.*/||' | sort -u > drive-names.txt

# ローカルの同名ファイルを削除
find ./local-dir -type f | while read f; do
  grep -qxF "$(basename "$f")" drive-names.txt && rm "$f"
done
```

## 7. photorec のファイル名はバイトオフセット由来

`f149440256.cr3` の `149440256` はセクタ内のバイトオフセット。
**同じディスクを何度スキャンしても同じ名前になる** ので、名前で重複判定が可能。

## 8. sudo で背景プロセスを起動するときは `nohup` 必須

```bash
# NG: TTY が閉じると死ぬ
sudo bash script.sh &

# OK
sudo nohup bash script.sh > /tmp/out.log 2>&1 &
```

## 9. Google Drive API の共有 client_id はレート制限が厳しい

デフォルト rclone は他のユーザーと共有の OAuth client_id を使う。
混雑時は 数十KB/s まで落ちる。自作 client_id にすれば 10-15 MiB/s 出る。
→ 詳細は [setup-rclone-custom-oauth.md](./setup-rclone-custom-oauth.md)

## 10. Mac をスリープさせない

長時間ジョブなら必須:

```bash
caffeinate -dim &
# -d: display sleep 防止
# -i: idle sleep 防止
# -m: disk sleep 防止
```
