#!/bin/sh
set -eu

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
PACKAGE_FILE="${REPO_ROOT}/package.blood"
MAIN_FILE="${REPO_ROOT}/main.blood"

if [ ! -f "$PACKAGE_FILE" ]; then
    echo "错误: 未找到 ${PACKAGE_FILE}" >&2
    exit 1
fi

if [ ! -f "$MAIN_FILE" ]; then
    echo "错误: 未找到 ${MAIN_FILE}" >&2
    exit 1
fi

PKG_VER="$(sed -n 's/^[[:space:]]*version:[[:space:]]*"\([^"]*\)".*/\1/p' "$PACKAGE_FILE" | head -n 1)"

MAIN_VER="$(awk '
    /pub fn version_str\(\)/ { in_fn = 1; next }
    in_fn && /"/ {
        line = $0
        sub(/^[^"]*"/, "", line)
        sub(/".*$/, "", line)
        print line
        exit
    }
    in_fn && /^\}/ { in_fn = 0 }
' "$MAIN_FILE")"

if [ -z "$PKG_VER" ]; then
    echo "错误: 无法从 package.blood 提取 version" >&2
    exit 1
fi

if [ -z "$MAIN_VER" ]; then
    echo "错误: 无法从 main.blood 的 version_str() 提取版本号" >&2
    exit 1
fi

if [ "$PKG_VER" != "$MAIN_VER" ]; then
    echo "错误: 版本号不一致 — package.blood 为 '${PKG_VER}'，main.blood 为 '${MAIN_VER}'" >&2
    exit 1
fi

if [ "$#" -ge 1 ] && [ -n "$1" ]; then
    TAG="$1"
    case "$TAG" in
        v*) ;;
        *)
            echo "错误: Git tag '${TAG}' 必须以 'v' 开头（例如 v${PKG_VER}）" >&2
            exit 1
            ;;
    esac
    TAG_VER="${TAG#v}"
    if [ "$TAG_VER" != "$PKG_VER" ]; then
        echo "错误: Git tag '${TAG}' 与源码版本 '${PKG_VER}' 不一致" >&2
        exit 1
    fi
else
    TAG="v${PKG_VER}"
fi

PRERELEASE="false"
case "$PKG_VER" in
    *-*) PRERELEASE="true" ;;
esac

if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
        echo "version=${PKG_VER}"
        echo "tag=${TAG}"
        echo "prerelease=${PRERELEASE}"
    } >> "$GITHUB_OUTPUT"
fi

echo "版本校验通过: tag=${TAG}, version=${PKG_VER}, prerelease=${PRERELEASE}"
