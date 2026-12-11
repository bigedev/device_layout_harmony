#!/usr/bin/env bash
# 本地发布 device_layout_harmony 到 pub.dev。
#
#   tool/publish.sh             先跑检查，确认后发布
#   tool/publish.sh --dry-run   只跑检查
#
# 骨架照 device_layout / chinese_codec / hyperlens 的 tool/publish.sh（版本一致性 /
# 镜像 / 代理 / 凭据探测那一套原样搬过来），四处是这个包自己的情况：
#   1. **依赖方向**：本包依赖核心包 `device_layout`。pub 上必须先有核心包 0.1.0，
#      所以本地开发用 `pubspec_overrides.yaml` 把 `device_layout: ^0.1.0` 覆盖回
#      `../device_layout`（该文件不入库、也不进发布包）。真正发布时覆盖必须删掉，
#      否则检查与测试跑的是同盘副本，不是使用方拿到的那份（pub 也会给一条 hint）。
#   2. 这是 **Flutter 插件包**（pubspec 有 `flutter.plugin.platforms.ohos`），分析与
#      测试走 `flutter pub`；`dart pub publish` 会以「依赖 flutter sdk」拒掉。
#   3. **`ohos/` 必须进包**：ArkTS 侧实现是插件的本体，漏了它包能发出去但装上没反应。
#      `example/` 与 `tool/` 不进包（`.pubignore` 已排除），归档自检里会验这两条。
#   4. **不跑 `dart format`**：同 device_layout，仓库是旧式排版，格式化靠 review。
#
# 环境上的两个坑（同 chinese_codec）：
#   1. 本机 ~/.zshrc 设了 PUB_HOSTED_URL=https://pub.flutter-io.cn（国内镜像）。镜像只读、
#      不代理发布，所以 publish 这几步单独把 PUB_HOSTED_URL 覆盖成 pub.dev。
#   2. 默认走本地 7897（Clash Verge 的 mixed 端口），连不上自动直连。换端口用
#      PUB_PROXY=... / PUB_SOCKS_PROXY=...，强制直连用 PUB_PROXY=。
set -euo pipefail

cd "$(dirname "$0")/.."

FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
PUB_PROXY="${PUB_PROXY-http://127.0.0.1:7897}"
PUB_SOCKS_PROXY="${PUB_SOCKS_PROXY-socks5://127.0.0.1:7897}"
PUB_PUBLISH_URL="${PUB_PUBLISH_URL:-https://pub.dev}"

DRY_RUN_ONLY=0
if [ "${1:-}" = '--dry-run' ]; then
  DRY_RUN_ONLY=1
fi

# pub 的凭据位置随平台/版本不同：macOS 上是 ~/Library/Application Support/dart，
# Linux 与老版本在 $XDG_CONFIG_HOME/dart 或 ~/.config/dart。写死任何一个都会误判成
# 「没登录」，所以按候选顺序探测，也可以用 PUB_CREDENTIALS 直接指定。
CREDENTIALS="${PUB_CREDENTIALS:-}"
if [ -z "${CREDENTIALS}" ]; then
  for candidate in \
    "${XDG_CONFIG_HOME:-${HOME}/.config}/dart/pub-credentials.json" \
    "${HOME}/Library/Application Support/dart/pub-credentials.json"; do
    if [ -f "${candidate}" ]; then
      CREDENTIALS="${candidate}"
      break
    fi
  done
fi

# ---------- 版本一致性 ----------
VERSION="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -1)"
if [ -z "${VERSION}" ]; then
  echo 'pubspec.yaml 里没有 version'
  exit 1
fi

for changelog in CHANGELOG.md CHANGELOG.cn.md; do
  if [ ! -f "${changelog}" ]; then
    echo "缺少 ${changelog}"
    exit 1
  fi
  if ! grep -qE "^## ${VERSION} - [0-9]{4}-[0-9]{2}-[0-9]{2}$" "${changelog}"; then
    echo "${changelog} 里没有 \`## ${VERSION} - YYYY-MM-DD\` 标题，先补上再发"
    exit 1
  fi
done

HEADING_EN="$(grep -m1 "^## ${VERSION} - " CHANGELOG.md)"
HEADING_CN="$(grep -m1 "^## ${VERSION} - " CHANGELOG.cn.md)"
if [ "${HEADING_EN}" != "${HEADING_CN}" ]; then
  echo '两份 CHANGELOG 的本版标题行不一致：'
  echo "  CHANGELOG.md     ${HEADING_EN}"
  echo "  CHANGELOG.cn.md  ${HEADING_CN}"
  exit 1
fi
echo "== 版本 ${VERSION}，发布目标 ${PUB_PUBLISH_URL} =="

# ---------- 可发布性 ----------
if grep -q '^publish_to:' pubspec.yaml; then
  echo 'pubspec.yaml 里还有 publish_to（当前指向本地/私有源），删掉这一行才能发布：'
  grep -n '^publish_to:' pubspec.yaml
  exit 1
fi

# 依赖必须是版本约束：path 依赖会让 pub 直接拒发，也会让使用方解析不到。
if grep -A2 '^  device_layout:' pubspec.yaml | grep -q 'path:'; then
  echo 'device_layout 还是 path 依赖，改成版本约束再发：'
  echo '  device_layout: ^0.1.0   # 核心包先上架 pub.dev'
  exit 1
fi

if [ -f pubspec_overrides.yaml ]; then
  if [ "${DRY_RUN_ONLY}" -eq 1 ]; then
    echo '注意：pubspec_overrides.yaml 还在，dry-run 照跑；真正发布前删掉它，'
    echo '      否则检查与测试跑的是同盘副本，不是使用方拿到的那份。'
  else
    echo 'pubspec_overrides.yaml 还在：删掉它（核心包已上架后不再需要），再跑一次。'
    exit 1
  fi
fi

# ---------- pana 元数据 ----------
DESCRIPTION="$(sed -n 's/^description:[[:space:]]*//p' pubspec.yaml | head -1)"
DESCRIPTION="${DESCRIPTION#\"}"
DESCRIPTION="${DESCRIPTION%\"}"
DESCRIPTION_LEN="${#DESCRIPTION}"
if [ "${DESCRIPTION_LEN}" -lt 60 ] || [ "${DESCRIPTION_LEN}" -gt 180 ]; then
  echo "description 长度 ${DESCRIPTION_LEN}，pana 要求 60–180（当前描述是英文，字节数即字符数）"
  exit 1
fi
TOPICS="$(awk '
  /^topics:/ { flag = 1; next }
  /^[^[:space:]]/ { flag = 0 }
  flag && /^[[:space:]]+-/ { n++ }
  END { print n + 0 }
' pubspec.yaml)"
if [ "${TOPICS}" -lt 1 ] || [ "${TOPICS}" -gt 5 ]; then
  echo "topics 数量 ${TOPICS}，pana 上限 5"
  exit 1
fi
if grep -q '^homepage:' pubspec.yaml; then
  echo 'pubspec 里不要写 homepage：pana 从境外抓它，指 atomgit 会判 unreachable'
  exit 1
fi

if [ -n "${PUB_HOSTED_URL:-}" ] && [ "${PUB_HOSTED_URL}" != "${PUB_PUBLISH_URL}" ]; then
  echo "   环境里 PUB_HOSTED_URL=${PUB_HOSTED_URL}（镜像，只读），publish 这几步会临时覆盖"
fi

# ---------- 工作区 ----------
if [ -n "$(git status --porcelain)" ]; then
  if [ "${DRY_RUN_ONLY}" -eq 1 ]; then
    echo '注意：工作区不干净，dry-run 照跑；真正发布前必须先提交。'
    git status --short | head -10
  else
    echo '工作区不干净，先提交或清理再发布（未跟踪文件同样会进包）：'
    git status --short
    exit 1
  fi
fi

# ---------- 代理（默认 7897，连不上就直连） ----------
if [ -n "${PUB_PROXY}" ]; then
  if curl -s -m 2 -o /dev/null "${PUB_PROXY}" 2>/dev/null; then
    export HTTP_PROXY="${PUB_PROXY}"
    export HTTPS_PROXY="${PUB_PROXY}"
    export ALL_PROXY="${PUB_SOCKS_PROXY}"
    export NO_PROXY="${NO_PROXY:-localhost,127.0.0.1}"
    echo "== 走代理 ${PUB_PROXY}（socks ${PUB_SOCKS_PROXY}）=="
  else
    echo "== ${PUB_PROXY} 连不上，直接直连 =="
  fi
fi

# ---------- 检查 ----------
echo '== analyze =='
"${FLUTTER_BIN}" analyze

echo '== test（包） =='
"${FLUTTER_BIN}" test

# example 不进发布包，但它是最小可运行示例，坏了同样是仓库质量问题。
echo '== analyze / test（example） =='
(
  cd example
  "${FLUTTER_BIN}" analyze
  "${FLUTTER_BIN}" test
)

# ---------- 归档自检 ----------
echo '== dry run =='
ARCHIVE_LOG="$(mktemp -t device_layout_harmony_publish)"
trap 'rm -f "${ARCHIVE_LOG}"' EXIT
if ! PUB_HOSTED_URL="${PUB_PUBLISH_URL}" "${FLUTTER_BIN}" pub publish --dry-run > "${ARCHIVE_LOG}" 2>&1; then
  cat "${ARCHIVE_LOG}"
  echo
  echo 'dry-run 没通过：上面的问题先处理掉再发（工作区有未提交改动也会被算成 warning）。'
  exit 1
fi
tail -3 "${ARCHIVE_LOG}"

# 只扫归档清单那一段：dry-run 的其余输出里有依赖列表与提示文本（例如
# 「overridden in ./pubspec_overrides.yaml」），整份 grep 会误报。
ARCHIVE_LIST="$(mktemp -t device_layout_harmony_archive)"
trap 'rm -f "${ARCHIVE_LOG}" "${ARCHIVE_LIST}"' EXIT
awk '/^Publishing .* to https?:/{flag=1} /^Total compressed archive size/{flag=0} flag' \
  "${ARCHIVE_LOG}" > "${ARCHIVE_LIST}"

# 插件的本体是 ArkTS 侧，漏了它包能发出去但装上没反应。
if ! grep -q 'DeviceLayoutHarmonyPlugin\.ets' "${ARCHIVE_LIST}"; then
  echo '发布包里没有 ohos/ 下的 ArkTS 插件实现：先检查 .pubignore 有没有把 ohos/ 排掉'
  exit 1
fi
if ! grep -q 'oh-package\.json5' "${ARCHIVE_LIST}"; then
  echo '发布包里没有 ohos/oh-package.json5：插件骨架不完整'
  exit 1
fi

# 本机配置、构建产物、示例与内部脚本都不该进包。
FORBIDDEN=(
  '\.sign'
  'sign-config'
  'local\.properties'
  'oh_modules'
  'node_modules'
  'flutter_assets'
  'oh-package-lock\.json5'
  'BuildProfile\.ets'
  'pubspec\.lock'
  'pubspec_overrides'
  '\.dart_tool'
  '\.har'
  'libs/'
  'example/'
  'tool/'
  'doc/'
  'publish\.sh'
)
LEAKED=0
for pattern in "${FORBIDDEN[@]}"; do
  if grep -qE "${pattern}" "${ARCHIVE_LIST}"; then
    echo "发布包里出现了本机文件 / 不该发布的目录：${pattern}"
    grep -E "${pattern}" "${ARCHIVE_LIST}" | head -3
    LEAKED=1
  fi
done
if [ "${LEAKED}" -ne 0 ]; then
  echo
  echo '先把它们补进 .pubignore 再发（.pubignore 存在时 pub 不读 .gitignore）。'
  exit 1
fi
echo '== 归档里含 ohos/ 插件实现，且没有本机配置、构建产物与示例 =='

if [ "${DRY_RUN_ONLY}" -eq 1 ]; then
  echo '只做了检查，没有发布'
  exit 0
fi

# ---------- 发布 ----------
if [ -z "${CREDENTIALS}" ]; then
  echo '还没登录 pub.dev（没找到 pub-credentials.json）。先执行：'
  echo "  PUB_HOSTED_URL=${PUB_PUBLISH_URL} ${FLUTTER_BIN} pub login"
  exit 1
fi
echo "== 凭据 ${CREDENTIALS} =="

echo
echo "即将发布 ${VERSION} 到 ${PUB_PUBLISH_URL}（Ctrl-C 取消）"
sleep 3
PUB_HOSTED_URL="${PUB_PUBLISH_URL}" "${FLUTTER_BIN}" pub publish --force

echo
echo "发布完成。打 tag（纯版本号，不加平台后缀）："
echo "  git tag -a ${VERSION} -m 'device_layout_harmony ${VERSION}'"
echo "  git push origin ${VERSION}    # atomgit 公开仓"
echo "  git push github ${VERSION}    # GitHub 镜像（pubspec.repository 指向它）"
echo
echo '发完记得回 device_layout 仓库：示例已按 device_layout_harmony: ^0.1.0 引用，'
echo '本地那份 example/pubspec_overrides.yaml 可以删掉了。'
