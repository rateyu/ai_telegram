#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BOT="$PROJECT_DIR/bot.py"
LOG="$PROJECT_DIR/bot.log"
PID_FILE="$PROJECT_DIR/bot.pid"
LABEL="com.myu.ai-telegram-bot"
PLIST_TEMPLATE="$PROJECT_DIR/scripts/$LABEL.plist"
RUNTIME_PLIST="$PROJECT_DIR/scripts/.${LABEL}.runtime.plist"
DOMAIN="gui/$(id -u)"

cd "$PROJECT_DIR"

# Match on this project's absolute bot.py path (unique per-project), not just the "bot.py"
# filename, so it can't collide with a same-named script elsewhere on the machine. Deliberately
# not also anchoring on the venv interpreter path: macOS framework Python builds resolve the
# venv's python symlink to the real Framework binary in `ps`, so requiring that prefix caused
# false negatives.
find_bot_pids() {
  pgrep -f "$BOT" || true
}

echo "Stopping existing bot.py processes for $PROJECT_DIR ..."
launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true
# bootout tears the job down asynchronously; launchd needs a beat to release the label before a
# fresh bootstrap will accept it, even when there's no leftover process to kill below (the common
# case, since bootout's own SIGTERM usually already reaped it). Without this, bootstrap can fail
# with "Input/output error".
sleep 1

# Dynamically generate runtime plist with current PROJECT_DIR
sed "s|/Users/myu/github/ai_telegram|$PROJECT_DIR|g" "$PLIST_TEMPLATE" > "$RUNTIME_PLIST"

pids=($(find_bot_pids))
if (( ${#pids[@]} > 0 )); then
  kill "${pids[@]}" 2>/dev/null || true
  sleep 2
fi

remaining=($(find_bot_pids))
if (( ${#remaining[@]} > 0 )); then
  kill -9 "${remaining[@]}" 2>/dev/null || true
  sleep 1
fi

echo "Starting bot.py ..."
touch "$LOG"
start_line_count="$(wc -l < "$LOG" | tr -d ' ')"

bootstrap_ok=0
for attempt in 1 2 3; do
  if launchctl bootstrap "$DOMAIN" "$RUNTIME_PLIST" 2>&1; then
    bootstrap_ok=1
    break
  fi
  echo "bootstrap attempt $attempt failed, retrying..." >&2
  sleep 2
done
if (( ! bootstrap_ok )); then
  echo "launchctl bootstrap failed after 3 attempts." >&2
  exit 1
fi
launchctl kickstart -k "$DOMAIN/$LABEL"

for _ in {1..45}; do
  if tail -n +"$((start_line_count + 1))" "$LOG" | grep -q "Application started"; then
    pid="$(find_bot_pids | head -n 1 || true)"
    if [[ -n "$pid" ]]; then
      echo "$pid" > "$PID_FILE"
      echo "Bot started. PID: $pid"
    else
      echo "Bot reported started. PID lookup did not return a process."
    fi
    echo "Log: $LOG"
    exit 0
  fi

  sleep 1
done

echo "Bot did not confirm startup within 45 seconds." >&2
echo "Log: $LOG"
tail -n 120 "$LOG" || true
exit 1
