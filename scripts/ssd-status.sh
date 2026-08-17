#!/bin/bash
# 復旧作業のステータス確認スクリプト
# 使い方: bash ssd-status.sh

STAGING="$HOME/SSD-Recovery-Staging"
RCLONE="$(command -v rclone)"
CONF="$HOME/.config/rclone/rclone.conf"
REMOTE="ssd-recovery:SSD復旧"
TOTAL_SECTORS=976363480   # 500GB SSD の総セクタ数(自分の環境に合わせて変更)

echo "========================================="
echo " SSD復旧ステータス $(date '+%H:%M:%S')"
echo "========================================="

# ディスク空き (macOS: 1Kブロック単位で計算)
FREE=$(df -k / | awk 'NR==2{printf "%.1f",$4/1048576}')
echo "💾 ディスク空き: ${FREE}GB"

# photorec 進捗
PHOTOREC_PID=$(pgrep -f "$(which photorec)" | head -1)
if [ -n "$PHOTOREC_PID" ]; then
  STATE=$(ps -o state= -p "$PHOTOREC_PID" 2>/dev/null | tr -d ' ')
  # photorec のログはターミナルエスケープコードだらけなので strings で剥がす
  SECTOR=$(strings "$STAGING/logs/auto-recovery.log.photorec" 2>/dev/null | \
    grep -oE '[0-9]{7,9}-[0-9]{7,9}' | tail -1 | cut -d- -f2)
  if [ -n "$SECTOR" ] && [ "$SECTOR" -gt 0 ] 2>/dev/null; then
    PCT=$(python3 -c "print(f'{$SECTOR/$TOTAL_SECTORS*100:.1f}')")
    echo "🔍 SSDスキャン: ${PCT}% — photorec ${STATE} (pid=$PHOTOREC_PID)"
  else
    echo "🔍 SSDスキャン: 計測中... (pid=$PHOTOREC_PID)"
  fi
else
  echo "⚠️  photorec: 停止中 or 完了"
fi

# ローカル待機ファイル
LOCAL_ALL=$(find "$STAGING"/photorec* -type f -not -name "report.xml" 2>/dev/null | wc -l | tr -d ' ')
LOCAL_GB=$(du -sh "$STAGING"/photorec* 2>/dev/null | grep -v '^0' | \
  grep -oE '[0-9.]+G' | awk '{s+=$1}END{printf "%.1f",s}')
echo "📂 ローカル未アップロード: ${LOCAL_ALL}ファイル / 約${LOCAL_GB:-0}GB"

# アップロード中フォルダ + 速度
RCLONE_INFO=$(ps aux | grep 'rclone move' | grep -v grep | head -1)
if [ -n "$RCLONE_INFO" ]; then
  CURRENT_DIR=$(echo "$RCLONE_INFO" | grep -oE 'photorec\.[0-9]+' | head -1)
  CURRENT_LOG="$STAGING/logs/rclone-${CURRENT_DIR}.log"
  if [ -f "$CURRENT_LOG" ]; then
    SPEED_LINE=$(grep -E 'MiB/s|KiB/s' "$CURRENT_LOG" 2>/dev/null | tail -1)
    SPEED=$(echo "$SPEED_LINE" | grep -oE '[0-9.]+ (MiB|KiB)/s' | tail -1)
    ETA=$(echo "$SPEED_LINE" | grep -oE 'ETA [0-9hms]+' | tail -1)
    PCT_UP=$(echo "$SPEED_LINE" | grep -oE '[0-9]+%' | tail -1)
    echo "☁️  アップロード中: ${CURRENT_DIR} ${PCT_UP} — ${SPEED} ${ETA}"
    SPEED_MB=$(grep -E 'MiB/s' "$CURRENT_LOG" 2>/dev/null | tail -5 | \
      grep -oE '[0-9.]+ MiB/s' | awk '{s+=$1;c++}END{if(c>0)printf "%.1f",s/c}')
  fi
else
  echo "☁️  rclone: 待機中"
  LATEST_LOG=$(ls -t "$STAGING/logs/rclone-photorec"*.log 2>/dev/null | head -1)
  SPEED_MB=$(grep -E 'MiB/s' "$LATEST_LOG" 2>/dev/null | tail -5 | \
    grep -oE '[0-9.]+ MiB/s' | awk '{s+=$1;c++}END{if(c>0)printf "%.1f",s/c}')
fi

# アップロード残り時間の推定 (現在速度基準)
if [ -n "$SPEED_MB" ] && [ -n "$LOCAL_GB" ] && [ "$LOCAL_GB" != "0.0" ]; then
  python3 -c "
gb=float('${LOCAL_GB}' or 0); mbps=float('${SPEED_MB}' or 1)
secs=gb*1024/mbps if mbps>0 else 0
h=int(secs//3600); m=int((secs%3600)//60)
print(f'   アップロード残り推定: 約{h}h{m:02d}m (@{mbps}MiB/s)')
"
fi

# Drive合計
if [ -r "$CONF" ]; then
  DRIVE_INFO=$("$RCLONE" size "$REMOTE/" --config "$CONF" 2>/dev/null)
  DRIVE_OBJ=$(echo "$DRIVE_INFO" | grep 'Total objects' | grep -oE '[0-9,]+' | tr -d ',')
  DRIVE_SIZE=$(echo "$DRIVE_INFO" | grep 'Total size' | grep -oE '[0-9.]+ [GMKT]iB')
  echo "☁️  Drive保存済み: ${DRIVE_OBJ}ファイル / ${DRIVE_SIZE}"
fi

echo "========================================="
