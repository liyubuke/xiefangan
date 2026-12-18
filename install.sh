#!/bin/bash
# 「写方案」本机服务一键安装：curl -fsSL https://liyubuke.github.io/xiefangan/install.sh | bash
# 非交互、可重复执行（重装保留原令牌）。做的事：找引擎和 Node.js → 下载服务到 ~/Library/Application Support/XieFangAn
# → 生成 Native Messaging 宿主配置并登记商店版插件 ID → 注册登录后自动运行的后台服务（只监听 127.0.0.1）→ 自检。
# 测试用环境变量：XFA_SITE（下载源）、XFA_DEST（安装目录）、XFA_PORT（端口）、XFA_LABEL（launchd 标签）、XFA_EXT_ID（插件 ID）。
# 整个脚本包在 main 里，下载不完整时不会执行半截。

main() {
  SITE="${XFA_SITE:-https://liyubuke.github.io/xiefangan}"; SITE="${SITE%/}"
  EXT_ID="${XFA_EXT_ID:-jjnopgdhcpnbmpoefhfolbhgdfpmgklc}"
  DEST="${XFA_DEST:-$HOME/Library/Application Support/XieFangAn}"
  PORT="${XFA_PORT:-19930}"
  LABEL="${XFA_LABEL:-com.xiefangan.bridge}"
  PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
  if [ "$LABEL" = com.xiefangan.bridge ]; then LOG="$HOME/Library/Logs/xiefangan-bridge.log"; else LOG="$HOME/Library/Logs/$LABEL.log"; fi
  export PATH="$HOME/.local/bin:$HOME/.claude/local:/opt/homebrew/bin:/usr/local/bin:$PATH"

  die() { echo; echo "✗ $*"; echo "  安装说明和常见问题：$SITE"; exit 1; }
  xml_esc() {
    local s="$1"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
  }
  sh_sq() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
  }

  echo "== 写方案 · 安装本机服务 =="
  [ "$(uname -s)" = Darwin ] || die "这个安装命令只用于 macOS；Windows 请在「Windows PowerShell」里运行 irm $SITE/install.ps1 | iex"
  case "$PORT" in ''|*[!0-9]*) die "端口设置不对：$PORT";; esac
  [ "$PORT" -ge 1 ] 2>/dev/null && [ "$PORT" -le 65535 ] 2>/dev/null || die "端口设置不对：$PORT"

  # 1. 三个引擎装了哪个用哪个，至少要有一个
  CLAUDE="$(command -v claude || true)"
  [ -z "$CLAUDE" ] && [ -x "$HOME/.claude/local/claude" ] && CLAUDE="$HOME/.claude/local/claude"
  CODEX="$(command -v codex || true)"
  [ -z "$CODEX" ] && [ -x /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex ] && CODEX=/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex
  [ -z "$CODEX" ] && [ -x /Applications/Codex.app/Contents/Resources/codex ] && CODEX=/Applications/Codex.app/Contents/Resources/codex
  WB_CLI=/Applications/WorkBuddy.app/Contents/Resources/app.asar.unpacked/cli/bin/codebuddy
  [ -f "$WB_CLI" ] || WB_CLI=""
  if [ -n "$CLAUDE" ]; then echo "✓ Claude Code：$CLAUDE"; else echo "· 没装 Claude Code（可选）"; fi
  if [ -n "$CODEX" ]; then echo "✓ Codex：$CODEX"; else echo "· 没装 Codex（可选）"; fi
  if [ -n "$WB_CLI" ]; then echo "✓ WorkBuddy：已安装"; else echo "· 没装 WorkBuddy（可选）"; fi
  # 一个都没有也先把服务装好：装完 AI 工具后侧边栏会自动识别
  NO_ENGINE=""
  [ -n "$CLAUDE$CODEX$WB_CLI" ] || { NO_ENGINE=1; echo "! 还没找到 AI 工具，先装本机服务；装好任意一个后回到侧边栏即可。"; }

  # 2. Node.js 20 以上：系统的 → WorkBuddy 自带的 → 上次下载的便携版 → 自动下载便携版（和 Windows 一致，不用用户自己装）
  node_ok() { [ -n "$1" ] && [ -x "$1" ] && [ "$("$1" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)" -ge 20 ] 2>/dev/null; }
  NODEDIR="$DEST/node"
  NODE="$(command -v node || true)"
  node_ok "$NODE" || NODE="$(ls -d "$HOME"/.workbuddy/binaries/node/versions/*/bin/node 2>/dev/null | sort -V | tail -1)"
  node_ok "$NODE" || NODE="$NODEDIR/bin/node"
  if ! node_ok "$NODE"; then
    NODE_VER="${XFA_NODE_VER:-20.18.0}"
    case "$(uname -m)" in arm64) NA=arm64;; x86_64) NA=x64;; *) die "不认识的处理器架构：$(uname -m)。请先安装 Node.js 20 以上（https://nodejs.org），再运行一次安装命令。";; esac
    PKG="node-v$NODE_VER-darwin-$NA"
    echo "· 没找到 Node.js，自动下载便携版 ${NODE_VER}（${NA}，约 40MB，只放在安装目录里，不影响系统）…"
    NT="$(mktemp -d)" || die "无法创建临时目录。"
    GOT=""
    for M in https://npmmirror.com/mirrors/node https://nodejs.org/dist; do
      curl -fsSL --connect-timeout 15 --max-time 120 "$M/v$NODE_VER/$PKG.tar.gz" -o "$NT/$PKG.tar.gz" \
        && curl -fsSL --connect-timeout 15 --max-time 120 "$M/v$NODE_VER/SHASUMS256.txt" -o "$NT/SHASUMS256.txt" || continue
      WANT="$(awk -v f="$PKG.tar.gz" '$2==f{print $1}' "$NT/SHASUMS256.txt")"
      HAVE="$(shasum -a 256 "$NT/$PKG.tar.gz" | awk '{print $1}')"
      if [ -n "$WANT" ] && [ "$WANT" = "$HAVE" ]; then GOT=1; break; fi
      echo "· $M 下载的文件校验不通过，换下一个源…"
    done
    [ -n "$GOT" ] || { rm -rf "$NT"; die "Node.js 便携版下载失败或校验不通过。请检查网络后重试，或先手动安装 Node.js（https://nodejs.org 下载 LTS 版）。"; }
    rm -rf "$NODEDIR" && mkdir -p "$NODEDIR" && tar -xzf "$NT/$PKG.tar.gz" -C "$NODEDIR" --strip-components 1 || { rm -rf "$NT"; die "Node.js 便携版解压失败：$NODEDIR"; }
    rm -rf "$NT"
    NODE="$NODEDIR/bin/node"
    node_ok "$NODE" || die "Node.js 便携版装好了但运行不了：${NODE}。请先手动安装 Node.js（https://nodejs.org），再运行一次安装命令。"
  fi
  echo "✓ Node.js：${NODE}（$("$NODE" -v)）"

  # 3. 下载并解压服务程序
  TMP="$(mktemp -d)" || die "无法创建临时目录。"
  trap 'rm -rf "$TMP"' EXIT
  echo "· 下载本机服务…"
  curl -fsSL --connect-timeout 15 --max-time 120 "$SITE/app.tar.gz" -o "$TMP/app.tar.gz" || die "下载失败：$SITE/app.tar.gz（检查网络，或稍后再试）。"
  mkdir -p "$TMP/app" && tar -xzf "$TMP/app.tar.gz" -C "$TMP/app" || die "安装包解压失败，请重新运行安装命令。"
  [ -f "$TMP/app/bridge/server.mjs" ] && [ -f "$TMP/app/bridge/nm-host.mjs" ] && [ -f "$TMP/app/rules.md" ] && [ -f "$TMP/app/bridge/ixf/vendor/lark-sdk.cjs" ] || die "安装包内容不完整，请重新运行安装命令。"
  mkdir -p "$DEST/bridge" "$DEST/references" || die "无法创建安装目录：$DEST"
  # 改过规则文件的话留一份备份
  if [ -f "$DEST/rules.md" ] && ! cmp -s "$DEST/rules.md" "$TMP/app/rules.md"; then cp "$DEST/rules.md" "$DEST/rules.md.bak"; echo "· 你改过的规则已备份为 rules.md.bak"; fi
  # 升级时清理旧版 bridge/ 废弃文件，仅保留本机令牌与允许列表
  for old in "$DEST/bridge"/*; do
    [ -e "$old" ] || continue
    case "$(basename "$old")" in
      token|allowed_ids) ;;
      *) rm -rf "$old" ;;
    esac
  done
  # 复制整个 bridge/（含 server.mjs、nm-host.mjs、export.mjs、excel.mjs）和 references/（方案骨架、交付自检、私有化文档规则）
  cp -R "$TMP/app/bridge/." "$DEST/bridge/" || die "复制文件失败：$DEST/bridge"
  cp "$TMP/app/rules.md" "$DEST/rules.md" || die "复制文件失败：$DEST/rules.md"
  if [ -d "$TMP/app/references" ]; then cp -R "$TMP/app/references/." "$DEST/references/" || die "复制文件失败：$DEST/references"; fi

  # 4. 本机令牌（重装保留原令牌）+ 登记商店版插件 ID + Native Messaging 宿主配置
  TOKEN=""
  [ -s "$DEST/bridge/token" ] && TOKEN="$(cat "$DEST/bridge/token")"
  [ -n "$TOKEN" ] || TOKEN="$(openssl rand -hex 24)"
  ( umask 077; printf '%s\n' "$TOKEN" > "$DEST/bridge/token" )
  case "$EXT_ID" in __*) echo "! 提示：插件 ID 还是占位符（${EXT_ID}），商店版插件会连不上，请联系发布方。";; esac
  printf '%s\n' "$EXT_ID" > "$DEST/bridge/allowed_ids"

  NM_SH="$DEST/bridge/nm-host.sh"
  {
    printf '#!/bin/bash\n'
    printf 'export GZD_PORT="%s"\n' "$PORT"
    printf 'exec %s %s\n' "$(sh_sq "$NODE")" "$(sh_sq "$DEST/bridge/nm-host.mjs")"
  } > "$NM_SH" || die "写入失败：$NM_SH"
  chmod 755 "$NM_SH" || die "设置权限失败：$NM_SH"

  NM_JSON="$("$NODE" -e 'console.log(JSON.stringify({name:"com.xiefangan.bridge",description:"XieFangAn Local Bridge Native Messaging Host",path:process.argv[1],type:"stdio",allowed_origins:[`chrome-extension://${process.argv[2]}/`]},null,2))' "$NM_SH" "$EXT_ID")"
  [ -n "$NM_JSON" ] || die "生成 Native Messaging 配置失败。"
  NM_PRIMARY="$HOME/Library/Application Support/Microsoft Edge/NativeMessagingHosts/com.xiefangan.bridge.json"
  for edge_dir in "Microsoft Edge" "Microsoft Edge Beta" "Microsoft Edge Dev" "Microsoft Edge Canary"; do
    edge_base="$HOME/Library/Application Support/$edge_dir"
    if [ "$edge_dir" = "Microsoft Edge" ] || [ -d "$edge_base" ]; then
      mkdir -p "$edge_base/NativeMessagingHosts" || die "无法创建 Native Messaging 目录：$edge_base/NativeMessagingHosts"
      printf '%s\n' "$NM_JSON" > "$edge_base/NativeMessagingHosts/com.xiefangan.bridge.json" || die "写入失败：$edge_base/NativeMessagingHosts/com.xiefangan.bridge.json"
    fi
  done

  # 5. 注册登录后自动运行的后台服务（不写死不存在的 CLAUDE 路径，由 server.mjs 动态探测）
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  XML_LABEL="$(xml_esc "$LABEL")"
  XML_NODE="$(xml_esc "$NODE")"
  XML_SERVER="$(xml_esc "$DEST/bridge/server.mjs")"
  XML_HOME="$(xml_esc "$HOME")"
  XML_PORT="$(xml_esc "$PORT")"
  XML_PATH="$(xml_esc "$HOME/.local/bin:$(dirname "$NODE"):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")"
  XML_LOG="$(xml_esc "$LOG")"
  EXTRA_ENV=""
  if [ -n "$CLAUDE" ]; then
    EXTRA_ENV="${EXTRA_ENV}		<key>GZD_CLAUDE</key><string>$(xml_esc "$CLAUDE")</string>"$'\n'
  fi
  if [ -n "$CODEX" ]; then
    EXTRA_ENV="${EXTRA_ENV}		<key>GZD_CODEX</key><string>$(xml_esc "$CODEX")</string>"$'\n'
  fi
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$XML_LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$XML_NODE</string>
		<string>$XML_SERVER</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>HOME</key><string>$XML_HOME</string>
		<key>GZD_PORT</key><string>$XML_PORT</string>
${EXTRA_ENV}		<key>PATH</key><string>$XML_PATH</string>
	</dict>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><true/>
	<key>StandardOutPath</key><string>$XML_LOG</string>
	<key>StandardErrorPath</key><string>$XML_LOG</string>
</dict>
</plist>
PL
  plutil -lint "$PLIST" >/dev/null || die "后台服务配置文件生成失败：$PLIST"

  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  # 只清理占用本服务端口（${PORT}）的旧进程，别的端口一概不碰
  PIDS="$(lsof -ti "tcp:$PORT" -sTCP:LISTEN 2>/dev/null || true)"
  if [ -n "$PIDS" ]; then
    sleep 1
    if lsof -ti "tcp:$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
      die "端口被占用，未停止其他程序。"
    fi
  fi
  BOOTED=""
  for _ in 1 2 3 4 5; do
    if launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null; then BOOTED=1; break; fi
    sleep 1
  done
  [ -n "$BOOTED" ] || die "后台服务注册失败（launchctl bootstrap）。重启电脑后再运行一次安装命令试试。"

  # 6. 自检：带 X-Gzd-Token 返回 200，不带令牌只带 Origin 必须返回 403，且 Native Messaging 文件就位
  echo "· 启动中…"
  for _ in $(seq 1 30); do
    if curl -sf --noproxy 127.0.0.1 --connect-timeout 15 --max-time 120 -X POST -H "X-Gzd-Token: $TOKEN" "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
      UNAUTH_CODE="$(curl -s --noproxy 127.0.0.1 --connect-timeout 15 --max-time 120 -o /dev/null -w '%{http_code}' -X POST -H "Origin: chrome-extension://$EXT_ID" "http://127.0.0.1:$PORT/health" || true)"
      [ "$UNAUTH_CODE" = "403" ] || die "安全鉴权异常：未带令牌的请求返回 ${UNAUTH_CODE:-无响应}（应为 403）。请重新运行一次安装命令。"
      [ -x "$NM_SH" ] && [ -f "$DEST/bridge/nm-host.mjs" ] && [ -f "$NM_PRIMARY" ] \
        || die "Native Messaging 配对文件未就位，请重新运行一次安装命令。"
      echo
      echo "✓ 装好了，回到 Edge 侧边栏即可使用"
      echo "  （本机服务：127.0.0.1:$PORT · 日志：${LOG}）"
      [ -n "$CODEX$WB_CLI" ] && echo "  Codex / WorkBuddy 第一次使用时如果没登录，插件会自动带你登录"
      if [ -n "$NO_ENGINE" ]; then
        echo
        echo "! 还差一步：装好下面任意一个 AI 工具（并在终端里登录一次），侧边栏会自动识别："
        echo "  · Claude Code：curl -fsSL https://claude.ai/install.sh | bash"
        echo "  · Codex：装 ChatGPT 桌面版或 Codex App；或 brew install codex"
        echo "  · WorkBuddy：安装 WorkBuddy App"
      fi
      return 0
    fi
    sleep 0.5
  done
  echo "最近的日志："; tail -20 "$LOG" 2>/dev/null
  die "本机服务没有启动成功（端口 ${PORT}）。如果端口被别的程序占用，先关掉它再运行一次安装命令。"
}

main "$@"
