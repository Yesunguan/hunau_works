#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="湘农作业"
EXEC_NAME="hunau_works"
BUILD_BUNDLE_DIR="$ROOT_DIR/.build-bundle"
STAGING_DIR="$ROOT_DIR/.build-dmg/staging"
OUT_DIR="$ROOT_DIR/.build-dmg"

SKIP_BUILD=0
if [[ "${1:-}" == "--skip-build" ]]; then
    SKIP_BUILD=1
    shift
fi

DEFAULT_VERSION="$(
    awk '/CFBundleShortVersionString/{getline; gsub(/.*<string>|<\/string>.*/, "", $0); print; exit}' \
        "$ROOT_DIR/scripts/build_app.sh" | tr -d '[:space:]'
)"
VERSION="${1:-${DEFAULT_VERSION:-1.3.0}}"
DMG_NAME="${EXEC_NAME}-v${VERSION}-macOS-arm64.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"

if [[ "$SKIP_BUILD" -eq 0 ]]; then
    "$ROOT_DIR/scripts/build_app.sh"
fi

APP_SRC="$BUILD_BUNDLE_DIR/$APP_NAME.app"
if [[ ! -d "$APP_SRC" ]]; then
    if [[ -d "/Applications/$APP_NAME.app" ]]; then
        APP_SRC="/Applications/$APP_NAME.app"
    else
        echo "ERROR: Built app bundle not found at $APP_SRC" >&2
        exit 1
    fi
fi

echo "==> [DMG 1/3] Preparing staging folder for $DMG_NAME..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_SRC" "$STAGING_DIR/$APP_NAME.app"
xattr -cr "$STAGING_DIR/$APP_NAME.app" 2>/dev/null || true
codesign --verify --deep --strict "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/安装与首次打开说明.txt" <<EOF
湘农作业（hunau_works）v${VERSION} · macOS (Apple Silicon arm64)
============================================================

一、系统要求
- 仅支持 Apple Silicon（M1 / M2 / M3 / M4 系列芯片）Mac
- 系统需为 macOS 26.0（Tahoe）或更高版本

二、安装方法
1. 将「湘农作业.app」直接拖入右侧「Applications（应用程序）」文件夹即可。

三、首次打开遇到“无法验证开发者 / 已损坏”提示怎么办？
本软件开源免费且未购买苹果付费开发者证书公证，从浏览器下载时会附带系统隔离标记。请任选以下一种方式放行（仅首次需要）：

方式 A（图形界面）：
1. 先双击尝试打开一次「湘农作业」，弹窗后点关闭/取消（切勿点移到废纸篓）；
2. 打开 macOS「系统设置」→「隐私与安全性」，向下滚动点「仍要打开」即可。

方式 B（终端一行命令）：
打开「终端（Terminal）」，粘贴运行下面这行命令后回车即可直接打开：
xattr -cr /Applications/湘农作业.app

四、数据位置
所有作业与课表保存在本地：~/Library/Application Support/hunau_works/store.json
DeepSeek API Key（可选）保存在本机 macOS 钥匙串中，绝不上传第三方。
EOF

echo "==> [DMG 2/3] Creating compressed disk image ($DMG_NAME)..."
hdiutil create \
    -volname "$APP_NAME v${VERSION}" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "==> [DMG 3/3] Verifying DMG & mounted app signature..."
hdiutil verify "$DMG_PATH"
MOUNT_POINT="$(mktemp -d /tmp/hunau_dmg_verify.XXXXXX)"
cleanup_mount() {
    if mount | grep -q "on $MOUNT_POINT "; then
        hdiutil detach "$MOUNT_POINT" -quiet || true
    fi
    rmdir "$MOUNT_POINT" 2>/dev/null || true
}
trap cleanup_mount EXIT

hdiutil attach "$DMG_PATH" -mountpoint "$MOUNT_POINT" -nobrowse -readonly -quiet
ls -la "$MOUNT_POINT"
codesign --verify --deep --strict "$MOUNT_POINT/$APP_NAME.app"
file "$MOUNT_POINT/$APP_NAME.app/Contents/MacOS/$EXEC_NAME"
cleanup_mount
trap - EXIT

rm -rf "$STAGING_DIR"
echo "==> Done! Created DMG at: $DMG_PATH"
ls -lh "$DMG_PATH"
