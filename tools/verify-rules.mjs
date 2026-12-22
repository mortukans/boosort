#!/usr/bin/env node
// Runs the reference rules (package/03_PLAYABLE_PROTOTYPE/src/engine.js) against package/04_LEVELS/test-vectors.json
// and checks every value that app/GameTests/BooEngineTests.swift asserts, so a Swift failure can only mean the port is wrong.
//
//   node tools/verify-rules.mjs            check only
//   node tools/verify-rules.mjs --write    also rewrite app/GameTests/board-vectors.json and hint-vectors.json
//
// Exit code 0 when everything matches.
import { createRequire } from 'node:module';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);
const E = require(join(root, 'package/03_PLAYABLE_PROTOTYPE/src/engine.js'));
const read = p => JSON.parse(readFileSync(join(root, p), 'utf8'));
const vectors = read('package/04_LEVELS/test-vectors.json');
const levels = read('package/04_LEVELS/levels.json').levels;
const solutions = read('package/04_LEVELS/solutions.json');
const write = process.argv.includes('--write');

let failures = 0, checks = 0;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
function check(ok, what) { checks++; if (!ok) { failures++; console.log('FAIL', what); } }

// The test bundle must carry the same files as the package.
check(readFileSync(join(root, 'app/GameTests/test-vectors.json'), 'utf8') === readFileSync(join(root, 'package/04_LEVELS/test-vectors.json'), 'utf8'), 'app/GameTests/test-vectors.json equals package copy');
check(readFileSync(join(root, 'app/Resources/levels.json'), 'utf8') === readFileSync(join(root, 'package/04_LEVELS/levels.json'), 'utf8'), 'app/Resources/levels.json equals package copy');

// 1. Sixty moves with events.
check(vectors.cases.length === 60, '60 move cases');
for (const c of vectors.cases) {
  const before = JSON.stringify(c.state);
  const r = E.apply(c.state, c.move);
  check((r !== null) === c.legal, `legal: ${c.name}`);
  if (r) {
    check(same(r.state, c.expected), `state: ${c.name}`);
    check(same(r.events, c.events), `events: ${c.name}`);
  }
  // apply must never change its input
  check(JSON.stringify(c.state) === before, `input untouched: ${c.name}`);
}

// 2. Stuck and stars.
for (const s of vectors.stuck) check(E.isStuck(s.state) === s.stuck, `stuck ${JSON.stringify(s.state.jars.map(j => j.g))}`);
for (const s of vectors.stars) check(E.stars(s.moves, s.best) === s.stars, `stars ${s.moves}/${s.best}`);
// Star edges the Swift test also asserts.
const starEdges = [[1, 1, 3], [3, 1, 3], [4, 1, 2], [5, 1, 1],[20, 20, 3], [24, 20, 3], [25, 20, 2], [34, 20, 2], [35, 20, 1]];
for (const [m, b, s] of starEdges) check(E.stars(m, b) === s, `star edge ${m}/${b} -> ${s} (engine says ${E.stars(m, b)})`);

// 3. Random numbers.
{ const r = E.rng(1); for (const v of vectors.rng) check(r() === v, `rng ${v}`); }
// Raw 32-bit values for SeededRandomTests: (value * 2^32) for seed 1.
{ const r = E.rng(1); const raw = Array.from({ length: 5 }, () => r() * 4294967296); check(raw.every(Number.isInteger), 'rng values are k / 2^32'); }
// The values app/GameKitLite/Tests/SeededRandomTests.swift asserts.
{
  const raw = (seed, n = 5) => { const r = E.rng(seed); return Array.from({ length: n }, () => r() * 4294967296); };
  const want = { 0: [1144304738, 1416247, 958946056, 627933444, 2007157716], 1: [2693262067, 11749833, 2265367787, 4213581821, 4159151403],
    42: [2581720956, 1925393290, 3661312704, 2876485805, 750819978], 20261222: [2465602942, 3081242462, 3942356852, 4249080180, 3045456662],
    4294967295: [3850105811, 813802916, 3073704848, 4054706436, 3630262831] };
  for (const seed of Object.keys(want)) check(same(raw(+seed), want[seed]), `SeededRandomTests raw values seed ${seed}`);
  let r = E.rng(123), h = 0; for (let i = 0; i < 100000; i++) h = (Math.imul(h, 31) + r() * 4294967296) >>> 0;
  check(h === 1404964937, 'SeededRandomTests 100000 value hash');
  r = E.rng(42); check(same(Array.from({ length: 10 }, () => Math.floor(r() * 6)), [3, 2, 5, 4, 1, 3, 1, 3, 5, 2]), 'SeededRandomTests nextInt(6)');
  check(same(E.shuffle([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], E.rng(20261222)), [3, 1, 10, 2, 4, 5, 9, 8, 7, 6]), 'SeededRandomTests shuffle');
}
// Extra cases the Swift tests assert: hint helpers on a tiny dead board, weekdays.
{
  const j = g => ({ cap: 4, type: 'n', key: -1, g, done: false });
  const dead = { jars: [j([0, 1, 0, 1]), j([1, 0, 1, 0])], freed: [], moves: 0 };
  const open = { jars: [...dead.jars, j([])], freed: [], moves: 0 };
  const d = E.solve(dead); check(d.moves === null && d.dead, 'dead board is proven dead');
  check(!!E.solve(open, 12000, 2.2).moves, 'dead board plus a jar can be won');
  check(new Date(Date.UTC(2026, 11, 20)).getUTCDay() === 0 && new Date(Date.UTC(2026, 11, 26)).getUTCDay() === 6, 'weekdays');
  const lv = { jars: [{ g: [16, 21, 21] }, { g: [16, 5], t: 'lock', k: 2 }] };
  check(same(E.makeState(lv).jars.map(x => x.g), [[16, 5, 5], [16, 5]]), 'start state wakes tops but not locks');
}

// 4. Daily and endless boards from the vectors.
const parse = d => d.split('-').map(Number);
const strip = lv => lv.jars.map(j => { const o = { g: j.g }; if (j.cap) o.cap = j.cap; if (j.t) o.t = j.t; if (j.k !== undefined) o.k = j.k; return o; });
for (const d of vectors.daily) { const lv = E.dailyLevel(...parse(d.date)); check(lv && same(strip(lv), d.jars), `daily ${d.date}`); }
for (const d of vectors.endless) { const lv = E.endlessLevel(d.seed, d.n); check(lv && same(strip(lv), d.jars), `endless ${d.seed}/${d.n}`); }

// Extra boards: one daily per weekday (so the lock, shy and tall paths are covered) and endless boards 1 to 20, with best.
const extraDaily = [];
for (let day = 1; day <= 7; day++) { const lv = E.dailyLevel(2027, 3, day); check(!!lv, `daily 2027-03-0${day}`); extraDaily.push({ date: `2027-03-0${day}`, weekday: new Date(Date.UTC(2027, 2, day)).getUTCDay(), best: lv.best, jars: strip(lv) }); }
const extraEndless = [];
for (const seed of [7, 4242]) for (let n = 1; n <= 20; n++) { const lv = E.endlessLevel(seed, n); check(!!lv, `endless ${seed}/${n}`); extraEndless.push({ seed, n, best: lv.best, jars: strip(lv) }); }
const spec = n => E.endlessSpec(n);
const extraSpecs = Array.from({ length: 30 }, (_, i) => ({ n: i + 1, ...spec(i + 1) }));
const boardFile = { note: 'Made by tools/verify-rules.mjs from engine.js. Daily for 1 to 7 March 2027 (every weekday), endless boards 1 to 20 for seeds 7 and 4242, endless specs 1 to 30.', daily: extraDaily, endless: extraEndless, endlessSpecs: extraSpecs };
const boardPath = 'app/GameTests/board-vectors.json';
if (write) writeFileSync(join(root, boardPath), JSON.stringify(boardFile) + '\n');
else check(same(read(boardPath), boardFile), `${boardPath} is up to date (run with --write)`);

// 5. Twenty stored solutions win in exactly `best` moves, and so do all 300 in solutions.json.
check(vectors.solutions.length === 20, '20 stored solutions');
const replay = (lvl, moves) => { let s = E.makeState(lvl); for (const m of moves) { const r = E.apply(s, m); if (!r) return null; s = r.state; } return s; };
for (const sol of vectors.solutions) {
  const s = replay(levels[sol.level - 1], sol.moves);
  check(s && E.isWin(s) && s.moves === levels[sol.level - 1].best, `vector solution level ${sol.level}`);
  check(same(sol.moves, solutions[sol.level - 1]), `vector solution ${sol.level} equals solutions.json`);
}
check(levels.length === 300 && solutions.length === 300, '300 levels and 300 solutions');
levels.forEach((lvl, i) => { const s = replay(lvl, solutions[i]); check(s && E.isWin(s) && s.moves === lvl.best, `solutions.json level ${i + 1}`); });

// 6. A hint (solve with 30000 and 2.2, as the game does) exists from the start of every level.
const hints = [];
const t0 = Date.now();
for (const lvl of levels) {
  const r = E.solve(E.makeState(lvl), 30000, 2.2);
  check(!!r.moves, `hint for level ${lvl.id}`);
  hints.push({ level: lvl.id, first: r.moves ? r.moves[0] : null, length: r.moves ? r.moves.length : 0, nodes: r.nodes });
}
const hintMs = Date.now() - t0;
const hintFile = { note: 'Made by tools/verify-rules.mjs: engine.js solve(makeState(level), 30000, 2.2) for every level. The Swift solver must give the same first move, length and node count.', hints };
const hintPath = 'app/GameTests/hint-vectors.json';
if (write) writeFileSync(join(root, hintPath), JSON.stringify(hintFile) + '\n');
else check(same(read(hintPath), hintFile), `${hintPath} is up to date (run with --write)`);

// 7. Economy formulas from main.js (winScreen, daily, gift, ROOMS, FAM_GIFT). BooPayoutsTests asserts the same table.
const win = (stars, hard, replayWin) => { let c = 10 + stars * 5 + (hard ? 15 : 0); if (replayWin) c = Math.round(c / 3); return c; };
const winTable = [[1, false, false, 15], [2, false, false, 20], [3, false, false, 25], [3, true, false, 40], [1, true, false, 30],
  [3, false, true, 8], [2, false, true, 7], [1, false, true, 5], [3, true, true, 13], [1, true, true, 10], [2, true, true, 12]];
for (const [s, h, r, want] of winTable) check(win(s, h, r) === want, `coins for win stars ${s} hard ${h} replay ${r} = ${want} (main.js ${win(s, h, r)})`);
const daily = streak => 50 + Math.min(6, streak) * 10;
[[0, 50], [1, 60], [5, 100], [6, 110], [7, 110], [30, 110]].forEach(([n, want]) => check(daily(n) === want, `daily ${n} -> ${want}`));
const ROOMS = [3, 15, 35, 70, 120, 200];
const lit = nextLevel => ROOMS.filter(r => nextLevel > r).length; // main.js: Save.level is the next level to play
[[0, 0], [2, 0], [3, 1], [14, 1], [15, 2], [199, 5], [200, 6], [300, 6]].forEach(([won, want]) => check(lit(won + 1) === want, `rooms lit after winning ${won} = ${want}`));
const FAM_GIFT = [5, 25, 75, 150, 300];
const famPay = k => 40 + k * 40;
check(same(FAM_GIFT.map((_, k) => famPay(k)), [40, 80, 120, 160, 200]), 'family gifts pay 40..200');

console.log(`hints for 300 levels took ${hintMs} ms in node; slowest: ${hints.slice().sort((a, b) => b.nodes - a.nodes).slice(0, 3).map(h => `level ${h.level} ${h.nodes} nodes`).join(', ')}`);
console.log(`daily best (March 2027): ${extraDaily.map(d => d.best).join(', ')}`);
console.log(failures ? `${failures} of ${checks} checks FAILED` : `all ${checks} checks pass`);
process.exit(failures ? 1 : 0);
