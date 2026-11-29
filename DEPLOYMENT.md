# 배포 가이드

게이트웨이를 배포하는 절차입니다. 랜딩 사이트, nginx 설정, 웹 클라이언트(`/play/`)
배포는 `karnas-website` 저장소의 `DEPLOYMENT.md` 를 보십시오.

## 목차

1. [배치 구조](#배치-구조)
2. [사전 요구사항](#사전-요구사항)
3. [환경 변수](#환경-변수)
4. [배포](#배포)
5. [nginx](#nginx)
6. [배포 확인](#배포-확인)
7. [로그와 모니터링](#로그와-모니터링)
8. [문제 해결](#문제-해결)
9. [보안](#보안)

## 배치 구조

```
브라우저 ─┬→ nginx ─┬→ /            정적 랜딩 (karnas-website)
          │         ├→ /ws          게이트웨이 :3000 → MUD :4000
          │         └→ /admin       게이트웨이 :3000 → MUD :4001
          │
Godot ────┴→ nginx → /ws → 게이트웨이 → MUD 서버
```

게이트웨이는 WebSocket 두 채널만 맡습니다. 정적 자산은 nginx 가 서빙합니다.

게이트웨이 포트를 외부에 노출하지 않습니다.

MUD 서버는 이 저장소가 배포하지 않습니다. 어드민 포트(4001)는 루프백에만
바인드하고 게이트웨이만 닿게 합니다.

## 사전 요구사항

- Node.js 20.x LTS 이상
- nginx (설정은 `karnas-website` 저장소)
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

nginx 설정은 `karnas-website` 저장소의 `nginx.conf` 입니다. 게이트웨이가
요구하는 조건은 다음과 같습니다.

- `/ws` 와 `/admin` 을 `127.0.0.1:3000` 으로 프록시한다.
- `proxy_http_version 1.1` 과 `Upgrade`, `Connection` 헤더를 넘긴다. 없으면 101 로
  올라가지 않는다.
- `proxy_read_timeout` 을 `CONNECTION_TIMEOUT` 보다 길게 잡는다.

그 밖의 경로는 게이트웨이가 404 로 거부합니다.

## 배포 확인

```bash
# 게이트웨이 직접 (welcome 이 오면 MUD 서버까지 이어졌다)
npx wscat -c ws://localhost:3000/ws

# nginx 경유
npx wscat -c wss://<도메인>/ws
```

## 로그와 모니터링

```bash
tail -f logs/combined.log
tail -f logs/error.log
```

비밀번호는 어느 경로에서도 기록하지 않습니다.

연결 수는 게이트웨이 로그로 확인합니다. 상한의 90% 를 넘으면 경고를 남깁니다.

## 문제 해결

### 게이트웨이가 MUD 서버에 붙지 못한다

MUD 서버가 4000 과 4001 에서 듣고 있는지 확인합니다. 서버는 컨테이너로 돌고 두
포트를 `127.0.0.1` 에 발행하므로, 게이트웨이가 같은 호스트에 있어야 닿습니다.

### WebSocket 이 101 로 올라가지 않는다

nginx 의 `/ws` 와 `/admin` 위치에 `Upgrade`, `Connection` 헤더가 있어야 합니다.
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
4. 프로덕션에서는 nginx 에서 TLS 를 종단합니다. 클라이언트는 `wss://` 로 붙습니다.
5. 게이트웨이는 데이터베이스에 접근하지 않습니다. 이 성질을 유지합니다. 어드민
   기능은 MUD 서버의 어드민 채널에 있습니다.
6. 로그 로테이션을 설정합니다.

## 추가 자료

- [프로젝트 README](./README.md)
- 사이트와 nginx: `karnas-website` 저장소
- 프로토콜 계약: 서버 저장소 `docs/protocol/`
