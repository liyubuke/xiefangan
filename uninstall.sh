#!/bin/bash
# 「写方案」本机服务卸载：curl -fsSL https://liyubuke.github.io/xiefangan/uninstall.sh | bash
# 停止并删除后台服务、安装目录、Native Messaging 配置、日志和本机临时文件。插件本身请到 edge://extensions/ 移除。
# 测试用环境变量：XFA_LABEL（launchd 标签）、XFA_DEST（安装目录）。

main() {
  DEST="${XFA_DEST:-$HOME/Library/Application Support/XieFangAn}"
  LABEL="${XFA_LABEL:-com.xiefangan.bridge}"
  PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
  if [ "$LABEL" = com.xiefangan.bridge ]; then LOG="$HOME/Library/Logs/xiefangan-bridge.log"; else LOG="$HOME/Library/Logs/$LABEL.log"; fi

  echo "== 写方案 · 卸载本机服务 =="
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null && echo "✓ 已停止后台服务 $LABEL" || echo "· 后台服务没在运行"
  rm -f "$PLIST" && echo "✓ 已删除 $PLIST"
  # 「让它更懂你」的每日提炼定时任务（没开过就没有这一项）
  DIGEST="${XFA_DIGEST_LABEL:-com.xiefangan.digest}"
  launchctl bootout "gui/$(id -u)/$DIGEST" 2>/dev/null && echo "✓ 已停止每日提炼任务 $DIGEST" || echo "· 没有每日提炼任务"
  rm -f "$HOME/Library/LaunchAgents/$DIGEST.plist"
  # Native Messaging 配置（含正式版与 Beta / Dev / Canary 通道）
  NM_COUNT=0
  for edge_dir in "Microsoft Edge" "Microsoft Edge Beta" "Microsoft Edge Dev" "Microsoft Edge Canary"; do
    nm="$HOME/Library/Application Support/$edge_dir/NativeMessagingHosts/com.xiefangan.bridge.json"
    if [ -f "$nm" ]; then
      rm -f "$nm" && NM_COUNT=$((NM_COUNT + 1))
    fi
  done
  [ "$NM_COUNT" -gt 0 ] && echo "✓ 已删除 Native Messaging 配置（${NM_COUNT} 处）" || echo "· 没有 Native Messaging 配置"
  # 安装目录只校验末级目录名含 XieFangAn 或 xiefangan，不模糊匹配父路径，防止误删
  DEST_CLEAN="${DEST%/}"
  [ -n "$DEST_CLEAN" ] || DEST_CLEAN="$DEST"
  DEST_LEAF="$(basename "$DEST_CLEAN")"
  case "$DEST_LEAF" in
    *XieFangAn*|*xiefangan*)
      if [ -n "$DEST_CLEAN" ] && [ "$DEST_CLEAN" != "/" ] && [ "$DEST_CLEAN" != "$HOME" ]; then
        rm -rf "$DEST_CLEAN" && echo "✓ 已删除 $DEST_CLEAN"
      else
        echo "! 安装目录不像写方案的目录，未删除：$DEST"
      fi
      ;;
    *) echo "! 安装目录不像写方案的目录，未删除：$DEST" ;;
  esac
  rm -f "$LOG" && echo "✓ 已删除日志 $LOG"
  rm -rf /tmp/xiefangan /private/tmp/xiefangan /tmp/xfa-login && echo "✓ 已删除临时文件 /tmp/xiefangan"
  echo
  echo "✓ 本机服务已卸载。最后到 Edge 地址栏打开 edge://extensions/ 移除「写方案」插件即可。"
}

main "$@"
