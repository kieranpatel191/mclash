#!/usr/bin/env bash
# skymini-ui-shot.sh —— 一键给 skyMini 上的 mclash(无头 Mac)抓首页 UI 截图
#
# 为什么需要它:
#   skyMini 是无头 Mac(只能 SSH),系统 `screencapture` 在 SSH 下必失败
#   (could not create image from display:无图形会话/无 framebuffer/TCC 不继承)。
#   mclash 是 Flutter **debug** 版,自带 Dart VM Service。我们连它的 VM Service,
#   调 `_flutter.screenshot` 让 app 在自己的渲染管线里出 PNG —— 零系统权限、零图形会话。
#   渲染逻辑见同目录 flutter_vm_screenshot.py。
#
# 关键约束(均已实证):
#   1) VM Service 的 auth TOKEN 只在 app 启动那一刻打印到 stdout。用 `open`/Finder 启动的
#      实例 stdout 被系统吞掉,事后无法再取回 TOKEN(各日志均无)。
#   2) mclash 是单实例:当已有实例在跑时,再前台启动第二个会打印完 URI 后立刻自杀
#      (窗口 < 0.5s,不可截图)。
#   => 因此唯一稳健做法:让本脚本接管生命周期 —— 把 stdout 重定向到 /tmp/vm.log 后,
#      由脚本自己前台启动那个"唯一"实例(无竞争才会稳定存活),从 /tmp/vm.log 解析 URI。
#   无头机上"打断 GUI"的真实含义只是"代理短暂中断几秒",mclash 重新拉起后代理即恢复。
#
# 复用优先:若上一次由本脚本留下的常驻实例仍存活且 VM 端口在听,直接复用其 URI,
#   不重启 mclash(零中断)。否则才温和重启接管。
#
# 产物:远端 /tmp/home.png;拉回本地 /tmp/skymini_home.png。
#
# 用法:bash tools/skymini-ui-shot.sh
# 退出码:URI 抓不到 / 截图失败 一律非 0。

set -euo pipefail

SSH_HOST="${SSH_HOST:-skymini}"
REMOTE_BIN="/Users/skymini/Applications/mclash.app/Contents/MacOS/mclash"
REMOTE_VMLOG="/tmp/vm.log"
REMOTE_PIDFILE="/tmp/mclash.pid"
REMOTE_PY="/tmp/flutter_vm_screenshot.py"
REMOTE_PNG="/tmp/home.png"
LOCAL_PY="$(cd "$(dirname "$0")" && pwd)/flutter_vm_screenshot.py"
LOCAL_PNG="/tmp/skymini_home.png"

log() { echo "[skymini-ui-shot] $*" >&2; }
die() { echo "[skymini-ui-shot][ERROR] $*" >&2; exit 1; }

[ -f "$LOCAL_PY" ] || die "本地找不到渲染脚本:$LOCAL_PY"

# 1) 确保渲染脚本在远端(每次都覆盖,保证与本地一致)
log "scp 渲染脚本到 $SSH_HOST:$REMOTE_PY"
scp -q "$LOCAL_PY" "$SSH_HOST:$REMOTE_PY" || die "scp flutter_vm_screenshot.py 失败"

# 2) 远端:复用已有常驻实例 or 温和重启接管,最终回显 "URI=<uri>"
#    整段逻辑在远端一次执行,避免多次 ssh 往返导致状态不一致。
REMOTE_SCRIPT=$(cat <<'REMOTE'
set -u
BIN="__BIN__"
VMLOG="__VMLOG__"
PIDFILE="__PIDFILE__"

extract_uri() { grep -o 'http://127.0.0.1:[0-9]*/[^/]*/' "$VMLOG" 2>/dev/null | tail -1; }
port_of() { echo "$1" | sed -E 's#http://127\.0\.0\.1:([0-9]+)/.*#\1#'; }

URI=""

# --- 路线 A:尝试复用上次脚本留下的常驻实例(零中断) ---
if [ -f "$PIDFILE" ] && [ -f "$VMLOG" ]; then
  OLDPID="$(cat "$PIDFILE" 2>/dev/null || true)"
  CAND="$(extract_uri)"
  CPORT="$(port_of "$CAND")"
  if [ -n "${OLDPID:-}" ] && ps -o pid= -p "$OLDPID" >/dev/null 2>&1 \
     && [ -n "$CPORT" ] && lsof -nP -iTCP:"$CPORT" -sTCP:LISTEN >/dev/null 2>&1; then
    URI="$CAND"
    echo "[remote] 复用常驻实例 pid=$OLDPID $URI" >&2
  fi
fi

# --- 路线 B:温和重启接管,前台启动唯一实例并抓 URI ---
if [ -z "$URI" ]; then
  echo "[remote] 无可复用实例,温和重启接管 mclash" >&2
  osascript -e 'tell application "mclash" to quit' >/dev/null 2>&1 || true
  sleep 1
  pkill -x mclash >/dev/null 2>&1 || true
  sleep 2
  : > "$VMLOG"
  nohup "$BIN" >"$VMLOG" 2>&1 &
  SOLE=$!
  disown 2>/dev/null || true
  echo "$SOLE" > "$PIDFILE"
  echo "[remote] sole pid=${SOLE}, 等待 VM Service ready" >&2
  for i in $(seq 1 60); do
    URI="$(extract_uri)"
    [ -n "$URI" ] && break
    # 实例若意外早退则失败退出
    ps -o pid= -p "$SOLE" >/dev/null 2>&1 || { echo "[remote] 实例早退,启动失败" >&2; break; }
    sleep 0.5
  done
  # 给渲染管线一点时间完成首帧
  [ -n "$URI" ] && sleep 2
fi

[ -n "$URI" ] || { echo "[remote] 抓不到 VM Service URI" >&2; exit 3; }
echo "URI=$URI"
REMOTE
)
REMOTE_SCRIPT="${REMOTE_SCRIPT//__BIN__/$REMOTE_BIN}"
REMOTE_SCRIPT="${REMOTE_SCRIPT//__VMLOG__/$REMOTE_VMLOG}"
REMOTE_SCRIPT="${REMOTE_SCRIPT//__PIDFILE__/$REMOTE_PIDFILE}"

log "在 $SSH_HOST 上确保 mclash 在跑并解析 VM Service URI"
URI_LINE="$(ssh "$SSH_HOST" "bash -s" <<<"$REMOTE_SCRIPT" | grep '^URI=' || true)"
[ -n "$URI_LINE" ] || die "未能从 $SSH_HOST 取得 VM Service URI(见上方 [remote] 日志)"

URI="${URI_LINE#URI=}"
# 从 http://127.0.0.1:PORT/TOKEN=/ 解析 PORT 与 TOKEN
PORT="$(echo "$URI" | sed -E 's#http://127\.0\.0\.1:([0-9]+)/.*#\1#')"
TOKEN="$(echo "$URI" | sed -E 's#http://127\.0\.0\.1:[0-9]+/([^/]*)/#\1#')"
[ -n "$PORT" ] && [ -n "$TOKEN" ] || die "URI 解析失败:$URI"
log "PORT=$PORT TOKEN=$TOKEN"

# 3) 远端调 VM Service 渲染截图 -> /tmp/home.png
log "调用 _flutter.screenshot 渲染截图"
ssh "$SSH_HOST" "python3 '$REMOTE_PY' '$PORT' '$TOKEN'" || die "远端截图脚本失败(VM Service 渲染)"

# 4) 拉回本地
log "scp $SSH_HOST:$REMOTE_PNG -> $LOCAL_PNG"
scp -q "$SSH_HOST:$REMOTE_PNG" "$LOCAL_PNG" || die "拉回截图失败"

# 5) 报告尺寸 + 回显本地路径
SIZE="$(sips -g pixelWidth -g pixelHeight "$LOCAL_PNG" 2>/dev/null | awk '/pixelWidth/{w=$2}/pixelHeight/{h=$2}END{print w"x"h}')"
BYTES="$(stat -f%z "$LOCAL_PNG" 2>/dev/null || wc -c < "$LOCAL_PNG")"
log "完成:$LOCAL_PNG (${BYTES} bytes, ${SIZE})"
echo "$LOCAL_PNG"
