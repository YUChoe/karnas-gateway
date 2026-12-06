#!/usr/bin/env bash
#
# 운영 반영 묶음을 만든다. 운영 서버는 저장소를 git fetch 할 수 없으므로 빌드한
# 산출물을 묶어 올린다.
#
# 묶음(build/karnas-gateway-<커밋 7자>.tar.gz)의 최상위 폴더 karnas-gateway/ 에는
# package.json, package-lock.json, dist/server/(CommonJS 표식 포함), 운영 의존성만
# 담은 node_modules/(npm ci --omit=dev, 네이티브 모듈 없음), ws-check.cjs, VERSION,
# 빈 logs/ 가 들어간다. 운영에서는 이 폴더를 node:22-bookworm-slim 컨테이너에
# 그대로 올려 실행한다(DEPLOYMENT.md "배포").
#
# 사용법(작업 트리가 깨끗해야 한다):
#   bash scripts/pack-release.sh

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_DIR"

if [ -n "$(git status --porcelain)" ]; then
  echo "작업 트리에 커밋하지 않은 변경이 있습니다" >&2
  exit 1
fi

commit="$(git rev-parse HEAD)"
short="${commit:0:7}"

npm ci --no-audit --no-fund
npm run build:server

stage="$REPO_DIR/build/release"
rm -rf "$stage"
mkdir -p "$stage/karnas-gateway/logs"
cp package.json package-lock.json "$stage/karnas-gateway/"
cp -r dist "$stage/karnas-gateway/"
cp scripts/ws-check.cjs "$stage/karnas-gateway/"

(cd "$stage/karnas-gateway" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund)

if find "$stage/karnas-gateway/node_modules" -name '*.node' | grep -q .; then
  echo "네이티브 모듈이 들어 있습니다. 운영 컨테이너(Linux)와 맞지 않을 수 있습니다" >&2
  exit 1
fi

printf 'commit=%s\nbuilt_at=%s\nnode=%s\n' \
  "$commit" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(node -v)" \
  > "$stage/karnas-gateway/VERSION"

out="$REPO_DIR/build/karnas-gateway-$short.tar.gz"
tar --owner=0 --group=0 -czf "$out" -C "$stage" karnas-gateway
rm -rf "$stage"

echo "묶음: $out"
sha256sum "$out"
