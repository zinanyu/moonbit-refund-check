// Package an audited release as a single offline HTML file, including the
// license and notices for the MoonBit runtime. No bundler or network needed.
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { homedir } from 'node:os';
import { Script } from 'node:vm';

const root = fileURLToPath(new URL('../', import.meta.url));
const read = (p) => readFileSync(resolve(root, p), 'utf8').replace(/\r\n?/g, '\n');
const outDir=join(root,'_build','offline');
const runtimePath=[
  process.env.MOON_TOOLCHAIN_ROOT,
  process.env.MOON_HOME,
  join(homedir(),'.moon'),
].filter(Boolean).map(p=>join(p,'lib','core')).find(p=>existsSync(join(p,'NOTICE')));
if(!runtimePath) throw new Error('Set MOON_TOOLCHAIN_ROOT to the SDK root containing lib/core/NOTICE.');
const licenses=[read('LICENSE'),'MoonBit core',read(join(runtimePath,'NOTICE')),read(join(runtimePath,'LICENSE'))].join('\n\n');
const demos={};
for (const [key,title,note] of [
  ['shop','门店收退流水','12 条流水，包含重复导入、近时同额支付和超额退款。'],
  ['partial','分两次部分退款','支付 100 元，退 30 元和 20 元，最后一行重复。'],
  ['clean','正常全额退款','两次退款后原支付恰好退完，另有一笔正常支付。'],
  ['conflict','支付号冲突','同一流水号出现两个金额，两行及关联退款暂缓。'],
]) demos[key]={title,note,data:read('examples/'+key+'.csv')};

// Keep compiler-local symbol names private. Resolve both public functions
// from the final ESM export declaration before turning it into a local script.
const compiled=read('_build/js/release/build/refund_check.js');
const end=/^export\s*\{([^{}]+)\}\s*;?\s*$/m.exec(compiled);
if(!end||compiled.slice(end.index+end[0].length).trim()!=='') throw new Error('Expected a self-contained MoonBit JS module.');
const names=new Map();
for(const item of end[1].split(',')){
  const [local, exported=local]=item.trim().split(/\s+as\s+/);
  if(!/^[$A-Z_a-z][$\w]*$/.test(local)) throw new Error('Invalid export');
  names.set(exported,local);
}
for(const name of ['audit_csv','review_csv'])if (!names.has(name)) throw new Error('Missing '+name);
const runtime = 'const {audit_csv,review_csv}=(()=>{\n'+compiled.slice(0,end.index)+
  '\nreturn {audit_csv:'+names.get('audit_csv')+',review_csv:'+names.get('review_csv')+'};\n})();\n';
const encode = value=>JSON.stringify(value).replace(/</g,'\\u003c');
const source = runtime + read('web/app.js')
  .replace('@@SAMPLES@@',()=>encode(demos))
  .replace('@@LICENSES@@',()=>encode(licenses));
if(/<\/script/i.test(source))throw new Error('Unsafe script boundary');
new Script(source, {filename:'offline.js'});
const css=read('web/style.css');
const hash = text=>createHash('sha256').update(text).digest('base64');
const html=read('web/index.html')
  .replace('@@SCRIPT_HASH@@',hash(source))
  .replace('@@CSS_HASH@@',hash(css))
  .replace('@@STYLE@@',()=>css)
  .replace('@@APP@@',()=>source);
if(/@@[A-Z_]+@@/.test(html))throw new Error('Missing template value');
if(/(?:[A-Za-z]:[\\/]Users[\\/]|\/home\/[^/]+\/|file:\/\/\/)/.test(html))throw new Error('Machine-specific file path in output');
mkdirSync(outDir,{recursive:true});
const output=join(outDir,'refund-check.html');
writeFileSync(output,html);
console.log('Offline HTML built',Buffer.byteLength(html),'bytes');
console.log('SHA256',createHash('sha256').update(html).digest('hex'));
