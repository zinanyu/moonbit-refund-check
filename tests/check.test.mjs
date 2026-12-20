import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync, mkdtempSync, writeFileSync, unlinkSync, rmdirSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {audit_csv, review_csv} from '../_build/js/release/build/refund_check.js';

const root = fileURLToPath(new URL('../', import.meta.url));
const sample = name => readFileSync(join(root,'examples',name+'.csv'),'utf8');
const audit = (text, seconds=120) => JSON.parse(audit_csv(text, seconds));
const command = (...args) => spawnSync(process.execPath, ['tools/check.mjs', ...args], {encoding:'utf8', cwd:root});
const header = 'event_id,order_id,kind,amount,original_id,occurred_at\n';

test('public examples have exact expected balances', () => {
  assert.deepEqual(audit(sample('shop')).summary, {
    rows:12, included:7, review:2, ignored:1, blocked:4, payments:5,
    refunds:2, paid:'1472.80', refunded:'50.00', net:'1422.80',
  });
  assert.equal(audit(sample('partial')).summary.net,'50.00');
  assert.equal(audit(sample('clean')).summary.net,'16.60');
  assert.equal(audit(sample('conflict')).summary.blocked,3);
  const rows = audit(sample('shop')).records;
  assert.equal(rows[6].related_line,9);
  assert.equal(rows[6].group_refunds,'80.01');
  assert.equal(rows[6].code,'OVER_REFUND');
  assert.equal(rows[4].gap_seconds,8);
});

test('changing the review window only changes attention flags', () => {
  for (const seconds of [0,1,7,8,120,86400]) {
    const result=audit(sample('shop'),seconds);
    assert.equal(result.summary.review,seconds<8?0:2);
    assert.equal(result.summary.net,'1422.80');
  }
});

test('reordering input cannot change a single balance', () => {
  // Deterministic Fisher-Yates permutations including matches before parents.
  let seed=241201;
  const random = n => ((seed = Math.imul(seed,1664525) + 1013904223 >>> 0) % n);
  for (const name of ['partial','conflict','shop','clean']) {
    const text=sample(name);
    const expected=audit(text).summary;
    const [columns, ...data] = text.trimEnd().split(/\r?\n/);
    for (let trial=0;trial<100;trial++) {
      for(let i=data.length-1;i>0;i--) {
        const j=random(i+1);
        [data[i],data[j]]=[data[j],data[i]];
      }
      assert.deepEqual(audit([columns,...data].join('\n')).summary, expected);
    }
  }
});

test('maximum supported batch is exact beyond Number.MAX_SAFE_INTEGER', () => {
  const records=Array.from({length:50000},(_,i) =>
    'P'+i+',O'+i+',PAY,9999999999.99,,2026-01-01 00:00:00');
  const source=header+records.join('\n');
  const total=audit(source).summary;
  assert.equal(total.net,'499999999999500.00');
  assert.equal(total.included,50000);
  const invalid=audit(source+'\nx,o,PAY,0.01,,2026-01-01 12:00:00');
  assert.equal(invalid.error.code,'ROW_LIMIT');
  assert.equal(invalid.error.line,50002);
  assert.equal(invalid.summary,null);
  assert.equal(audit(' '.repeat(8388609)).error.code,'FILE_SIZE');
});

test('one order with many payments is processed without a pairwise scan', () => {
  const records=Array.from({length:20000},(_,i) => 'P'+i+',O,PAY,0.01,,2026-01-01 00:00:00');
  const res=audit(header+records.join('\n'));
  assert.equal(res.summary.net,'200.00');
  assert.equal(res.summary.review,20000);
  assert.equal(res.records[0].gap_seconds,0);
  assert.ok(res.records.every(r => r.related_line && r.line!==r.related_line));
});

test('CLI uses distinct status codes and never prints file contents on structural failures', () => {
  const ok=command('examples/clean.csv');
  assert.equal(ok.status,0);
  assert.equal(JSON.parse(ok.stdout).summary.blocked,0);
  const flags=command('examples/shop.csv','--window','7','--format','issues');
  assert.equal(flags.status,1);
  assert.equal(flags.stdout,review_csv(sample('shop'),7,true));
  assert.doesNotMatch(flags.stdout,/NEAR_PAYMENT/);
  for (const bad of ['1.5','-1','86401','4294967296','Infinity','']) {
    assert.equal(command('examples/shop.csv','--window',bad).status,2);
  }
  const tmp=mkdtempSync(join(tmpdir(),'refund-check-'));
  const input=join(tmp,'private-name.csv');
  try {
    for (const data of [header+'private-row',Buffer.from([0xff,0xfe,0x33])]) {
      writeFileSync(input,data);
      const invalid=command(input,'--format','csv');
      assert.equal(invalid.status,2);
      assert.equal(invalid.stdout,'');
      assert.doesNotMatch(invalid.stderr,/private-name|private-row/);
    }
  } finally {
    unlinkSync(input);
    rmdirSync(tmp);
  }
});
