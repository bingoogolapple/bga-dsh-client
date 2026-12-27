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

# 两种 Mac 架构都先由 Tauri 打包并签名 .app，再从普通目录生成只读映像。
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

  # Intel 的内置版在托管 runner 上用低压缩 UDZO 节省时间。
  # Apple Silicon 测得 ULFO 更小且更快，普通版也沿用原压缩格式。
  local image_args=(-format ULFO)
  if [[ "$dmg_arch" == x64 && "$variant" == bundled ]]; then
    image_args=(-format UDZO -tgtimagekey zlib-level=1)
  fi
  run_timed "$variant / stage app" stage_macos_app "$app" "$staging"
  run_timed "$variant / codesign verify" codesign --verify --strict "$staging/payload/$app_name"
  run_timed "$variant / hdiutil create (${image_args[1]})" bash scripts/create-dmg.sh "$staging/$dmg" \
    -srcfolder "$staging/payload" -volname "$product" -fs HFS+ "${image_args[@]}"
  run_timed "$variant / hdiutil verify" hdiutil verify "$staging/$dmg"
  printf '[build-release] %s DMG bytes=%s\n' "$variant" "$(stat -f %z "$staging/$dmg")"
  mv "$staging/payload/$app_name" "$staging/$dmg" "$out_dir/"
)

build_one() {
  local variant="$1"
  local out_dir="dist/release/$variant"
  rm -rf "$out_dir"
  mkdir -p "$out_dir"

  echo "==> tauri bundle ($variant)…"
  local tauri_args=(bundle)
  local dmg_arch=""
  if [[ "${TAURI_BUILD_VERBOSE:-0}" == 1 ]]; then
    tauri_args+=(--verbose)
  fi
  if [[ "$variant" == "bundled" ]]; then
    run_timed "内置运行时" node scripts/bundle-runtime.mjs --if-needed
    tauri_args+=(--config '{"bundle":{"resources":{"resources/runtime":"runtime"}}}')
  fi
  if [[ "$(uname -s)" == "Darwin" ]]; then
    case "$(uname -m)" in
      arm64) dmg_arch="aarch64" ;;
      x86_64) dmg_arch="x64" ;;
      *) echo "不支持的 macOS 架构: $(uname -m)" >&2; return 1 ;;
    esac
    tauri_args+=(--bundles app)
  fi
  run_timed "$variant / Tauri bundle and sign" npm run tauri -- "${tauri_args[@]}"

  local bundle_root="src-tauri/target/release/bundle"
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

# bundled 在打包环节添加资源，Rust 可执行文件在两种安装包之间复用。
compile_args=(build --no-bundle)
if [[ "${TAURI_BUILD_VERBOSE:-0}" == 1 ]]; then
  compile_args+=(--verbose)
fi
run_timed "Rust release compile" npm run tauri -- "${compile_args[@]}"

if [[ "$variant" == "two" ]]; then
  build_one plain
  build_one bundled
else
  build_one "$variant"
fi
