#!/bin/sh
set -eu

REPO="try-to-fly/bccusage"
VERSION="${BCCUSAGE_VERSION:-}"
INSTALL_DIR="${BCCUSAGE_INSTALL_DIR:-${HOME}/.local/bin}"

usage() {
    cat <<EOF
用法: install.sh [选项]

从 GitHub Releases 下载并安装 bccusage 预编译二进制（带 SHA256 校验）。

选项:
  --version <版本>   指定安装版本（如 v0.1.0 或 0.1.0，默认安装最新 Release）
  --dir <目录>       指定安装目录（默认 ~/.local/bin）
  -h, --help         显示帮助

环境变量:
  BCCUSAGE_VERSION       同 --version
  BCCUSAGE_INSTALL_DIR   同 --dir
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            if [ "$#" -lt 2 ]; then
                echo "错误: --version 需要参数" >&2
                exit 1
            fi
            VERSION="$2"
            shift 2
            ;;
        --version=*)
            VERSION="${1#--version=}"
            shift
            ;;
        --dir)
            if [ "$#" -lt 2 ]; then
                echo "错误: --dir 需要参数" >&2
                exit 1
            fi
            INSTALL_DIR="$2"
            shift 2
            ;;
        --dir=*)
            INSTALL_DIR="${1#--dir=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "错误: 未知参数 '$1'" >&2
            usage >&2
            exit 1
            ;;
    esac
done

need_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "错误: 缺少必要命令 '$1'" >&2
        exit 1
    fi
}

need_cmd curl
need_cmd tar
need_cmd mktemp

if command -v sha256sum >/dev/null 2>&1; then
    HASH_TOOL="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
    HASH_TOOL="shasum"
else
    echo "错误: 缺少 SHA256 校验工具（需要 sha256sum 或 shasum）" >&2
    exit 1
fi

OS="$(uname -s)"
ARCH="$(uname -m)"

case "${OS}:${ARCH}" in
    Darwin:arm64|Darwin:aarch64)
        TARGET="macos-arm64"
        ;;
    Darwin:x86_64)
        echo "错误: Blood 官方目前仅提供 macOS Apple Silicon (arm64) 预编译工具链，暂不支持 Intel Mac (x86_64) 预编译包。" >&2
        exit 1
        ;;
    Linux:x86_64|Linux:amd64)
        TARGET="linux-x86_64"
        ;;
    Linux:aarch64|Linux:arm64)
        TARGET="linux-arm64"
        ;;
    *)
        echo "错误: 暂不支持当前平台 ${OS}/${ARCH}" >&2
        exit 1
        ;;
esac

resolve_latest_tag() {
    effective_url="$(curl -fsSI -o /dev/null -w '%{url_effective}' -L "https://github.com/${REPO}/releases/latest" 2>/dev/null || true)"
    tag="${effective_url##*/}"
    if [ -n "$tag" ] && [ "$tag" != "latest" ] && [ "$tag" != "releases" ]; then
        printf '%s\n' "$tag"
        return 0
    fi
    api_json="$(curl -fsSL -H "Accept: application/vnd.github+json" "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null || true)"
    tag="$(printf '%s\n' "$api_json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    if [ -n "$tag" ]; then
        printf '%s\n' "$tag"
        return 0
    fi
    return 1
}

if [ -z "$VERSION" ]; then
    echo "正在解析 ${REPO} 最新版本..."
    if ! TAG="$(resolve_latest_tag)"; then
        echo "错误: 无法获取最新版本，请检查网络或使用 --version 指定版本。" >&2
        exit 1
    fi
else
    case "$VERSION" in
        v*) TAG="$VERSION" ;;
        *) TAG="v${VERSION}" ;;
    esac
fi

ARCHIVE="bccusage-${TAG}-${TARGET}.tar.gz"
BASE_URL="https://github.com/${REPO}/releases/download/${TAG}"

TMPDIR="$(mktemp -d)"
cleanup() {
    rm -rf "$TMPDIR"
}
trap cleanup EXIT INT TERM

echo "正在下载 ${ARCHIVE} (${TAG})..."
if ! curl -fsSL "${BASE_URL}/${ARCHIVE}" -o "${TMPDIR}/${ARCHIVE}"; then
    echo "错误: 下载 ${BASE_URL}/${ARCHIVE} 失败，请确认版本 ${TAG} 与平台 ${TARGET} 存在。" >&2
    exit 1
fi

echo "正在下载 SHA256SUMS.txt..."
if ! curl -fsSL "${BASE_URL}/SHA256SUMS.txt" -o "${TMPDIR}/SHA256SUMS.txt"; then
    echo "错误: 下载 ${BASE_URL}/SHA256SUMS.txt 失败。" >&2
    exit 1
fi

EXPECTED_HASH="$(awk -v f="$ARCHIVE" '{ name=$2; sub(/^\*/, "", name); if (name == f) { print $1; exit } }' "${TMPDIR}/SHA256SUMS.txt")"
if [ -z "$EXPECTED_HASH" ]; then
    echo "错误: SHA256SUMS.txt 中未找到 ${ARCHIVE} 的校验条目。" >&2
    exit 1
fi

if [ "$HASH_TOOL" = "sha256sum" ]; then
    ACTUAL_HASH="$(sha256sum "${TMPDIR}/${ARCHIVE}" | awk '{ print $1 }')"
else
    ACTUAL_HASH="$(shasum -a 256 "${TMPDIR}/${ARCHIVE}" | awk '{ print $1 }')"
fi

if [ "$EXPECTED_HASH" != "$ACTUAL_HASH" ]; then
    echo "错误: SHA256 校验失败（期望 ${EXPECTED_HASH}，实际 ${ACTUAL_HASH}）" >&2
    exit 1
fi
echo "SHA256 校验通过。"

EXTRACT_DIR="${TMPDIR}/extract"
mkdir -p "$EXTRACT_DIR"
tar -xzf "${TMPDIR}/${ARCHIVE}" -C "$EXTRACT_DIR"

BIN_SRC=""
if [ -f "${EXTRACT_DIR}/bccusage" ]; then
    BIN_SRC="${EXTRACT_DIR}/bccusage"
else
    BIN_SRC="$(find "$EXTRACT_DIR" -type f -name bccusage | head -n 1 || true)"
fi

if [ -z "$BIN_SRC" ] || [ ! -f "$BIN_SRC" ]; then
    echo "错误: 压缩包中未找到 bccusage 可执行文件。" >&2
    exit 1
fi

mkdir -p "$INSTALL_DIR"
DEST="${INSTALL_DIR}/bccusage"
cp "$BIN_SRC" "$DEST"
chmod 755 "$DEST"

echo "已安装到 ${DEST}"
"$DEST" --version

case ":${PATH}:" in
    *":${INSTALL_DIR}:"*) ;;
    *)
        echo ""
        echo "提示: ${INSTALL_DIR} 当前不在 PATH 中，可将其加入 shell 配置（如 ~/.zshrc 或 ~/.bashrc）："
        echo "  export PATH=\"${INSTALL_DIR}:\$PATH\""
        ;;
esac
