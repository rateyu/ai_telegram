#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

PYTHON="$PROJECT_DIR/.venv/bin/python"
BOT="$PROJECT_DIR/bot.py"
LOG="$PROJECT_DIR/bot.log"
PID_FILE="$PROJECT_DIR/bot.pid"
LABEL="com.myu.ai-telegram-bot"
DOMAIN="gui/$(id -u)"

cd "$PROJECT_DIR"

find_bot_pids() {
  local user pid command
  while read -r user pid command; do
    if [[ "$pid" != "PID" && "$pid" != "$$" && "$command" == *"$BOT"* ]]; then
      echo "$pid"
    fi
  done < <(ps auxww)
}

load_bot_pids() {
  pids=()
  local pid
  while IFS= read -r pid; do
    pids+=("$pid")
  done < <(find_bot_pids)
}

echo "Stopping launchd service if it is loaded ..."
launchctl bootout "$DOMAIN/$LABEL" >/dev/null 2>&1 || true

echo "Stopping bot.py processes for $PROJECT_DIR ..."
load_bot_pids

if (( ${#pids[@]} > 0 )); then
  kill -TERM "${pids[@]}" 2>/dev/null || true

  for _ in {1..10}; do
    sleep 1
    load_bot_pids
    if (( ${#pids[@]} == 0 )); then
      break
    fi
  done
fi

if (( ${#pids[@]} > 0 )); then
  kill -KILL "${pids[@]}" 2>/dev/null || true
  sleep 1
fi

rm -f "$PID_FILE"

echo "Bot stopped."
echo
echo "Manual foreground start command:"
echo "cd \"$PROJECT_DIR\" && PYTHONUNBUFFERED=1 \"$PYTHON\" \"$BOT\" 2>&1 | tee -a \"$LOG\""
echo "Log: $LOG"
