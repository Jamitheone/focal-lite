// node test.js : the web timer's logic. Prints "focal-web tests ok".
const F = require('./focal.js'); let fails = 0; const ok = (c, m) => { if (!c) { fails++; console.log('FAIL ' + m); } };
const cfg = F.clampCfg({}); const T0 = new Date(2026, 11, 1, 10, 0, 0).getTime(); const min = 60000;
let s = F.fresh(T0); F.start(s, T0);
let v = F.view(s, cfg, T0 + 49 * min); ok(v.phase === 'work' && Math.round(v.left) === 60 && v.level === 0, '49 min in: 1 min left, no blur');
ok(F.tick(s, cfg, T0 + 49 * min).length === 0, 'no event before the block ends');
ok(F.tick(s, cfg, T0 + 50 * min + 1000).join() === 'blockDone', 'block end fires once');
ok(F.tick(s, cfg, T0 + 50 * min + 2000).length === 0, 'and only once');
v = F.view(s, cfg, T0 + 53 * min); ok(v.phase === 'over' && v.stage === 2 && v.reason.includes('3 min past your 50 min block'), 'stage 2 at 3 min over: ' + v.reason);
v = F.view(s, cfg, T0 + 61 * min); ok(v.stage === 5 && v.level === 5, 'full blur at 10 min over');
ok(F.grant(s, cfg, 'short', T0 + 61 * min) !== '', 'short reason refused');
s.cardSince = T0 + 61 * min - 5000; ok(/Wait \d+ more seconds/.test(F.grant(s, cfg, 'client call starts in five minutes', T0 + 61 * min)), 'cooldown holds');
ok(F.grant(s, cfg, 'client call starts in five minutes', T0 + 62 * min) === '' && s.log.length === 1, 'override works and is logged');
v = F.view(s, cfg, T0 + 70 * min); ok(v.granted && v.level === 0 && v.phase === 'work', 'grant clears the blur');
ok(F.grant(s, cfg, 'another long enough reason', T0 + 70 * min) === 'Nothing to override right now.' && s.grants === 1, 'no override while one runs');
v = F.view(s, cfg, T0 + 79 * min); ok(v.phase === 'over' && v.stage === 1, 'after the grant the blur ramps again from the start, stage ' + v.stage);
F.tick(s, cfg, T0 + 79 * min); ok(F.grant(s, cfg, 'second long enough reason here', T0 + 80 * min) === '', 'second override');
F.tick(s, cfg, T0 + 97 * min); ok(F.grant(s, cfg, 'third long enough reason here', T0 + 98 * min) === 'Daily override limit reached (2).', 'daily cap');
F.takeBreak(s, T0 + 98 * min); ok(s.phase === 'break' && Math.round(s.focusSec / 60) === 98, 'break starts, focus time banked');
ok(Math.round(F.view(s, cfg, T0 + 100 * min).breakLeft) === 180, 'break countdown');
ok(F.tick(s, cfg, T0 + 103 * min + 1000).join() === 'breakDone' && s.phase === 'idle' && s.breaks === 1, 'break completes');
// time away with the tab hidden counts toward the break
let h = F.fresh(T0); F.start(h, T0); F.takeBreak(h, T0 + 60 * min, T0 + 56 * min);
ok(F.tick(h, cfg, T0 + 61 * min + 1000).join() === 'breakDone' && Math.round(h.focusSec / 60) === 56, 'hidden time counts as break time');
// auto next block
let a = F.fresh(T0); const ac = F.clampCfg({ autoNext: true }); F.start(a, T0); F.takeBreak(a, T0 + 50 * min); F.tick(a, ac, T0 + 56 * min);
ok(a.phase === 'work' && a.start === T0 + 56 * min, 'auto next block starts after the break');
// new day resets counters, not the running block
let d = F.fresh(T0); d.grants = 2; d.breaks = 4; d.focusSec = 9000; F.start(d, T0); F.tick(d, cfg, T0 + 24 * 60 * min);
ok(d.grants === 0 && d.breaks === 0 && d.focusSec === 0 && d.phase === 'work', 'new day resets the counters');
// settings are clamped, garbage falls back
const c2 = F.clampCfg({ workMin: 'abc', breakMin: 999, stageMin: 0, maxGrants: -3 });
ok(c2.workMin === 50 && c2.breakMin === 60 && c2.stageMin === 0.5 && c2.maxGrants === 0, 'settings clamp');
ok(F.clock(0) === '0:00' && F.clock(299.2) === '5:00' && F.clock(61) === '1:01', 'clock');
let st = F.fresh(T0); F.start(st, T0); F.stop(st, T0 + 20 * min); ok(st.phase === 'idle' && Math.round(st.focusSec) === 1200, 'stop banks the focus time');
console.log(fails ? 'focal-web FAILED ' + fails : 'focal-web tests ok'); process.exit(fails ? 1 : 0);
