// 게이트웨이 확인: /ws 가 게임 서버 welcome 을 중계하는지, /admin 이 거부되는지 본다.
// 사용: node scripts/ws-check.cjs [ws://127.0.0.1:3000]
// 반영 묶음에서는 최상위에 놓이므로 `node ws-check.cjs` 로 부른다. node_modules/ws 를 쓴다.
'use strict';
const WebSocket = require('ws');

const base = process.argv[2] || 'ws://127.0.0.1:3000';

function firstWelcome(path) {
  return new Promise((resolve) => {
    const ws = new WebSocket(base + path);
    const frames = [];
    const timer = setTimeout(() => {
      ws.terminate();
      resolve({ ok: false, frames, error: 'timeout' });
    }, 5000);
    ws.on('message', (data) => {
      const text = data.toString();
      frames.push(text.slice(0, 160));
      if (text.includes('"welcome"')) {
        clearTimeout(timer);
        ws.close();
        resolve({ ok: true, frames });
      }
    });
    ws.on('error', (error) => {
      clearTimeout(timer);
      resolve({ ok: false, frames, error: error.message });
    });
  });
}

(async () => {
  const game = await firstWelcome('/ws');
  const welcome = game.frames.find((f) => f.includes('"welcome"')) || '';
  const gameOk = game.ok && welcome.includes('"channel":"game"');
  console.log(`/ws    ${gameOk ? 'OK  ' : 'FAIL'} ${game.error || ''} ${game.frames.join(' | ')}`);

  const admin = await firstWelcome('/admin');
  const adminOk = !admin.ok && /404/.test(admin.error || '');
  console.log(`/admin ${adminOk ? 'OK  ' : 'FAIL'} (기대: 404 거부) ${admin.error || admin.frames.join(' | ')}`);

  process.exit(gameOk && adminOk ? 0 : 1);
})();
