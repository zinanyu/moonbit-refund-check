#!/usr/bin/env node
import { readFileSync, statSync } from 'node:fs';
import { audit_csv, review_csv } from '../_build/js/release/build/refund_check.js';

const help = [
  'node tools/check.mjs input.csv [--window 120] [--format json|csv|issues]',
  '0 通过   1 有待处理记录   2 输入错误',
  'JSON 是默认输出格式。csv 导出全表，issues 只导出需留意的记录。',
].join('\n');

function argumentsForRun(args) {
  const file = args[0];
  if (!file || file.startsWith('-')) throw new Error(help);
  let seconds = 120;
  let format = 'json';
  const seen = new Set();
  for (let i = 1; i < args.length; i += 2) {
    const opt = args[i];
    const val = args[i+1];
    if (seen.has(opt)) throw new Error(help);
    seen.add(opt);
    if (opt === '--window' && /^\d{1,5}$/.test(val ?? '') && Number(val) <= 86400) {
      seconds = Number(val);
    } else if (opt === '--format' && ['json','csv','issues'].includes(val)) {
      format = val;
    } else throw new Error(help);
  }
  return { file, seconds, format };
}

function check(args) {
  if (args.length === 1 && ['--help', '-h'].includes(args[0])) {
    console.log(help);
    return 0;
  }
  const { file, seconds, format } = argumentsForRun(args);
  const meta = statSync(file);
  if (!meta.isFile()) throw new Error('需要一个普通文件。');
  if (meta.size > 8 * 1024 * 1024) throw new Error('文件超过 8 MiB，请按完整订单拆分。');
  const text = new TextDecoder('utf-8', { fatal: true }).decode(readFileSync(file));
  const output = audit_csv(text, seconds);
  const { summary, error } = JSON.parse(output);
  if (format === 'json') console.log(output);
  if (error) {
    console.error(error.code, error.line ? '行 ' + error.line : '', error.message);
    return 2;
  }
  if (format !== 'json') process.stdout.write(review_csv(text, seconds, format === 'issues'));
  return (summary.blocked || summary.review || summary.ignored) ? 1 : 0;
}

try {
  process.exitCode = check(process.argv.slice(2));
} catch (error) {
  // A path can contain a customer name. Do not echo file errors or raw rows.
  console.error(error.code === 'ERR_ENCODING_INVALID_ENCODED_DATA'
    ? '输入应为 UTF-8 编码。' : error.code ? '无法读取输入文件。' : error.message);
  process.exitCode = 2;
}
