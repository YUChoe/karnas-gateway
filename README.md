# Karnas Chronicles: Divided Dominion — 게이트웨이

MUD 서버(`Echoes-of-the-Fallen-Age`)와 게임 클라이언트 사이의 WebSocket
게이트웨이입니다.

Godot 클라이언트는 별도 저장소입니다. `KarnasChronicles-DividedDominio-client`
입니다. 두 저장소는 서버 저장소의 `docs/protocol/` 을 공통 기준으로 삼습니다.

랜딩 사이트와 사이트 전체의 nginx 설정은 `karnas-website` 저장소로
분리했습니다. 이 저장소의 커밋 `8becafa` 시점 내용입니다.

## 구성 요소

| 구성 요소 | 위치 | 역할 |
|---|---|---|
| 게이트웨이 | [src/server/](./src/server/) | WebSocket ↔ TCP 중계. 두 채널을 경로로 가른다 |

게이트웨이는 상태를 갖지 않습니다. 데이터베이스에 접근하지 않고 메시지 내용을
해석하지 않습니다. 인증은 MUD 서버가 합니다.

### 채널

| 경로 | 상위 포트 | 용도 |
|---|---|---|
| `/ws` | TCP 4000 | 게임 채널 |
| `/admin` | TCP 4001 | 어드민 채널. 인증은 서버가 판정한다 |

그 밖의 경로로 오는 업그레이드 요청은 404 로 거부합니다. 잘못된 포트에 붙었을
때 조용히 실패하지 않게 하려는 것입니다.

### 프로토콜

개행으로 구분되는 JSON 라인입니다. 게이트웨이는 봉투를 씌우지 않고 서버가 보낸
라인을 그대로 WebSocket 프레임으로 전달합니다. 자신의 제어 메시지에만
`gateway_` 접두어를 씁니다.

라인 길이 상한은 256KB 입니다. TCP 청크 경계는 라인 경계와 무관하므로 개행을
찾은 뒤에만 UTF-8 로 디코딩합니다. 멀티바이트 문자가 청크 경계에서 갈라져도
손상되지 않습니다.

계약 문서는 서버 저장소의 `docs/protocol/` 입니다.

## 요구 사항

- Node.js 20.x LTS 이상
- MUD 서버가 TCP 4000(게임), 4001(어드민)에서 실행 중

## 설치와 실행

```bash
npm install

# 게이트웨이 (감시 모드)
npm run dev:server
```

WebSocket 업그레이드가 아닌 HTTP 요청은 모두 404 입니다.

## 환경 변수

| 변수 | 기본값 | 용도 |
|---|---|---|
| `WS_PORT` | `3000` | 게이트웨이 포트 |
| `TELNET_HOST` | `localhost` | MUD 서버 주소 |
| `TELNET_PORT` | `4000` | 게임 채널 포트 |
| `ADMIN_PORT` | `4001` | 어드민 채널 포트 |
| `MAX_CONNECTIONS` | `200` | 최대 동시 연결 |
| `CONNECTION_TIMEOUT` | `300000` | 프레임이 오가지 않은 연결을 닫는 기준 (밀리초) |
| `LOG_LEVEL` | `info` | `error`, `warn`, `info`, `debug` |

`.env.example` 을 `.env` 로 복사해 씁니다.

## 빌드와 배포

```bash
npm run build:server     # dist/server 에 CommonJS 산출
node dist/server/server/start.js
```

배포 절차는 [DEPLOYMENT.md](./DEPLOYMENT.md) 에 있습니다.
nginx 설정은 `karnas-website` 저장소가 가집니다. 게이트웨이는 WebSocket 만
맡습니다.

## 테스트

```bash
npm test              # 게이트웨이 단위·속성 테스트
npm run test:e2e      # 게이트웨이 전체 사슬
npm run test:load     # 동시 연결 특성
npm run type-check    # 타입 검사 (테스트 포함)
```

## 프로젝트 구조

```
├── src/
│   ├── server/
│   │   ├── start.ts            엔트리. 환경변수를 읽어 배선한다
│   │   ├── gateway.ts          채널 라우팅과 중계
│   │   ├── telnet-client.ts    상위 TCP 연결
│   │   ├── line-framer.ts      개행 경계 복원
│   │   ├── connection-pool.ts  연결 풀과 유휴 정리
│   │   ├── logger.ts           winston 설정
│   │   └── __tests__/          게이트웨이 테스트
│   ├── shared/types.ts         게이트웨이 제어 메시지 타입
│   └── __tests__/              e2e·부하 테스트
└── scripts/                    빌드 후처리
```

## 문제 해결

### 게이트웨이가 상위 서버에 붙지 못한다

MUD 서버가 4000 과 4001 에서 듣고 있는지 확인합니다. 어드민 포트는 기본이
루프백 바인드이므로 컨테이너에서 붙을 때는 호스트 주소를 맞춰야 합니다.

### 클라이언트가 붙자마자 끊긴다

`welcome` 의 `channel` 이 기대와 다르면 클라이언트가 스스로 끊습니다. `/ws` 로
붙어야 게임 채널입니다. 경로 없이 붙으면 404 입니다.

### 연결이 1009 로 끊긴다

라인 길이 상한(256KB)을 넘었습니다. 어드민 채널의 큰 응답에서 나올 수 있으며,
클라이언트의 WebSocket 수신 버퍼도 같은 크기로 맞춰야 합니다.

### 로그

```bash
tail -f logs/combined.log
tail -f logs/error.log
```

비밀번호는 어느 경로에서도 기록하지 않습니다.

## 기술 스택

- Node.js, TypeScript, `ws`
- Vitest, fast-check (속성 기반 테스트)
- winston

## 기획 문서

게이트웨이 spec(요구사항, 설계, 작업 목록)은 기획 위키 저장소에 있습니다.

- 위키: https://github.com/YUChoe/karnas-codex (비공개)
- 게이트웨이 spec: `pages/spec/gateway/<spec 이름>/`

## 라이선스

MIT
