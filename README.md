# ssd-recovery-toolkit

macOS で外付け SSD から削除写真(RAW/JPG)を全件復旧して、Google Drive に自動アップロードするツール群。

**Canon R10 の CR3(RAW) を約1万枚、160GB分、実際にこの構成で全件復旧しました。**

## 特徴

- **並行動作**: PhotoRec のスキャンと rclone のアップロードを同時実行
- **ディスク自動管理**: 空きが少なくなったら SIGSTOP で photorec を一時停止、回復したら再開
- **重複スキップ**: Drive 上のファイル名一覧を突合して、既にある分は再アップロードしない
- **クラッシュ復元**: 途中で止まってもローカルに残ったファイルから再開できる

## 必要なもの

- macOS (Apple Silicon 動作確認済み)
- Homebrew
- Google Drive のアカウント（GBの残量が復旧サイズ以上ある事）
- 復旧作業用に**別ディスク**の空き（元SSDと同容量くらい欲しい）

## セットアップ

```bash
# 依存インストール
brew install testdisk rclone

# rclone のカスタム OAuth 設定（レート制限対策、超重要）
# → docs/setup-rclone-custom-oauth.md を参照
rclone config

# 元SSDのデバイス名を確認
diskutil list
# 例: /dev/disk6 が外付け SSD

# スクリプトを配置
mkdir -p ~/ssd-recovery
cp scripts/*.sh ~/ssd-recovery/
```

## 使い方

### 1. スクリプト内のパラメータを自分の環境に合わせる

`scripts/ssd-auto-recovery.sh` の以下を編集:

```bash
STAGING="$HOME/SSD-Recovery-Staging"  # ローカル一時保存先
REMOTE="ssd-recovery:SSD復旧/photorec_raw"  # rclone remote名 と Drive上のパス
DEVICE="/dev/rdisk6"                  # 元SSDの raw device (r をつける)
PAUSE_GB=10                           # 空きがこれ未満で photorec 停止
RESUME_GB=50                          # 空きがこれ以上で photorec 再開
```

### 2. スリープ防止

```bash
caffeinate -dim &
```

### 3. 起動（放置でOK）

```bash
sudo nohup bash ~/ssd-recovery/ssd-auto-recovery.sh \
  > /tmp/recovery.log 2>&1 &
```

### 4. 進捗確認

```bash
bash ~/ssd-recovery/ssd-status.sh
```

出力例:

```
=========================================
 SSD復旧ステータス 09:10:23
=========================================
💾 ディスク空き: 108.3GB
🔍 SSDスキャン: 47.0% — photorec RN (pid=4333)
📂 ローカル未アップロード: 3490ファイル / 約52.1GB
☁️  アップロード中: photorec.123 88% — 13.397 MiB/s ETA 1m27s
   アップロード残り推定: 約1h04m (@13.7MiB/s)
☁️  Drive保存済み: 24594ファイル / 156.2 GiB
=========================================
```

## 動作原理

```
┌─────────────┐   カービング   ┌────────────────┐
│  元SSD       │ ─────────→   │  photorec.N/    │  ← photorec が
│  (RO mount)  │              │  ~/staging/     │    作り続ける
└─────────────┘              └────────────────┘
                                    │
                                    ↓
              ┌─────────────────────────────────┐
              │ 重複チェック (basename突合)      │  ← Drive にある名前は
              └─────────────────────────────────┘    ローカル削除
                                    │
                                    ↓
              ┌─────────────────────────────────┐
              │ rclone move (新規のみ)          │  ← ローカルから即消去
              └─────────────────────────────────┘
                                    │
                                    ↓
                             Google Drive

┌─────────────────────────────┐
│ ディスク監視ループ            │
│ - < 10GB: photorec に STOP  │
│ - ≥ 50GB: photorec に CONT  │
└─────────────────────────────┘
```

## つまずいた点まとめ

- `cr3,enable` は無い、`mov,enable` を使う
- `df` は 512バイトブロック、`df -k` は 1KiBブロック
- `nohup` は SIGHUP を防ぐが SIGTERM は防がない → プロセスグループに注意
- rclone 共有 client_id はレート制限が厳しい → カスタム OAuth 推奨
- photorec のログは ターミナルエスケープ混じり → `strings` で剥がす

詳しくは [docs/troubleshooting.md](./docs/troubleshooting.md)

## ライセンス

MIT

## 免責

**書き込み厳禁のディスクに書き込まないよう十分注意してください。**
本ツールで復旧できなかったデータの責任は負えません。試す前に必ず
`diskutil list` で対象デバイスを確認してください。
