// Both interfaces call the same MoonBit exports. A worker keeps the browser
// responsive for large files. The compact synchronous path is for browsers
// that do not support local blob workers.
function compute(job) {
  if (job.action === 'audit') return audit_csv(job.text, job.window);
  return review_csv(job.text, job.window, job.action === 'issues');
}

if (typeof document === 'undefined') {
  self.onmessage = event => {
    try { self.postMessage({ output: compute(event.data) }); }
    catch { self.postMessage({ error: true }); }
  };
} else {
  mount();
}

function mount() {
  'use strict';
  const byId = id => document.getElementById(id);
  const sampleFiles = @@SAMPLES@@;
  const licenseText = @@LICENSES@@;
  const statusName = {included:'正常计入',review:'计入复核',ignored:'重复跳过',blocked:'暂缓计入'};
  const labels = {all:'全部',issues:'需留意',blocked:'暂缓计入',review:'计入复核',ignored:'重复跳过',included:'正常计入'};
  const pageSize = 20;
  let revision = 0, active = null, model = null, page = 0, category = 'all', lastWorker = null;
  let filtered = [], dragCount = 0, history = [];
  const dialog = byId('modal'), body = byId('dialogBody');
  const text = (id,value) => { byId(id).textContent = value; };
  const show = (id,visible) => { byId(id).hidden = !visible; };
  const click = (id,handler) => { byId(id).addEventListener('click',handler); };
  const element = (tag,value,style) => {
    const e = document.createElement(tag);
    if (value != null) e.textContent = value;
    if (style) e.className = style;
    return e;
  };
  const formatMoney = value => {
    const [whole,decimal] = value.split('.');
    return whole.replace(/\B(?=(\d{3})+(?!\d))/g,',') + '.' + decimal;
  };
  const joinTypes = x => x==='PAY'?'支付':x==='REFUND'?'退款':x;
  const badge = r => element('span',statusName[r.state],'tag '+r.state);
  const isAlert = r => r.state !== 'included';
  const seconds = () => Number(byId('windowSeconds').value);
  const limit = 8 * 1024 * 1024;
  function prompt(title) {
    text('dialogTitle',title);
    body.replaceChildren();
    if (!dialog.open) dialog.showModal();
    dialog.scrollTop = 0;
    byId('closeBtn').focus();
  }
  function choice(title, detail, action) {
    const b=element('button',null,'choice');
    b.append(element('strong',title),element('small',detail));
    b.addEventListener('click',action);
    body.append(b);
  }
  function save(name,data,mime='text/csv;charset=utf-8') {
    const url=URL.createObjectURL(new Blob([data],{type:mime}));
    const a=element('a');
    a.href=url; a.download=name; document.body.append(a); a.click(); a.remove();
    setTimeout(()=>URL.revokeObjectURL(url),3000);
  }
  function message(value,problem=false) {
    text('notice',value);
    byId('notice').classList.toggle('problem',problem);
    show('notice',value!=='');
  }
  function stopLast() {
    revision++;
    if(lastWorker) lastWorker();
    lastWorker=null;
    byId('exportBtn').disabled=false;
  }
  function clearReport() {
    stopLast();
    model=null; page=0; filtered=[]; history=[];
    dialog.close(); body.replaceChildren();
    byId('lines').replaceChildren(); byId('filters').replaceChildren();
    byId('searchText').value='';
    text('dialogTitle','');
    for(const id of ['paid','refunded','net','balanceNote','payCount','refundCount','rowCount','pageText','caution']) text(id,'');
    show('results',false); show('start',false); message('');
  }
  function reset() {
    clearReport();
    active=null;
    byId('fileInput').value='';
    byId('windowSeconds').value='120';
    text('sourceName','尚未载入'); show('exampleFlag',false);
    show('start',true);
    byId('windowSeconds').disabled=true;
  }
  function run(job,done) {
    const version=revision;
    let worker=null, url=null, finished=false;
    function clean() {
      worker?.terminate();
      if (url) URL.revokeObjectURL(url);
      worker=null; url=null;
    }
    function finish(response) {
      if(finished || version!==revision) return;
      finished=true; clean(); lastWorker=null; done(response);
    }
    function fallback() {
      clean();
      setTimeout(()=>{
        if (version!==revision || finished) return;
        let output;
        try { output=compute(job); } catch { finish({error:true}); return; }
        finish({output});
      },0);
    }
    lastWorker=clean;
    try {
      if(typeof Worker==='undefined') return fallback();
      url=URL.createObjectURL(new Blob([byId('app').textContent],{type:'text/javascript'}));
      worker=new Worker(url);
      worker.onmessage = e=>finish(e.data);
      worker.onerror = e=>{e.preventDefault();fallback();};
      worker.postMessage(job);
    } catch { fallback(); }
  }
  function audit(source) {
    clearReport();
    active=source;
    const win=seconds();
    text('sourceName',source.name);
    show('exampleFlag',!!source.demo);
    byId('windowSeconds').disabled=false;
    message('正在本机核对，请稍候…');
    run({text:source.text,window:win,action:'audit'},({output,error})=>{
      if(error){message('无法完成处理，请尝试按完整订单拆分文件。',true);show('start',true);return;}
      const data=JSON.parse(output);
      if(data.error){
        const {line,message:reason}=data.error;
        message((line?'第 '+line+' 行 · ':'')+reason,true);
        show('start',true);
        return;
      }
      message('');
      model=data;
      const s=model.summary;
      for (const id of ['net','paid','refunded']) {
        const money=formatMoney(s[id]);
        text(id,money);
        byId(id).classList.toggle('long',money.length>13);
      }
      text('payCount',s.payments+' 笔支付');
      text('refundCount',s.refunds+' 笔退款');
      text('balanceNote','已计入 '+s.included+' 行，共 '+s.rows+' 行');
      text('rowCount',s.rows+' 条');
      const notes=[];
      if(s.blocked) notes.push(s.blocked+' 行暂缓计入，当前净额仅为已核对小计');
      if(s.review) notes.push(s.review+' 笔近时同额支付已保留，请核实是否重复扣款');
      if(s.ignored) notes.push(s.ignored+' 行重复导入已跳过');
      text('caution',notes.length?notes.join('。')+'。':'所有记录通过本文件的核对规则。请以支付渠道结算记录为准。');
      byId('caution').classList.toggle('warn',!!(s.blocked||s.review));
      category=s.blocked+s.ignored+s.review?'issues':'all';
      const counts={all:s.rows,issues:s.blocked+s.ignored+s.review,blocked:s.blocked,
        review:s.review,ignored:s.ignored,included:s.included-s.review};
      for(const [key,value] of Object.entries(labels)){
        const b=element('button',value);
        b.append(element('span',String(counts[key]))); b.dataset.filter=key;
        b.onclick=()=>{category=key;filter();};
        byId('filters').append(b);
      }
      show('results',true);
      filter();
    });
  }
  function filter(){
    if(!model)return;
    for(const b of byId('filters').children)b.setAttribute('aria-pressed',String(b.dataset.filter===category));
    const term=byId('searchText').value.trim().toLowerCase();
    filtered=model.records.filter(r=>
      (category==='all'||(category==='issues'&&isAlert(r))||category===r.state)&&
      (!term||[r.event_id,r.order_id,r.original_id].some(v=>v.toLowerCase().includes(term))));
    page=0;
    render();
  }
  function render(){
    const start=page*pageSize, end=Math.min(filtered.length,start+pageSize);
    const rows=byId('lines'); rows.replaceChildren();
    for(const r of filtered.slice(start,end)) {
      const tr=element('tr');
      const tag=element('td'); tag.append(badge(r));
      const id=element('td',r.event_id||'（空）','idcell');
      id.append(element('small',r.order_id||'（订单号为空）'));
      const more=element('button','详情','text');
      more.setAttribute('aria-label','第 '+r.line+' 行详情');
      more.onclick=()=>{history=[];details(r);};
      const action=element('td'); action.append(more);
      const value=/^\d{1,10}\.\d{2}$/.test(r.amount)?formatMoney(r.amount):r.amount;
      tr.append(element('td',String(r.line)),tag,id,element('td',joinTypes(r.kind)||'—'),
        element('td',value||'—','numeric'),element('td',r.message,'message'),action);
      rows.append(tr);
    }
    show('empty',filtered.length===0);
    text('pageText',filtered.length?(start+1)+' – '+end+' / '+filtered.length+' 行':'0 行');
    byId('prev').disabled=page===0;
    byId('next').disabled=end>=filtered.length;
  }
  function details(r){
    prompt('第 '+r.line+' 行 · '+(joinTypes(r.kind)||'待核对'));
    body.append(badge(r),element('p',r.message));
    const dl=element('dl');
    function field(label,value){dl.append(element('dt',label),element('dd',value||'—'));}
    field('流水号',r.event_id);
    field('订单号',r.order_id);
    field('时间',r.occurred_at);
    field('金额（元）',r.amount);
    if(r.original_id) field('原支付号',r.original_id);
    if(r.group_refunds!==undefined) field('关联退额（元）',r.group_refunds);
    field('原因代码',r.code);
    body.append(dl);
    if(r.group_refunds!==undefined && r.group_refunds!=='0.00'){
      body.append(element('p','关联退额按原支付汇总，整组超额时包含暂缓的退款。请勿把这一列再次相加。'));
    }
    const buttons=element('div',null,'actions');
    const related=model.records.find(v=>v.line===r.related_line);
    if(related && !history.some(old=>old.line===related.line)){
      const btn=element('button','查看关联行 '+related.line);
      btn.onclick=()=>{history.push(r);details(related);}; buttons.append(btn);
    }
    if(history.length){
      const back=element('button','返回上一行');
      back.onclick=()=>details(history.pop()); buttons.append(back);
    }
    body.append(buttons);
  }
  function sample(name){
    const s=sampleFiles[name];
    audit({name:s.title,demo:true,text:s.data});
  }
  async function load(files) {
    reset();
    const current=revision;
    if(files.length!==1){message('请每次导入一份 CSV 文件。',true);return;}
    const file=files[0];
    if(!/\.csv$/i.test(file.name)){message('文件名应以 .csv 结尾，请从表格软件导出 UTF-8 CSV。',true);return;}
    if(file.size>limit){message('文件超过 8 MiB，请按完整订单拆分后核对。',true);return;}
    try{
      const buffer=await file.arrayBuffer();
      if(current!==revision)return;
      const data=new TextDecoder('utf-8',{fatal:true}).decode(buffer);
      audit({name:file.name,text:data,demo:false});
    }catch{if(current===revision) message('无法读取文件，请确认文件内容及 UTF-8 编码。',true);}
  }
  function exportData(action) {
    dialog.close();
    if(!active||!model)return;
    stopLast(); byId('exportBtn').disabled=true;
    message('正在本机生成报告…');
    run({text:active.text,window:model.window_seconds,action},({output,error})=>{
      byId('exportBtn').disabled=false;
      if(error || !output){message('无法导出，请重新核对。',true);return;}
      message('');
      save((active.demo?'虚构示例-':'')+(action==='issues'?'需留意记录':'逐行报告')+'.csv',output);
    });
  }
  function downloadSample(){save('退款核对-虚构样例.csv','\uFEFF'+sampleFiles.shop.data);}
  click('helpBtn',()=>{
    prompt('如何核对一份流水');
    body.append(element('h3','1　导出脱敏 CSV'),
      element('p','使用 UTF-8 编码，最多 8 MiB、50,000 行。仅保留流水号、订单号、类型、金额、原支付流水号、时间六列。不要提供姓名、手机号或银行卡号。'),
      element('h3','2　确认交易方向'),
      element('p','类型写支付或退款，金额均为正数，最多两位小数。支付行的原支付流水号留空，退款行填对应支付号。时间统一为 YYYY-MM-DD HH:MM:SS。跨月时补齐原支付。'),
      element('h3','3　按提示查原始记录'),
      element('p','先处理同号冲突和无法匹配的退款。近时同单同额支付会保留在净额中，可调整提示窗口。关联退款合计超过支付时整组暂缓。'),
      element('p','原文件不会被修改。更换文件或清空时页面会移除上一份数据，已下载的报告由你保管。'));
    choice('下载样例 CSV','包含 12 条虚构流水，按这个表头准备文件。',downloadSample);
  });
  click('sampleBtn',()=>{
    prompt('切换虚构示例');
    for(const [key,s] of Object.entries(sampleFiles)){
      choice(s.title,s.note,()=>{dialog.close();sample(key);});
    }
  });
  click('licenseBtn',()=>{
    prompt('版本与许可');
    body.append(element('p','Refund Check 0.1.0 · MoonBit 编写核对逻辑，Codex 辅助开发。'),
      element('pre',licenseText));
  });
  click('closeBtn',()=>dialog.close());
  click('exportBtn',()=>{
    if(!model)return;
    prompt('导出核对报告');
    body.append(element('p','导出范围不受当前搜索和分页影响。报告包含原始编号，分享前请确认已脱敏。编号和可疑文本前加单引号，避免被识别为公式。'));
    const s=model.summary;
    choice('全部记录 · '+s.rows+' 行','保存每一行的处理结果和关联行号。',()=>exportData('all'));
    const n=s.blocked+s.ignored+s.review;
    if(n)choice('需留意记录 · '+n+' 行','仅包含暂缓、计入复核和重复跳过。',()=>exportData('issues'));
  });
  click('clearBtn',reset);
  click('templateBtn',downloadSample);
  click('loadBtn',()=>{byId('fileInput').value='';byId('fileInput').click();});
  click('prev',()=>{if(page>0){page--;render();}});
  click('next',()=>{if((page+1)*pageSize<filtered.length){page++;render();}});
  byId('searchText').addEventListener('input',filter);
  byId('windowSeconds').addEventListener('change',()=>{if(active)audit(active);});
  byId('fileInput').addEventListener('change',e=>{if(e.target.files.length)load([...e.target.files]);});
  document.addEventListener('dragenter',e=>{
    e.preventDefault(); dragCount++; document.body.classList.add('dragging');
  });
  document.addEventListener('dragover',e=>e.preventDefault());
  document.addEventListener('dragleave',()=>{
    dragCount=Math.max(0,dragCount-1);
    if(!dragCount)document.body.classList.remove('dragging');
  });
  document.addEventListener('drop',e=>{
    e.preventDefault(); dragCount=0; document.body.classList.remove('dragging');
    if(e.dataTransfer.files.length) load([...e.dataTransfer.files]);
  });
  sample('shop');
}
