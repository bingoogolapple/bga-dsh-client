#!/usr/bin/env bash
# 双版本打包：内置 Node.js 版（bundled） / 现状非内置版（plain）
# 用法：
#   ./scripts/build-release.sh [plain|bundled|two]
#     plain    默认：不携带 Node/dsh 运行时（依赖系统 npx/dsh/pnpm）—— 现状打包
#     bundled  捆绑 Node + dsh（src-tauri/resources/runtime），离线可用，产物名带 -bundled
#     two      一次出两个版本：dist/release/plain + dist/release/bundled
# 需先 npm install（装 @tauri-apps/cli）；内置版打包前会按需生成内置运行时。
# 发版前先 ./scripts/set-app-version.sh 对齐客户端应用版本，
# 保证 tauri.conf.json 版本与 tag 一致（release.yml 有校验）。
# 内置运行时的版本（node/pnpm/dsh）定义与修改入口见 RUNTIME-VERSIONING.md。

set -euo pipefail
cd "$(dirname "$0")/.."

variant="${1:-plain}"
if [[ "$variant" != "plain" && "$variant" != "bundled" && "$variant" != "two" ]]; then
  echo "用法: $0 [plain|bundled|two]" >&2
  exit 1
fi

# 内置运行时版本来自 bundle-runtime.mjs 常量（唯一事实来源，本文件不硬编码）
default_ver() { # NODE_VER | DSH_VERSION | PNPM_VERSION
  sed -nE "s/.*const $1 = '([^']+)'.*/\1/p" scripts/bundle-runtime.mjs | head -1
}
DEFAULT_NODE_VER="$(default_ver NODE_VER)"
DEFAULT_DSH_VERSION="$(default_ver DSH_VERSION)"
DEFAULT_PNPM_VERSION="$(default_ver PNPM_VERSION)"

# 内置版附加配置：把 runtime 打进包 + 产物名加 -bundled 后缀与普通版区分
BUNDLE_EXTRA=()
if [[ "$variant" == "bundled" || "$variant" == "two" ]]; then
  # manifest 与目标（版本 + 平台）一致才复用；否则删除重建。
  # 平台参与比较：本地/CI 换平台构建（如交叉 RUNTIME_TARGET、Linux runner）时，
  # 防止把别的平台的 runtime 静默复用（node 二进制与 prebuilds 是平台相关的）。
  runtime_fresh() {
    local mf="src-tauri/resources/runtime/runtime-manifest.json"
    [[ -f "$mf" ]] || return 1
    # 目标平台与 bundle-runtime.mjs 的 manifest.platform（process.platform / RUNTIME_TARGET）对齐：
    # Windows 的 Git Bash uname 输出 MINGW64_*，需映射回 win32
    local plat="${RUNTIME_TARGET:-}"
    if [[ -z "$plat" ]]; then
      case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) plat="win32" ;;
        *) plat="$(uname -s | tr A-Z a-z)" ;;
      esac
    fi
    node -e '
      const fs = require("fs")
      const path = require("path")
      const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
      const [dn, dd, dp, plat] = process.argv.slice(2)
      const want = { nodeVersion: dn, dshVersion: dd, pnpmVersion: String(dp), platform: plat }
      if (!(m.nodeVersion === want.nodeVersion && m.dshVersion === want.dshVersion && m.pnpmVersion === want.pnpmVersion && m.platform === want.platform)) {
        console.error(`[build-release] 已有 runtime ${m.nodeVersion}/${m.dshVersion}/${m.pnpmVersion}(${m.platform}) 与目标 ${want.nodeVersion}/${want.dshVersion}/${want.pnpmVersion}(${want.platform}) 不一致，重新生成`)
        process.exit(1)
      }
      // 内容完整性校验：manifest 匹配不代表文件齐全。历史上 runtime-manifest.json 曾
      // 被误提交入库，CI 上 nd/ 被 gitignore 排除导致只复用空目录（bundled 包缺 Node）。
      // 现在 manifest 不入库（见 .gitignore），此处再兜底：Node 可执行文件与 dsh 入口
      // 任一缺失即判定不可复用，重新生成。
      const base = path.dirname(process.argv[1])
      const isWin = want.platform === "win32"
      const nodeBin = path.join(base, "nd", isWin ? "node.exe" : "bin", isWin ? "" : "node")
      const dshBin = path.join(base, "rt", "node_modules", ".bin", isWin ? "dsh.cmd" : "dsh")
      if (!fs.existsSync(nodeBin) || !fs.existsSync(dshBin)) {
        console.error(`[build-release] runtime manifest 匹配但内容缺失（缺 ${nodeBin} 或 ${dshBin}），重新生成`)
        process.exit(1)
      }
      process.exit(0)
    ' "$mf" "$DEFAULT_NODE_VER" "$DEFAULT_DSH_VERSION" "$DEFAULT_PNPM_VERSION" "$plat"
  }
  if runtime_fresh; then
    echo "复用 src-tauri/resources/runtime（$(du -sh src-tauri/resources/runtime | cut -f1)）"
  else
    # 注意：macOS runner 自带 bash 3.2 会把变量名后紧跟的全角标点（如 ））并进
    # 变量名导致 unbound variable，故此处必须用 ${VAR} 显式分隔边界。
    echo "生成/重建内置运行时（版本：node $DEFAULT_NODE_VER / dsh $DEFAULT_DSH_VERSION / pnpm ${DEFAULT_PNPM_VERSION}）…"
    rm -rf src-tauri/resources/runtime
    node scripts/bundle-runtime.mjs
  fi
  BUNDLE_EXTRA=(--config '{"bundle":{"resources":{"resources/runtime":"runtime"}}}')
fi

# SECONDS 是 Bash 3.2 内置计时器；命令失败时也记录耗时并返回原退出码。
run_timed() {
  local label="$1" started=$SECONDS status
  shift
  printf '[build-release] start %s\n' "$label"
  if "$@"; then
    status=0
  else
    status=$?
  fi
  printf '[build-release] finish %s elapsed=%ss status=%s\n' "$label" "$((SECONDS - started))" "$status"
  return "$status"
}

stage_macos_app() {
  # 显式串联命令：run_timed 为捕获退出码而使用 if，不能依赖函数内的 set -e。
  mkdir "$2/payload" &&
    ditto "$1" "$2/payload/${1##*/}" &&
    ln -s /Applications "$2/payload/Applications"
}

# 两种 Mac 架构都先由 Tauri 编译、签名 .app，再从普通目录生成只读 ULFO 映像。
# 这条流程避免为布置 DMG 而挂载可写映像，且仅在校验通过后归档 .app 与 DMG。
build_staged_macos_dmg() (
  local app="$1" out_dir="$2" variant="$3" dmg_arch="$4"
  local app_name="${app##*/}"
  local product="${app_name%.app}"
  local version staging dmg suffix=""
  version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
  if [[ "$variant" == "bundled" ]]; then suffix="-bundled"; fi
  dmg="${product}_${version}_${dmg_arch}${suffix}.dmg"
  staging="$(mktemp -d "$out_dir/.dmg.XXXXXXXX")"
  trap 'rm -rf "$staging"' EXIT

  run_timed "$variant / stage app" stage_macos_app "$app" "$staging"
  run_timed "$variant / hdiutil create" hdiutil create -srcfolder "$staging/payload" -volname "$product" -fs HFS+ -format ULFO "$staging/$dmg"
  run_timed "$variant / hdiutil verify" hdiutil verify "$staging/$dmg"
  mv "$staging/payload/$app_name" "$staging/$dmg" "$out_dir/"
)

build_one() {
  variant="$1"
  out_dir="dist/release/$variant"
  rm -rf "$out_dir"
  mkdir -p "$out_dir"

  echo "==> tauri build ($variant)…"
  local tauri_args=(build)
  local dmg_arch=""
  if [[ "${TAURI_BUILD_VERBOSE:-0}" == 1 ]]; then
    tauri_args+=(--verbose)
  fi
  if [[ "$variant" == "bundled" ]]; then
    tauri_args+=("${BUNDLE_EXTRA[@]}")
  fi
  if [[ "$(uname -s)" == "Darwin" ]]; then
    case "$(uname -m)" in
      arm64) dmg_arch="aarch64" ;;
      x86_64) dmg_arch="x64" ;;
      *) echo "不支持的 macOS 架构: $(uname -m)" >&2; return 1 ;;
    esac
    tauri_args+=(--bundles app)
  fi
  if [[ -n "$dmg_arch" ]]; then
    run_timed "$variant / Tauri .app compile and sign" npm run tauri -- "${tauri_args[@]}"
  else
    npm run tauri -- "${tauri_args[@]}"
  fi

  bundle_root="src-tauri/target/release/bundle"
  if [[ -n "$dmg_arch" ]]; then
    build_staged_macos_dmg "$bundle_root/macos/DeepSeekHarness.app" "$out_dir" "$variant" "$dmg_arch"
    echo "==> 产物: $out_dir"
    ls -la "$out_dir"
    return
  fi
  if [[ -d "$bundle_root/nsis" ]]; then
    cp "$bundle_root/nsis/"*.exe "$out_dir/" 2>/dev/null || true
  fi
  # Linux（deb 目标；appimage 产物若在也一并归档）
  if [[ -d "$bundle_root/deb" ]]; then
    cp "$bundle_root/deb/"*.deb "$out_dir/" 2>/dev/null || true
  fi
  if [[ -d "$bundle_root/appimage" ]]; then
    cp "$bundle_root/appimage/"*.AppImage "$out_dir/" 2>/dev/null || true
  fi
  # Tauri v2 的产物名不可经配置覆盖，内置版用后缀区分：
  #   deb/appimage/exe 追加 -bundled；macOS 已在上方单独归档。
  if [[ "$variant" == "bundled" ]]; then
    for f in "$out_dir/"*.deb "$out_dir/"*.AppImage "$out_dir/"*.exe; do
      [[ -f "$f" ]] && mv "$f" "${f%.*}-bundled.${f##*.}"
    done
  fi
  echo "==> 产物: $out_dir"
  ls -la "$out_dir"
}

if [[ "$variant" == "two" ]]; then
  build_one plain
  build_one bundled
else
  build_one "$variant"
fi
