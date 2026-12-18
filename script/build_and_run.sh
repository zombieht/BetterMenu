#!/usr/bin/env bash
# ==============================================================================
# BetterMenu 构建、注册与运行脚本
# Google Shell 编程规范
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# 1. 默认配置与路径定义
# ------------------------------------------------------------------------------
APP_NAME="BetterMenu"
EXTENSION_NAME="BetterMenuFinderSync"
BUNDLE_ID="com.zombie.BetterMenu"
EXTENSION_BUNDLE_ID="$BUNDLE_ID.FinderSync"
PROJECT_NAME="BetterMenu.xcodeproj"
SCHEME_NAME="BetterMenu"
CONFIGURATION="Debug"

# 获取项目根目录 (绝对路径)
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# 注册扩展工具的常用路径
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

# 构建产物存放路径
DERIVED_DATA_PATH="$ROOT_DIR/DerivedData"
APP_BUNDLE="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
APP_EXTENSION="$APP_BUNDLE/Contents/PlugIns/$EXTENSION_NAME.appex"

# 命令行标志默认值
# 默认走增量编译：日常改动只需重新编译受影响的文件，无需每次全量重建 DerivedData。
# 需要全量重建时显式传入 --clean，或直接执行 clean 动作。
NO_BUILD=false
NO_RESTART_FINDER=false
CLEAN=false
CLEAN_CACHE=false

# ------------------------------------------------------------------------------
# 2. 日志输出工具函数 (ANSI 颜色支持)
# ------------------------------------------------------------------------------
log_info() {
  echo -e "\033[34mℹ️  [INFO]\033[0m $*"
}

log_success() {
  echo -e "\033[32m✅ [SUCCESS]\033[0m $*"
}

log_warn() {
  echo -e "\033[33m⚠️  [WARN]\033[0m $*" >&2
}

log_error() {
  echo -e "\033[31m❌ [ERROR]\033[0m $*" >&2
}

# ------------------------------------------------------------------------------
# 3. 帮助与用法说明
# ------------------------------------------------------------------------------
usage() {
  cat <<EOF
用法: $0 [选项] [动作]

选项:
  -n, --no-build           跳过构建阶段 (使用已构建的 App 产物)
  -f, --no-restart-finder  跳过重启 Finder 步骤 (开发调试非扩展功能时推荐)
  --clean                  构建前清理 DerivedData 构建缓存 (默认增量编译)
  --clean-cache            构建前清理 App 运行时缓存 (默认保留)
  -h, --help               显示当前帮助信息

动作 (默认: run):
  run                      编译、注册并启动应用程序
  register                 仅执行 FinderSync 扩展注册并重启 Finder
  debug                    编译并在 lldb 调试器中启动应用程序
  logs                     启动应用程序并实时流式查看其系统日志
  telemetry                启动应用程序并过滤 subsystem == "$BUNDLE_ID" 的遥测日志
  verify                   校验扩展唯一注册、启用状态及主程序和扩展的运行路径
  format                   按 .swift-format 就地格式化全部 Swift 源码 (与 CI 门禁同一规则)
  lint                     仅检查代码风格，不修改文件 (CI 使用的校验方式)
  clean                    仅清理 DerivedData 构建缓存和 App 运行时缓存
EOF
  exit "${1:-0}"
}

# ------------------------------------------------------------------------------
# 4. 命令行参数解析
# ------------------------------------------------------------------------------
# 循环解析所有以 '-' 开头的 Flags 选项
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--no-build)
      NO_BUILD=true
      shift
      ;;
    -f|--no-restart-finder)
      NO_RESTART_FINDER=true
      shift
      ;;
    --clean)
      CLEAN=true
      shift
      ;;
    --clean-cache)
      CLEAN_CACHE=true
      shift
      ;;
    # 兼容旧调用方式：此前默认全量清理，--no-clean 系列用于跳过。
    # 现在默认已是增量编译，这两个选项等价于不做清理，保留以免既有脚本或习惯用法直接报错。
    --no-clean)
      CLEAN=false
      shift
      ;;
    --no-clean-cache)
      CLEAN_CACHE=false
      shift
      ;;
    -h|--help)
      usage 0
      ;;
    -*)
      log_error "未知选项: $1"
      usage 1
      ;;
    *)
      # 遇到非 '-' 开头的参数，视为具体的动作 (Action)，停止 Flags 解析
      break
      ;;
  esac
done

# 解析剩余的位置参数作为动作 (Action)，兼容旧版本的 '--action' 格式
ACTION="${1:-run}"
case "$ACTION" in
  --run) ACTION="run" ;;
  --debug) ACTION="debug" ;;
  --logs) ACTION="logs" ;;
  --telemetry) ACTION="telemetry" ;;
  --verify) ACTION="verify" ;;
  # 注意：这里不再接受 --clean 作为动作别名。--clean 已是上面的标志选项
  # （表示本次构建前清理 DerivedData），要执行纯清理请使用不带横线的 clean 动作。
esac

# ------------------------------------------------------------------------------
# 5. 执行环境校验与步骤函数
# ------------------------------------------------------------------------------

# 校验 Xcode 开发环境
require_xcode() {
  if /usr/bin/xcodebuild -version >/dev/null 2>&1; then
    return
  fi

  # 尝试补全开发者目录环境变量
  if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi

  if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
    log_error "编译 Finder Sync 插件需要完整的 Xcode。"
    echo "" >&2
    echo "如果 Xcode 已安装，请接受许可并选择它：" >&2
    echo "  sudo xcodebuild -license" >&2
    echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
    exit 1
  fi
}

# 注销项目固定 DerivedData 路径中的开发构建，避免 LaunchServices 保留失效扩展。
unregister_build_product() {
  /usr/bin/pluginkit -r "$APP_EXTENSION" >/dev/null 2>&1 || true

  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -u "$APP_BUNDLE" >/dev/null 2>&1 || true
  fi
}

# 保留启用标记和完整路径，忽略 pluginkit 的汇总行。-A -D 同时列出旧版本和重复注册。
extension_registrations() {
  /usr/bin/pluginkit -m -A -D -v -i "$EXTENSION_BUNDLE_ID" |
    awk -F '\t' 'NF >= 4 { print substr($1, 1, 1) $NF }'
}

# 仅按完整路径注销安装版扩展，避免按共享标识误操作其他构建。
unregister_installed_extension() {
  local installed="/Applications/$APP_NAME.app/Contents/PlugIns/$EXTENSION_NAME.appex"
  local registrations entry
  registrations="$(extension_registrations)"
  while IFS= read -r entry; do
    if [[ "${entry:1}" == "$installed" ]]; then
      log_info "检测到安装版扩展，正在注销: $installed"
      /usr/bin/pluginkit -r "$installed"
      break
    fi
  done <<< "$registrations"
}

# Finder 重启后异步加载扩展，等待进程稳定并检查当前用户的所有同名进程。
verify_extension() {
  local expected="$APP_EXTENSION/Contents/MacOS/$EXTENSION_NAME"
  local attempt paths registrations
  for ((attempt = 0; attempt < 10; attempt++)); do
    sleep 0.5
    paths="$(running_binaries "$EXTENSION_NAME")"
    if [[ "$paths" == "$expected" ]]; then
      break
    fi
  done

  registrations="$(extension_registrations)"
  if [[ "$registrations" != "+$APP_EXTENSION" ]]; then
    log_error "预期仅启用 $APP_EXTENSION，实际注册记录如下："
    printf '%s\n' "${registrations:-无注册记录}" >&2
    return 1
  fi
  log_success "仅注册并启用了开发版扩展: $APP_EXTENSION"
  if [[ -z "$paths" ]]; then
    log_warn "未检测到扩展进程，请打开访达窗口后重试 verify。"
    if [[ "$ACTION" == "verify" ]]; then
      return 1
    fi
    return 0
  fi
  if [[ "$paths" != "$expected" ]]; then
    log_error "扩展进程路径与开发版不符: $paths"
    return 1
  fi
  log_success "扩展运行路径已确认: $paths"
}

running_binaries() {
  local pid
  while IFS= read -r pid; do
    /bin/ps -ww -p "$pid" -o comm= || continue
  done < <(/usr/bin/pgrep -u "$USER" -x "$1" || true) | sort -u
}

# 安全地清理编译缓存，避免危险删除
clean_derived_data() {
  # 安全审计：确保路径不为空，且父目录属于该项目，防止 rm -rf 误伤系统根目录或用户主目录
  if [[ -n "${DERIVED_DATA_PATH:-}" && "$DERIVED_DATA_PATH" == *"/DerivedData" && "$DERIVED_DATA_PATH" == "$ROOT_DIR/DerivedData" ]]; then
    unregister_build_product
    log_info "正在清理构建缓存: $DERIVED_DATA_PATH"
    rm -rf "$DERIVED_DATA_PATH"
  else
    log_error "未通过安全审计：拒绝清理无效路径 '${DERIVED_DATA_PATH:-}'"
    exit 1
  fi
}

# 安全地清理应用程序运行缓存，包括普通缓存和沙盒容器缓存
clean_app_cache() {
  log_info "正在清理 App 运行缓存..."
  # 定义需要清理的缓存路径列表
  local cache_paths=(
    "$HOME/Library/Caches/BetterMenu"
    "$HOME/Library/Containers/com.zombie.BetterMenu/Data/Library/Caches"
    "$HOME/Library/Containers/com.zombie.BetterMenu.FinderSync/Data/Library/Caches"
  )

  for path in "${cache_paths[@]}"; do
    if [[ -d "$path" ]]; then
      log_info "删除缓存目录: $path"
      # 安全审计：确保路径不为空，以用户主目录开头，且包含 BetterMenu 相关名称，防范误删
      if [[ -n "$path" && "$path" == "$HOME/Library/"* && "$path" == *"BetterMenu"* ]]; then
        rm -rf "$path"
      else
        log_warn "未通过安全审计，跳过删除路径: $path"
      fi
    fi
  done
  log_success "App 运行缓存清理完成"
}

# 执行 xcode 编译
build_app() {
  # 如果用户指定了跳过构建，验证已有产物后直接退出本函数
  if [[ "$NO_BUILD" == "true" ]]; then
    log_info "跳过构建阶段 (--no-build)"
    if [[ ! -d "$APP_BUNDLE" ]]; then
      log_error "找不到已构建的 App 产物: $APP_BUNDLE"
      log_error "请移除 --no-build 选项以进行首次构建。"
      exit 1
    fi
    return
  fi

  require_xcode

  # 安全地在当前用户会话中清理旧进程
  log_info "正在清理正在运行的旧进程..."
  pkill -u "$USER" -x "$APP_NAME" >/dev/null 2>&1 || true
  pkill -u "$USER" -x "$EXTENSION_NAME" >/dev/null 2>&1 || true

  # 必须在 xcodebuild 覆盖旧 appex 前注销，否则旧插件 UUID 会残留在系统扩展列表中。
  unregister_build_product

  log_info "开始编译项目 BetterMenu (Configuration: $CONFIGURATION)..."
  local start_time=$SECONDS

  if ! /usr/bin/xcodebuild \
    -project "$ROOT_DIR/$PROJECT_NAME" \
    -scheme "$SCHEME_NAME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    build; then
    log_error "构建失败！请检查 Xcode 编译器输出。"
    exit 1
  fi

  local duration=$((SECONDS - start_time))
  log_success "构建成功！耗时: ${duration}s"
}

# 注册 FinderSync 插件到系统 LaunchServices 中
refresh_extension_registration() {
  if [[ ! -d "$APP_EXTENSION" ]]; then
    log_error "找不到 Finder Sync 插件产物: $APP_EXTENSION"
    return 1
  fi

  unregister_installed_extension
  log_info "正在注册 Finder Sync 插件..."

  # 使用 lsregister 建立关联
  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f -R -trusted "$APP_BUNDLE" >/dev/null 2>&1 || true
  else
    log_warn "lsregister 未找到或不可执行，跳过 LaunchServices 关联步骤。"
  fi

  # 使用 pluginkit 进行强制更新
  /usr/bin/pluginkit -r "$APP_EXTENSION" >/dev/null 2>&1 || true
  /usr/bin/pluginkit -a "$APP_EXTENSION"
  /usr/bin/pluginkit -e use -i "$EXTENSION_BUNDLE_ID"
}

# 重启 Finder 以应用注册信息
restart_finder() {
  if [[ "$NO_RESTART_FINDER" == "true" ]]; then
    log_info "跳过重启 Finder 步骤 (--no-restart-finder)"
    return
  fi

  log_info "正在重启 Finder..."
  /usr/bin/killall Finder >/dev/null 2>&1 || true
  log_success "Finder 已重启"
}

# 启动应用程序主程序
open_app() {
  log_info "正在启动 $APP_NAME.app..."
  if /usr/bin/open -n "$APP_BUNDLE"; then
    log_success "$APP_NAME 启动成功"
  else
    log_error "$APP_NAME 启动失败"
    exit 1
  fi
}

# ------------------------------------------------------------------------------
# 6. 主逻辑执行控制
# ------------------------------------------------------------------------------

# 代码风格动作不需要编译产物，先在此分流并直接结束，避免走后续的清理与构建流程。
# swift-format 随 Xcode 提供，因此无需安装额外依赖，与 CI 使用的完全是同一份 .swift-format 规则。
if [[ "$ACTION" == "format" || "$ACTION" == "lint" ]]; then
  SWIFT_SOURCE_DIRS=(BetterMenu BetterMenuFinderSync BetterMenuTests)
  cd "$ROOT_DIR"

  if [[ "$ACTION" == "format" ]]; then
    log_info "正在按 .swift-format 就地格式化 Swift 源码..."
    xcrun swift-format format --configuration .swift-format --recursive --in-place \
      "${SWIFT_SOURCE_DIRS[@]}"
    log_success "代码格式化完成。"
  else
    log_info "正在检查 Swift 代码风格..."
    if xcrun swift-format lint --configuration .swift-format --recursive --strict \
      "${SWIFT_SOURCE_DIRS[@]}"; then
      log_success "代码风格检查通过。"
    else
      log_error "代码风格检查未通过，可执行 '$0 format' 自动修正。"
      exit 1
    fi
  fi
  exit 0
fi

# 步骤 A: 清理阶段。默认增量编译，仅在显式传入 --clean/--clean-cache 或执行 clean 动作时清理。
# clean 动作代表“清空全部本地状态”，因此两类缓存都要处理。
if [[ "$CLEAN" == "true" || "$ACTION" == "clean" ]]; then
  clean_derived_data
fi

if [[ "$CLEAN_CACHE" == "true" || "$ACTION" == "clean" ]]; then
  clean_app_cache
fi

# 如果动作是 clean，完成清理后直接退出，避免运行后续步骤
if [[ "$ACTION" == "clean" ]]; then
  log_success "清理操作全部完成。"
  exit 0
fi

# 步骤 B: 编译阶段
build_app

# 步骤 C: 插件注册与 Finder 重启
# 仅在非跳过构建时（代码变更需要重新注入），或者用户显式调用 register 动作时才触发，避免重复重启 Finder
if [[ "$NO_BUILD" == "false" || "$ACTION" == "register" ]]; then
  refresh_extension_registration
  restart_finder
  verify_extension
elif [[ "$ACTION" == "verify" ]]; then
  verify_extension
fi

# ------------------------------------------------------------------------------
# 7. 根据动作执行后续流程
# ------------------------------------------------------------------------------
case "$ACTION" in
  run)
    open_app
    ;;
  register)
    log_success "FinderSync 扩展注册与重启流程完成。"
    ;;
  debug)
    log_info "正在启动 LLDB 调试器..."
    if [[ ! -x "$APP_BINARY" ]]; then
      log_error "找不到二进制文件: $APP_BINARY"
      exit 1
    fi
    /usr/bin/lldb -- "$APP_BINARY"
    ;;
  logs)
    open_app
    log_info "开始实时监听 App 日志 (按下 Ctrl+C 退出)..."
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\" OR process == \"$EXTENSION_NAME\""
    ;;
  telemetry)
    open_app
    log_info "开始实时监听遥测日志 (subsystem: $BUNDLE_ID，按下 Ctrl+C 退出)..."
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  verify)
    if [[ "$(running_binaries "$APP_NAME")" != "$APP_BINARY" ]]; then
      open_app
      sleep 1
    fi
    log_info "正在验证组件状态..."
    app_paths="$(running_binaries "$APP_NAME")"
    if [[ "$app_paths" != "$APP_BINARY" ]]; then
      log_error "主程序运行路径异常: ${app_paths:-未运行}"
      exit 1
    fi
    log_success "主程序运行路径已确认: $app_paths"
    ;;
  clean)
    # 已在步骤 A 中执行并退出，此处为防万一的占位
    exit 0
    ;;
  *)
    log_error "未知的动作名称: $ACTION"
    usage
    ;;
esac
