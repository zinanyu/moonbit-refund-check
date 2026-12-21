// Deterministic cross-check against a ledger whose outcomes are known by construction.
// Run: moon build --target js --release && node tools/pack.mjs && node tests/ledgers.mjs
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { runInNewContext } from 'node:vm';
import { audit_csv } from '../_build/js/release/build/refund_check.js';

const offline = readFileSync(new URL('../_build/offline/refund-check.html', import.meta.url),'utf8');
const script = offline.match(/<script id="app">([\s\S]+?)<\/script>/)[1];
let reply;
const self = { postMessage(msg) { reply = msg; } };
runInNewContext(script, { self, TextEncoder, TextDecoder }, { timeout: 5000 });
const seed = 20261221;
let value = seed;
function rand(max) {
  value ^= value << 13; value ^= value >>> 17; value ^= value << 5;
  return (value >>> 0) % max;
}
const choose = xs => xs[rand(xs.length)];
const times = [0,1,2,119,120,121,86399,86400,86401];
const windows = [0,1,120,86400];
const cases = 500;
const header = 'event_id,order_id,kind,amount,original_id,occurred_at\n';
const money = cents => String(cents/100n) + '.' + String(cents%100n).padStart(2,'0');
const stamp = (base,t) => new Date(base+t*1000).toISOString().slice(0,19).replace('T',' ');
const codes = {};
let total = 0, comparisons = 0, crossed = 0;
const corpus = createHash('sha256');
for (let trial=0; trial<cases; trial++) {
  const base = choose([Date.UTC(2024,1,29,23,59,0),Date.UTC(2025,11,31,23,59,0),
    Date.UTC(2023,1,28,23,59,0),Date.UTC(2026,10,30,23,59,0)]);
  const rows = [], pays = [], refunds = [];
  function add(id,order,c,t,parent='',code=parent?'REFUND_OK':'PAY_OK') {
    const row = {id,order,c,t,parent,code};
    rows.push(row);
    return row;
  }
  const groups = 2+rand(6);
  for (let i=0; i<groups; i++) {
    const order='O'+i, t=rand(50);
    const amount = choose([3n,100n,999999999999n,BigInt(4+rand(3000000))]);
    const main = add('P'+i,order,amount,t);
    pays.push(main);
    const k=1+rand(4);
    for (let j=1;j<=k;j++) {
      const peer=add('P'+i+'_'+j,order,rand(5)===0?amount-1n:amount,t+choose(times));
      pays.push(peer);
    }
    if (rand(2)===0) rows.push(main);
    // The group is short, exactly settled, or over by a cent.
    const mode=rand(3)-1;
    const first = 1n + BigInt(rand(100000000)) % (amount-2n);
    const second = amount+BigInt(mode)-first;
    const code = mode===1 ? 'OVER_REFUND':'REFUND_OK';
    const a = add('A'+i,order,first,t+1,main.id,code);
    const b = add('B'+i,order,second,t+120,main.id,code);
    assert.notEqual(stamp(base,t).slice(0,7),stamp(base,b.t).slice(0,7));
    crossed++;
    if (mode!==1) refunds.push(a,b);
    if (rand(2)===0) rows.push(b);
    add('E'+i,order,1n,t-1,main.id,'BEFORE_PAYMENT');
    add('W'+i,order+'x',1n,t,main.id,'ORDER_MISMATCH');
  }
  add('orphan','O0',1n,300,'absent','MISSING_PAYMENT');
  add('conflict','OC',100n,0,'','ID_CONFLICT');
  add('conflict','OC',101n,0,'','ID_CONFLICT');
  add('child','OC',1n,1,'conflict','UNUSABLE_PAYMENT');
  for(let i=rows.length-1;i>0;i--){
    const j=rand(i+1);
    [rows[i],rows[j]]=[rows[j],rows[i]];
  }
  const source = header + rows.map(r=>[
    r.id,r.order,r.parent?'REFUND':'PAY',money(r.c),r.parent,stamp(base,r.t),
  ].join(',')).join('\n');
  corpus.update(source).update('\n\n');
  total+=rows.length;
  const sum = rs=>rs.reduce((n,r)=>n+r.c,0n);
  const paid=sum(pays), refunded=sum(refunds);
  const unique = new Set(rows);
  for(const seconds of windows){
    // All pairs, with no sorting or filtering by the implementation under test.
    const gaps = new Map();
    for(const p of pays){
      for(const q of pays){
        const delta=Math.abs(p.t-q.t);
        if(p!==q && p.order===q.order && p.c===q.c && seconds>0 && delta<=seconds){
          gaps.set(p,Math.min(delta,gaps.get(p)??Infinity));
        }
      }
    }
    const result = audit_csv(source,seconds);
    reply=undefined;
    self.onmessage({data:{action:'audit',text:source,window:seconds}});
    assert.equal(reply?.error,undefined);
    const msg = 'case '+trial+', window '+seconds;
    assert.equal(reply?.output,result,msg+' offline');
    const {summary,records,error}=JSON.parse(result);
    assert.equal(error,null,msg);
    assert.deepEqual(summary,{
      rows:rows.length,included:pays.length+refunds.length,review:gaps.size,
      ignored:rows.length-unique.size,blocked:unique.size-pays.length-refunds.length,
      payments:pays.length,refunds:refunds.length,
      paid:money(paid),refunded:money(refunded),net:money(paid-refunded),
    },msg);
    assert.equal(records.length,rows.length);
    const seen=new Set();
    for(let i=0;i<rows.length;i++){
      const r=rows[i], out=records[i];
      const code=seen.has(r)?'REPEATED_ROW':gaps.has(r)?'NEAR_PAYMENT':r.code;
      seen.add(r);
      const state = code==='NEAR_PAYMENT'?'review':code==='REPEATED_ROW'?'ignored':
        (code==='PAY_OK'||code==='REFUND_OK')?'included':'blocked';
      assert.equal(out.line,i+2,msg);
      assert.equal(out.event_id,r.id,msg);
      assert.equal(out.code,code,msg+' row '+(i+2));
      assert.equal(out.state,state,msg);
      if(code==='NEAR_PAYMENT'){
        assert.equal(out.gap_seconds,gaps.get(r),msg);
        const q=rows[out.related_line-2];
        assert.ok(q && q!==r && q.order===r.order && q.c===r.c && !q.parent,msg);
        assert.equal(Math.abs(q.t-r.t),gaps.get(r),msg);
      }
      if(code==='REFUND_OK'||code==='OVER_REFUND') {
        assert.equal(rows[out.related_line-2].id,r.parent,msg);
      }
      codes[code]=(codes[code]??0)+1;
      comparisons++;
    }
  }
}
console.log(JSON.stringify({
  result:'PASS',data:'synthetic only',node:process.version,seed,
  cases,windows,comparisonsOfWholeLedgers:cases*windows.length,syntheticRows:total,
  distinctCrossMonthRefunds:crossed,individualDecisionsChecked:comparisons,
  mismatches:0,countsAcrossWindows:codes,
  sourceCorpusSHA256:corpus.digest('hex'),
  offlineHTMLSHA256:createHash('sha256').update(offline).digest('hex'),
},null,2));
