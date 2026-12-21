import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { runInNewContext } from 'node:vm';
import { audit_csv, review_csv } from '../_build/js/release/build/refund_check.js';

const read = path => readFileSync(new URL('../'+path, import.meta.url), 'utf8');
const html = read('_build/offline/refund-check.html');
const script = html.match(/<script id="app">([\s\S]+?)<\/script>/)[1];
const style = html.match(/<style>([\s\S]+?)<\/style>/)[1];

test('one self-contained page, exact CSP hashes, local data only', () => {
  const csp = html.match(/Content-Security-Policy" content="([^"]+)"/)[1];
  for (const [type, content] of [['script', script], ['style', style]]) {
    const digest=createHash('sha256').update(content).digest('base64');
    assert.ok(csp.includes(type+"-src 'sha256-"+digest+"'"));
  }
  assert.match(csp,/connect-src 'none'/);
  assert.match(csp,/worker-src blob:/);
  assert.doesNotMatch(html, /<(?:script|link|img|iframe)\b[^>]*\b(?:src|href)\s*=/i);
  assert.doesNotMatch(read('web/app.js'), /\b(?:fetch|XMLHttpRequest|localStorage|sessionStorage|indexedDB|sendBeacon|WebSocket|innerHTML|eval)\b/);
  assert.ok(script.includes('Apache License'));
  assert.ok(script.includes('MIT License'));
  assert.doesNotMatch(html,/@@[A-Z_]+@@/);
});

// Run the actual bundled script without a DOM, matching the web worker path.
function worker() {
  let reply;
  const self={ postMessage(value) { reply=value; } };
  runInNewContext(script, { self, TextEncoder, TextDecoder }, { timeout: 5000 });
  return data => {
    reply=undefined;
    self.onmessage({data});
    assert.equal(reply.error,undefined);
    return reply.output;
  };
}

test('offline worker matches the library for all demos, windows and exports', () => {
  const send=worker();
  for (const name of ['partial','shop','clean','conflict']) {
    const text=read('examples/'+name+'.csv');
    assert.ok(script.includes(JSON.stringify(text.replace(/\r\n?/g,'\n'))));
    for (const window of [0,7,8,120,86400]) {
      assert.equal(send({text,window,action:'audit'}),audit_csv(text,window));
      assert.equal(send({text,window,action:'all'}),review_csv(text,window,false));
      assert.equal(send({text,window,action:'issues'}),review_csv(text,window,true));
    }
  }
});

test('a malformed replacement cannot leak a previous report through the worker', () => {
  const send=worker();
  const job={text:read('examples/partial.csv'),window:120,action:'audit'};
  assert.equal(JSON.parse(send(job)).summary.net,'50.00');
  job.text+='\n"broken';
  const after=JSON.parse(send(job));
  assert.equal(after.error.code,'OPEN_QUOTE');
  assert.equal(after.summary,null);
  assert.deepEqual(after.records,[]);
  assert.equal(send({...job,action:'issues'}),'');
  assert.equal(send({...job,action:'all'}),'');
});
