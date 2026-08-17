#!/bin/bash
# SSD 自動復旧: PhotoRec + rclone を並行実行し、ディスクを枯渇させない
#
# 前提:
#   - macOS + Homebrew版 photorec (brew install testdisk)
#   - rclone がインストール済み (brew install rclone)
#   - rclone remote 名: ssd-recovery (Google Drive)
#   - 復旧元: /dev/rdisk6 (raw device, RO でマウント推奨)
#
# 使い方:
#   sudo nohup bash ssd-auto-recovery.sh > /tmp/recovery.log 2>&1 &

set -u

STAGING="$HOME/SSD-Recovery-Staging"
RCLONE="$(command -v rclone)"
CONF="$HOME/.config/rclone/rclone.conf"
REMOTE="ssd-recovery:SSD復旧/photorec_raw"
LOG="$STAGING/logs/auto-recovery.log"
PAUSE_GB=10       # この空き未満で photorec 停止
RESUME_GB=50      # この空き以上で photorec 再開
DRIVE_NAMES="/tmp/drive-filenames.txt"
DEVICE="/dev/rdisk6"

mkdir -p "$STAGING/logs"
log() { echo "$(date '+%Y-%m-%dT%H:%M:%S%z') $*" | tee -a "$LOG"; }
free_gb() { df -k / | awk 'NR==2{printf "%.1f",$4/1048576}'; }

# ---------- 重複スキップ用: Drive上のファイル名一覧を取得 ----------
refresh_drive_list() {
  log "Drive既存ファイル名を取得中..."
  "$RCLONE" lsf "$REMOTE/" \
    --config "$CONF" --recursive --files-only 2>/dev/null | \
    sed 's|.*/||' | sort -u > "$DRIVE_NAMES"
  log "Drive既存: $(wc -l < "$DRIVE_NAMES" | tr -d ' ')ファイル"
}

delete_local_dupes() {
  local dir="$1"
  [ -f "$DRIVE_NAMES" ] || return
  local tmp_local; tmp_local=$(mktemp)
  find "$dir" -type f -not -name "report.xml" -mmin +1 2>/dev/null | \
    while read -r f; do basename "$f"; done | sort > "$tmp_local"
  local dupes; dupes=$(comm -12 "$tmp_local" "$DRIVE_NAMES" 2>/dev/null)
  rm -f "$tmp_local"
  [ -z "$dupes" ] && return
  local count=0
  while IFS= read -r fname; do
    find "$dir" -name "$fname" -mmin +1 -delete 2>/dev/null && count=$((count+1))
  done <<< "$dupes"
  [ "$count" -gt 0 ] && log "重複削除: ${count}ファイル ($(basename "$dir"))"
}

# ---------- バックグラウンドアップローダー ----------
background_uploader() {
  local last_refresh=0
  while true; do
    local uploaded=0
    local now; now=$(date +%s)
    if [ $((now - last_refresh)) -gt 1800 ] || [ ! -f "$DRIVE_NAMES" ]; then
      refresh_drive_list
      last_refresh=$now
    fi
    for dir in "$STAGING"/photorec*/; do
      [ -d "$dir" ] || continue
      name=$(basename "$dir")
      delete_local_dupes "$dir"
      count=$(find "$dir" -type f -not -name "report.xml" -mmin +1 2>/dev/null | wc -l | tr -d ' ')
      [ "$count" -eq 0 ] && continue
      log "upload $name ($count files) free=$(free_gb)GB"
      "$RCLONE" move "$dir/" "$REMOTE/all-files/" \
        --config "$CONF" \
        --transfers 8 \
        --drive-chunk-size 64M \
        --drive-upload-cutoff 10M \
        --min-age 60s \
        --ignore-existing \
        --delete-empty-src-dirs \
        --retries 3 --retries-sleep 10s \
        --checkers 4 \
        --stats-one-line --stats 30s \
        --log-level INFO \
        --log-file "$STAGING/logs/rclone-$name.log"
      log "done $name free=$(free_gb)GB"
      uploaded=$((uploaded+1))
    done
    [ "$uploaded" -eq 0 ] && sleep 10
  done
}

# ---------- photorec 起動 or 既存プロセスにアタッチ ----------
PHOTOREC_PID=$(pgrep -f "$(which photorec)" | head -1)
if [ -n "$PHOTOREC_PID" ]; then
  STATE=$(ps -o state= -p "$PHOTOREC_PID" 2>/dev/null | tr -d ' ')
  log "=== 既存 photorec pid=$PHOTOREC_PID state=$STATE にアタッチ ==="
  if echo "$STATE" | grep -q 'T'; then PAUSED=1; else PAUSED=0; fi
else
  log "=== 新規 photorec 起動 ==="
  diskutil unmountDisk force "${DEVICE/rdisk/disk}" >/dev/null 2>&1 || true
  # nohup で SIGHUP 対策 + setsid 相当（新セッション）で親プロセス道連れ回避
  nohup "$(command -v photorec)" \
    /log /logname "$LOG.photorec" \
    /d "$STAGING/photorec" \
    /cmd "$DEVICE" \
    partition_gpt,2,options,fileopt,everything,disable,mov,enable,jpg,enable,tif,enable,search \
    >> "$LOG" 2>&1 &
  PHOTOREC_PID=$!
  PAUSED=0
  log "photorec 起動 pid=$PHOTOREC_PID"
fi

background_uploader &
UPLOADER_PID=$!
log "アップローダー起動 pid=$UPLOADER_PID  pause=${PAUSE_GB}GB resume=${RESUME_GB}GB"

# ---------- ディスク監視ループ ----------
while kill -0 "$PHOTOREC_PID" 2>/dev/null; do
  FREE=$(free_gb)
  if python3 -c "import sys; sys.exit(0 if float('$FREE') < $PAUSE_GB else 1)" 2>/dev/null; then
    if [ "$PAUSED" -eq 0 ]; then
      log "⚠️  disk ${FREE}GB — photorec 停止"
      kill -STOP "$PHOTOREC_PID" 2>/dev/null
      PAUSED=1
    fi
  else
    if [ "$PAUSED" -eq 1 ] && \
       python3 -c "import sys; sys.exit(0 if float('$FREE') >= $RESUME_GB else 1)" 2>/dev/null; then
      log "✅ disk ${FREE}GB — photorec 再開"
      kill -CONT "$PHOTOREC_PID" 2>/dev/null
      PAUSED=0
    fi
  fi
  sleep 5
done

log "photorec 完了 — 最終アップロード待機"
wait "$UPLOADER_PID" 2>/dev/null
log "=== 全完了 ==="
