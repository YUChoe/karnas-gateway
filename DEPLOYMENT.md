# 배포 가이드

게이트웨이와 랜딩 사이트를 배포하는 절차입니다. Godot 클라이언트는 실행 파일로
내려주며 마지막 절에서 다룹니다.

## 목차

1. [배치 구조](#배치-구조)
2. [사전 요구사항](#사전-요구사항)
3. [환경 변수](#환경-변수)
4. [배포](#배포)
5. [nginx](#nginx)
6. [클라이언트 배포](#클라이언트-배포)
7. [웹 클라이언트](#웹-클라이언트)
8. [배포 확인](#배포-확인)
9. [로그와 모니터링](#로그와-모니터링)
10. [문제 해결](#문제-해결)
11. [보안](#보안)

## 배치 구조

```
브라우저 ─┬→ nginx :80 ─┬→ /            정적 랜딩
          │             ├→ /ws          게이트웨이 :3000 → MUD :4000
          │             └→ /admin       게이트웨이 :3000 → MUD :4001
          │
Godot ────┴→ nginx :80 → /ws → 게이트웨이 → MUD 서버
```

정적 자산은 nginx 가 서빙합니다. 게이트웨이는 WebSocket 두 채널만 맡습니다.
랜딩에는 계정 생성이 없고 계정 생성은 Godot 클라이언트가 게임 채널의
`register` 로 직접 합니다.

게이트웨이 포트를 외부에 노출하지 않습니다.

MUD 서버는 이 저장소가 배포하지 않습니다. 어드민 포트(4001)는 루프백에만
바인드하고 게이트웨이만 닿게 합니다.

## 사전 요구사항

- Node.js 20.x LTS 이상
- nginx
- MUD 서버가 TCP 4000, 4001 에서 실행 중

게이트웨이는 컨테이너로 돌리지 않습니다. 런타임 의존성이 `ws` 와 `winston`
둘뿐이고 네이티브 모듈이 없어 호스트의 Node 에서 그대로 돕니다. MUD 서버만
컨테이너입니다. 프로덕션(Oracle Linux 7)의 파이썬이 3.9 라 그쪽은 맨몸으로
올릴 수 없습니다.

## 환경 변수

`.env.example` 을 복사해 `.env` 를 만듭니다.

```bash
cp .env.example .env
```

| 변수 | 기본값 | 비고 |
|---|---|---|
| `NODE_ENV` | `production` | |
| `WS_PORT` | `3000` | 게이트웨이 포트 |
| `TELNET_HOST` | `localhost` | MUD 서버가 같은 호스트에 있다 |
| `TELNET_PORT` | `4000` | 게임 채널 |
| `ADMIN_PORT` | `4001` | 어드민 채널 |
| `MAX_CONNECTIONS` | `200` | 초과 시 1008 로 거절 |
| `CONNECTION_TIMEOUT` | `300000` | 프레임이 오가지 않은 연결을 닫는 기준. 클라이언트가 60초마다 ping 을 보내므로 그보다 넉넉해야 한다 |
| `LANDING_SERVE_STATIC` | `0` | 프로덕션은 `0`. nginx 가 서빙한다 |
| `LANDING_STATIC_ROOT` | 이미지에서 `/app/public` | 정적 서빙을 켤 때만 쓴다 |
| `LOG_LEVEL` | `info` | |

`.env` 는 커밋하지 않습니다.

## 배포

```bash
npm ci
npm run build:server
node dist/server/server/start.js
```

산출물은 CommonJS 입니다. 저장소의 `package.json` 은 `"type": "module"` 이지만
빌드가 `dist/server/package.json` 에 `{"type": "commonjs"}` 표식을 넣습니다.
Node 는 파일에서 가장 가까운 `package.json` 으로 모듈 종류를 판정하므로 그
선언이 이깁니다. `dist/server` 를 통째로 옮길 때 그 파일을 빠뜨리면 안 됩니다.

프로세스 관리는 systemd 를 씁니다. 로그는 `logs/` 에 쌓입니다.

```ini
[Unit]
Description=Karnas gateway
After=network.target

[Service]
Type=simple
User=opc
WorkingDirectory=/home/opc/karnas-gateway
Environment=NODE_ENV=production
Environment=TELNET_HOST=localhost
Environment=TELNET_PORT=4000
Environment=ADMIN_PORT=4001
ExecStart=/usr/bin/node dist/server/server/start.js
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

게이트웨이 포트를 방화벽에서 막습니다. `listen` 이 호스트를 지정하지 않아
`0.0.0.0:3000` 에 붙으므로, 막지 않으면 nginx 를 우회해 직접 접속할 수 있습니다.

## nginx

`nginx.conf` 를 서버에 반영합니다. 정적 랜딩과 두 WebSocket 경로, 웹
클라이언트를 함께 다룹니다.

```bash
sudo cp nginx.conf /etc/nginx/conf.d/karnas.conf
sudo mkdir -p /var/www/mud
sudo cp -r src/server/public/* /var/www/mud/
sudo nginx -t && sudo systemctl reload nginx
```

`root` 와 `server_name`, 인증서 경로는 배포 환경에 맞게 고칩니다. 상위는
`127.0.0.1:3000` 입니다.

SELinux 가 enforcing 이면 nginx 가 상위로 나갈 수 있어야 합니다.

```bash
setsebool -P httpd_can_network_connect 1
```

## 클라이언트 배포

Godot 클라이언트는 별도 저장소에 있습니다. `KarnasChronicles-DividedDominio-client` 입니다. 빌드 절차와
내보내기 템플릿 설치는 그쪽 README 를 보십시오.

데스크톱 빌드는 디스코드에서 나눕니다. 파일을 이 사이트에 올리지 않으므로 nginx
에 배포용 경로가 없습니다. 랜딩의 다운로드 절은 초대 링크로 안내합니다.

초대 링크는 `src/server/public/app.js` 의 `DISCORD_INVITE` 와 `index.html` 의
다운로드 절 두 곳에 있습니다. 링크가 바뀌면 두 곳을 함께 고칩니다. HTML 쪽은
JS 가 막힌 환경에서 보이는 자리입니다.

## 웹 클라이언트

Godot 저장소에서 `bash scripts/godot-build.sh --web` 이 낸 `build/web/` 을 이
서버에 복사합니다.

```bash
sudo mkdir -p /var/www/mud/play
sudo cp <Godot 저장소>/build/web/* /var/www/mud/play/
```

`https://<도메인>/play/` 로 열립니다.

Godot 4.2 의 웹 빌드는 `SharedArrayBuffer` 를 씁니다. 브라우저는 교차 출처
격리된 문서에서만 그것을 허용하므로 두 헤더가 없으면 로더에서 멈춥니다.
`nginx.conf` 의 `/play/` 위치가 그것을 붙입니다.

```
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
```

`/play/` 위치에는 `^~` 를 붙이십시오. 그것이 없으면 위쪽 정적 자산 정규식
(`~* \.(css|js|...)$`)이 `/play/index.worker.js` 를 먼저 잡고, 그 응답에는 격리
헤더가 붙지 않습니다. 워커 스크립트는 자기 응답에 COEP 가 있어야 로드되므로
Firefox 가 `NS_ERROR_BLOCKED_BY_POLICY` 로 막고 화면이 로딩에서 멈춥니다. 문서와
`index.js` 는 헤더 없이도 받아지므로 네트워크 탭에서 워커만 붉게 뜹니다. nginx 는
접두사 위치에 `^~` 가 있을 때만 정규식 검사를 건너뜁니다.

`wasm` 형식도 함께 확인하십시오. nginx 의 `mime.types` 에 그 항목이 들어간 것은
1.21.4 부터입니다. 그 이전 버전은 `application/octet-stream` 으로 내보내고,
브라우저의 `instantiateStreaming` 이 거부합니다. 이 저장소의 `nginx.conf` 는
정규식 위치에서 `default_type` 으로 지정합니다.

```bash
for f in / index.js index.worker.js index.wasm; do
  echo "--- $f"
  curl -sI "https://<도메인>/play/$f" | grep -iE "^HTTP|content-type|cross-origin"
done
```

넷 모두에 `Cross-Origin-Embedder-Policy: require-corp` 가 나와야 합니다. 브라우저
캐시를 의심하기 전에 이것으로 서버 쪽을 갈라내십시오.

wasm 이 35MB 입니다. gzip 을 켜면 전송량이 크게 줍니다. `gzip_types` 에
`application/wasm` 을 넣어 두었습니다.

클라이언트가 붙는 주소는 Godot 저장소의 접속 프로파일이 정합니다. 상용은
`wss://mud.noizze.net/ws` 입니다.

## 배포 확인

```bash
# 정적 랜딩
curl -sI http://localhost/ | head -1

# 게임 채널 (welcome 이 오면 사슬이 이어졌다)
npx wscat -c ws://localhost/ws
```

## 로그와 모니터링

```bash
tail -f logs/combined.log
tail -f logs/error.log
```

비밀번호는 어느 경로에서도 기록하지 않습니다. 회원가입 실패는 어느 규칙을
어겼는지만 남습니다.

연결 수는 게이트웨이 로그로 확인합니다. 상한의 90% 를 넘으면 경고를 남깁니다.

## 문제 해결

### 게이트웨이가 MUD 서버에 붙지 못한다

MUD 서버가 4000 과 4001 에서 듣고 있는지 확인합니다. 서버는 컨테이너로 돌고 두
포트를 `127.0.0.1` 에 발행하므로, 게이트웨이가 같은 호스트에 있어야 닿습니다.

### 정적 파일이 404 다

nginx 웹 루트에 `index.html` 이 있는지 확인합니다. `src/server/public` 을
복사해야 합니다. 없는 파일은 404 로 둡니다. 단일 페이지이므로 `index.html` 로
되돌리지 않습니다.

### WebSocket 이 101 로 올라가지 않는다

`/ws` 와 `/admin` 위치에 `Upgrade`, `Connection` 헤더가 있어야 합니다.
그 밖의 경로는 게이트웨이가 404 로 거부합니다.

### 연결이 1009 로 끊긴다

라인 길이 상한(256KB)을 넘었습니다. 어드민 채널의 큰 응답에서 나올 수 있으며
클라이언트의 수신 버퍼도 같은 크기여야 합니다.

### 포트 충돌

```bash
ss -lntp | grep -E ':(80|443|3000)'
```

## 보안

1. `.env` 를 커밋하지 않습니다.
2. 게이트웨이 포트를 외부에 노출하지 않습니다. `listen` 이 호스트를 지정하지
   않아 `0.0.0.0:3000` 에 붙으므로 방화벽에서 막습니다.
3. MUD 서버의 어드민 포트(4001)를 외부에 노출하지 않습니다. 세계 데이터를 직접
   고치는 경로가 그 포트에 있습니다.
4. 프로덕션에서는 TLS 를 종단합니다. 클라이언트는 `wss://` 로 붙습니다.
5. 게이트웨이는 데이터베이스에 접근하지 않습니다. 이 성질을 유지합니다. 어드민
   기능은 MUD 서버의 어드민 채널에 있습니다.
6. 로그 로테이션을 설정합니다.

## 추가 자료

- [프로젝트 README](./README.md)
- 프로토콜 계약: 서버 저장소 `docs/protocol/`
