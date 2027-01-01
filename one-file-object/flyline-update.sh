#!/usr/bin/env bash
set -euo pipefail

REPO="HalFrgrd/flyline"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"
GH_PROXY="${GH_PROXY:-https://gh.dpik.top/}"
INSTALL_DIR="${FLYLINE_LOAD_DIR:-$HOME/.local/lib}"
LIB_NAME="libflyline.so"
TMP_DIR=$(mktemp -d)

cleanup() { [ -n "$TMP_DIR" ] && rm -rf "$TMP_DIR"; }
trap cleanup EXIT

[ -z "$INSTALL_DIR" ] && INSTALL_DIR="$HOME/.local/lib"

# ---------- 1. 获取最新版本及 sha256 ----------
echo "==> 从 ${API_URL} 获取最新版本信息..."
API_RESPONSE=$(curl -sSfL "$API_URL" 2>/dev/null) || {
    echo "无法获取版本信息，请检查网络。" >&2
    exit 1
}

LATEST_VERSION=$(echo "$API_RESPONSE" | grep -oP '"tag_name":\s*"\K[^"]+' | head -1)
LATEST_VERSION="${LATEST_VERSION#v}"          # 去掉 v 前缀，方便比较

if [ -z "$LATEST_VERSION" ]; then
    echo "无法解析最新版本号。" >&2
    exit 1
fi
echo "最新版本: v${LATEST_VERSION}"

# ---------- 2. 检查本地安装状态 ----------
if [ -f "${INSTALL_DIR}/${LIB_NAME}" ]; then
    INSTALLED=true
else
    INSTALLED=false
fi

if [ "$INSTALLED" = false ]; then
    echo "flyline 尚未安装在 ${INSTALL_DIR}。"
    read -rp "是否安装最新版 v${LATEST_VERSION}？ [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || { echo "已取消。"; exit 0; }
else
    # 检测已安装版本
    INSTALLED_VERSION=""
    if [ -n "${FLYLINE_VERSION:-}" ]; then
        INSTALLED_VERSION="${FLYLINE_VERSION#v}"
    else
        LINK_TARGET=$(readlink -f "${INSTALL_DIR}/${LIB_NAME}" 2>/dev/null || true)
        if [[ "$LINK_TARGET" == *"libflyline.so."* ]]; then
            INSTALLED_VERSION="${LINK_TARGET##*.libflyline.so.}"
        fi
    fi

    if [ -n "$INSTALLED_VERSION" ]; then
        echo "当前版本: v${INSTALLED_VERSION} 在 ${INSTALL_DIR}"
        # 版本比较：如果当前版本大于等于最新版本，则无需更新
        if [ "$(printf '%s\n' "$INSTALLED_VERSION" "$LATEST_VERSION" | sort -V | head -n1)" = "$LATEST_VERSION" ]; then
            echo "已是最新版本，无需更新。"
            exit 0
        fi
        echo "发现新版本: v${INSTALLED_VERSION} -> v${LATEST_VERSION}"
    else
        echo "无法检测当前版本，将直接更新到最新版 v${LATEST_VERSION}。"
    fi

    read -rp "是否继续更新？ [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || { echo "已取消。"; exit 0; }
fi

# ---------- 3. 下载并安装 ----------
ASSET_NAME="libflyline-v${LATEST_VERSION}-x86_64-unknown-linux-gnu.tar.gz"
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/v${LATEST_VERSION}/${ASSET_NAME}"
PROXY_URL="${GH_PROXY}${DOWNLOAD_URL}"

echo "==> 下载 ${PROXY_URL} ..."
curl -SfL --progress-bar "$PROXY_URL" -o "${TMP_DIR}/${ASSET_NAME}" || {
    echo "下载失败。可尝试更换代理或检查网络。" >&2
    exit 1
}
echo "==> 下载 ${PROXY_URL}.sha256 ..."
curl -SfL --progress-bar "${PROXY_URL}.sha256" -o "${TMP_DIR}/${ASSET_NAME}.sha256" || {
    echo "下载失败。可尝试更换代理或检查网络。" >&2
    exit 1
}
EXPECTED_SHA256=$(cat ${TMP_DIR}/${ASSET_NAME}.sha256 | sed 's/ [^ ]*$//' | sed 's/[\t ]\+$//')

if [ -n "$EXPECTED_SHA256" ]; then
    echo "==> 校验 sha256..."
    ACTUAL_SHA256=$(sha256sum "${TMP_DIR}/${ASSET_NAME}" | awk '{print $1}')
    if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
        echo "sha256 校验失败！" >&2
        echo "  期望: '${EXPECTED_SHA256}'" >&2
        echo "  实际: '${ACTUAL_SHA256}'" >&2
        exit 1
    fi
    echo "sha256 校验通过。"
fi

echo "==> 解压..."
tar -xzf "${TMP_DIR}/${ASSET_NAME}" -C "${TMP_DIR}"
EXTRACTED_LIB=$(find "$TMP_DIR" -name "${LIB_NAME}.${LATEST_VERSION}" -type f | head -1)
[ -n "$EXTRACTED_LIB" ] || { echo "压缩包中未找到 ${LIB_NAME}.${LATEST_VERSION}" >&2; exit 1; }

mkdir -p "$INSTALL_DIR"
echo "==> 复制 "$EXTRACTED_LIB" 到 "${INSTALL_DIR}/${LIB_NAME}.${LATEST_VERSION}""
echo "==> 创建软链接 "${LIB_NAME}.${LATEST_VERSION}" -> "${INSTALL_DIR}/${LIB_NAME}""
cp "$EXTRACTED_LIB" "${INSTALL_DIR}/${LIB_NAME}.${LATEST_VERSION}"
ln -sfn "${LIB_NAME}.${LATEST_VERSION}" "${INSTALL_DIR}/${LIB_NAME}"

echo "==> 安装完成: v${LATEST_VERSION}"

