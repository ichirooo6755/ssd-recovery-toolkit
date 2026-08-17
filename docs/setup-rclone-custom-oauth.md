# rclone カスタムOAuth設定（Drive API レート制限対策）

## なぜ必要か

rclone のデフォルト設定は Google が全rcloneユーザーに配布する**共有 client_id** を使う。
これが混雑しているとレート制限に引っかかり、アップロード速度が **13MB/s → 数十KB/s** まで落ちる。

自分専用の OAuth client_id を作れば、この共有プールを避けて安定速度が出せる。

## 手順

### 1. Google Cloud Console でプロジェクト作成

1. https://console.cloud.google.com/ にログイン
2. 上部のプロジェクト選択 → 「新しいプロジェクト」
3. 名前は何でもよい（例: `rclone-ssd-recovery`）

### 2. Drive API を有効化

1. APIとサービス → ライブラリ
2. 「Google Drive API」を検索して有効化

### 3. OAuth 同意画面を設定

1. APIとサービス → OAuth 同意画面
2. User Type: **External**
3. アプリ名などを入力（自分しか使わないので適当でOK）
4. スコープは追加不要（rclone が起動時に要求する）
5. テストユーザーに自分の Gmail を追加

### 4. OAuth クライアント ID を作成

1. APIとサービス → 認証情報
2. 「認証情報を作成」→「OAuth クライアント ID」
3. アプリケーションの種類: **デスクトップアプリ**
4. 名前を入れて作成
5. `client_id` と `client_secret` が表示されるので保存

### 5. rclone に設定

```bash
rclone config
# 対話モードで:
# n) New remote
# name> ssd-recovery
# Storage> drive
# client_id> <さっき取得した client_id>
# client_secret> <さっき取得した client_secret>
# scope> 1 (Full access)
# service_account_file> (空欄でEnter)
# Edit advanced config? > n
# Use auto config? > n (SSH経由なら n、GUI環境なら y)
# ブラウザで認証してトークン取得
# Configure this as a team drive? > n
# Yes this is OK > y
```

### 6. 動作確認

```bash
rclone about ssd-recovery:
# Total: 15 TiB (Google Workspace の場合)
# Used: XX GiB
```

## トラブルシューティング

**「403 rateLimitExceeded」が出る**
→ 共有 client_id のまま使っている。上記手順でカスタムに切り替え。

**「invalid_grant」でtoken取得失敗**
→ OAuth同意画面のテストユーザーに自分のGmailを追加していない。

**設定ファイルが root 所有で読めない**
→ `sudo` でスクリプトを実行した場合に起きる。以下で修正:

```bash
sudo chmod 644 ~/.config/rclone/rclone.conf
```
