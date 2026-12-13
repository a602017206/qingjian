import {mkdir,readFile,writeFile} from 'node:fs/promises';
import {escapeHTML as escape} from '../ui/web/text.mjs';

const source=await readFile('docs/随贴与轻笺功能选单.md','utf8');
const out='artifacts/功能体验版';
const rows=source.split('\n').filter(line=>/^\| (?:[SQ]\d\d|随贴|轻笺) \|/.test(line))
 .map(line=>line.split('|').slice(1,-1).map(column=>column.trim()));
const planned=rows.filter(r=>r.length===6);
const done=rows.filter(r=>/^[SQ]\d\d$/.test(r[0])&&r.length===4);
const projects=rows.filter(r=>['随贴','轻笺'].includes(r[0]));
if(rows.length!==planned.length+done.length+projects.length||new Set([...planned,...done].map(r=>r[0])).size!==planned.length+done.length)throw new Error('选单表格列数或编号有误');
function links(value){
 return escape(value).replace(/\[([^\]]+)\]\((https:\/\/(?:github\.com|www\.notion\.com|pasteapp\.io)\/[^)\s]+)\)/g,'<a href="$2" target="_blank" rel="noopener noreferrer">$1</a>');
}
function feature(row){
 const [id,title,description,level,effort]=row,app=id[0]==='S'?'随贴':'轻笺',pick=row.length===6;
 return `<article data-app="${app}" data-id="${id}" data-level="${pick?level:''}">
 <div class="title"><span class="number">${id}</span>${pick?`<label><input type="checkbox" value="${id}"><strong>${escape(title)}</strong></label>`:`<strong>${escape(title)}</strong>`}</div>
 <p>${escape(description)}</p><div class="row"><span>${app}${pick?' · 工作量'+effort:' · 已实现'}${level==='优先'?'<b>优先建议</b>':''}</span><span>${links(row.at(-1))}</span></div></article>`;
}
function boot(){
 const $=s=>document.querySelector(s),all=s=>[...document.querySelectorAll(s)];
 const chosen=new Set(), articles=all('[data-id]'),projects=all('.repo');
 let mode='choices',app='全部';
 function refresh(){
  const keyword=$('input[type=search]').value.toLowerCase().trim();
  for(const btn of all('button[data-mode]'))btn.setAttribute('aria-pressed',String(btn.dataset.mode===mode));
  for(const btn of all('button[data-filter]'))btn.setAttribute('aria-pressed',String(btn.dataset.filter===app));
  for(const section of all('main section'))section.hidden=section.id!==mode;
  $('#priority').hidden=mode!=='choices';
  let count=0;
  for(const item of [...articles,...projects]){
   item.hidden=(app!=='全部'&&item.dataset.app!==app)||(keyword&&!item.textContent.toLowerCase().includes(keyword))||
    (mode==='choices'&&$('#priority input').checked&&item.dataset.level!=='优先');
   if(item.parentNode.id===mode&&!item.hidden)count++;
  }
  $('#found').textContent=`${count} ${mode==='projects'?'个项目':'项'}`;
  $('#empty').hidden=count!==0;
 }
 function showSelection(){
  const ids=[...chosen];
  $('#count').textContent=`已选 ${ids.length} 项`;
  $('#ids').textContent=ids.length?ids.join('、'):'勾选想要的功能，可跨应用选择';
  for(const b of all('footer button'))b.disabled=!ids.length;
  $('#status').textContent='';
 }
 $('#search').oninput=refresh;
 $('#priority input').onchange=refresh;
 for(const btn of all('[data-mode]'))btn.onclick=()=>{mode=btn.dataset.mode;$('#search').value='';refresh();};
 for(const btn of all('[data-filter]'))btn.onclick=()=>{app=btn.dataset.filter;refresh();};
 for(const input of all('article input'))input.onchange=()=>{
  if(input.checked)chosen.add(input.value);else chosen.delete(input.value);
  showSelection();
 };
 $('#clear').onclick=()=>{chosen.clear();for(const input of all('article input'))input.checked=false;showSelection();};
 $('#copy').onclick=async()=>{
  const text=[...chosen].join('、');
  try{await navigator.clipboard.writeText(text);$('#status').textContent='编号已复制';}
  catch{
   const range=new Range();range.selectNodeContents($('#ids'));
   const sel=window.getSelection();sel.removeAllRanges();sel.addRange(range);
   $('#status').textContent='已选中编号，请手动复制';
  }
 };
 $('#export').onclick=()=>{
  const lines=['# 希望增加的功能','',...[...chosen].map(id=>{
   const item=articles.find(a=>a.dataset.id===id);
   return `- ${id} · ${item.dataset.app} · ${item.querySelector('strong').textContent}。${item.querySelector('p').textContent}`;
  })];
  const a=document.createElement('a');
  a.href=URL.createObjectURL(new Blob([lines.join('\n')],{type:'text/markdown;charset=utf-8'}));
  a.download='我的功能选择.md';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1500);
 };
 refresh();showSelection();
}
const html=`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>随贴与轻笺 · 功能选单</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f7f8fa;color:#202b3b;font:15px/1.65 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif}
main,footer>div{max-width:1160px;padding:0 36px;margin:auto}main{padding-top:42px;padding-bottom:180px}
header{display:flex;align-items:end;justify-content:space-between;gap:18px}h1{font-size:clamp(25px,4vw,38px);letter-spacing:-.6px;line-height:1.25;margin:0 0 12px}
p,small{color:#536176;margin:0}small,.row{font-size:13px}a{color:#3158a2;text-underline-offset:3px}header small{white-space:nowrap}
button,input{font:inherit;color:inherit;accent-color:#2958bd}button,label{cursor:pointer}button{background:none;border:none;padding:8px 13px;border-radius:7px;font-weight:500}
button:hover{background:#e7ecf4}button:disabled{opacity:.5;cursor:default}
nav,.filter,.title,.row,footer>div,.actions{display:flex;align-items:center;gap:8px}
nav{margin-top:28px;border-bottom:1px solid #d6dfeb;gap:22px}nav button{padding:8px 0 13px;border-bottom:3px solid transparent;border-radius:0;color:#64718a}
nav button[aria-pressed=true]{color:#214caa;border-color:currentColor;font-weight:650}
.filter{padding:19px 0;flex-wrap:wrap;font-size:14px}.filter button[aria-pressed=true]{background:#213755;color:white}
.filter label{margin:0 8px}#found{color:#617087;margin-left:auto}#search{width:240px;max-width:100%;border:1px solid #ccd6e5;background:white;border-radius:9px;padding:8px 12px}
section{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}article{padding:20px 22px;border-radius:12px;background:white;border:1px solid #dfe4ed;display:flex;flex-direction:column;gap:10px;overflow-wrap:anywhere}
article:has(input:checked){border-color:#4674ce;box-shadow:inset 0 0 0 1px #4674ce;background:#f2f7ff}
.title{gap:11px;font-size:17px}.title label{flex:1;display:flex;flex-direction:row-reverse;justify-content:space-between;align-items:center;gap:8px}.title input{width:18px;height:18px;flex-shrink:0}
.number{font:600 14px ui-monospace,monospace;background:#e1f4ee;color:#066a55;padding:5px 7px;border-radius:6px}
[data-app=轻笺] .number{background:#edf0ff;color:#4753ac}.row{margin-top:auto;padding-top:4px;justify-content:space-between;color:#657289;flex-wrap:wrap}
b{color:#865006;background:#fff2d4;font-size:12px;padding:4px 7px;border-radius:4px;margin-left:10px}
[hidden]{display:none!important}#empty{padding:70px 15px;text-align:center}aside{font-size:13px;color:#606d82;padding:28px 2px}
footer{position:fixed;bottom:0;left:0;right:0;background:white;border-top:1px solid #d7dfeb;padding:16px 0 max(16px,env(safe-area-inset-bottom));box-shadow:0 -6px 18px #10234506}
footer>div{gap:18px}footer button{font-size:14px;border:1px solid #d6dfeb;white-space:nowrap}#copy{background:#254fa9;color:white}#ids{flex:1;color:#596986;max-height:52px;overflow:auto;font-size:14px}#status{font-size:13px;color:#15775a}
@media(max-width:760px){main,footer>div{padding-left:16px;padding-right:16px}main{padding-top:24px;padding-bottom:210px}header{display:block}header small{display:block;margin-top:8px}nav{gap:14px;font-size:13px;margin-top:15px}.filter{gap:4px}#search{width:100%;margin-top:8px}.filter label{margin:0}.filter button,footer button{padding:7px 9px}section{grid-template-columns:1fr}article{padding:16px}footer>div{flex-wrap:wrap;gap:8px}#ids{flex:1;min-width:55%}.actions{width:100%;justify-content:end}.title{font-size:16px}}
@media print{footer,.filter{display:none}article{break-inside:avoid}main{padding:0}}
</style>
<main><header><div><h1>随贴与轻笺 · 功能选单</h1><p>勾选想要的功能，把编号发给我。选择仅在本页保留，关闭前可导出。</p></div><small>2026 年 12 月 12 日</small></header>
<nav><button data-mode="choices">待选功能 ${planned.length}</button><button data-mode="done">本次已做 ${done.length}</button><button data-mode="projects">GitHub 项目 ${projects.length}</button></nav>
<div class="filter"><button data-filter="全部">全部</button><button data-filter="随贴">随贴</button><button data-filter="轻笺">轻笺</button><label id="priority"><input type="checkbox"> 只看优先建议</label><span id="found" role="status"></span><input id="search" type="search" placeholder="搜索功能、编号或项目" aria-label="搜索功能、编号或项目"></div>
<section id="choices">${planned.map(feature).join('')}</section><section id="done" hidden>${done.map(feature).join('')}</section>
<section id="projects" hidden>${projects.map(([app,name,features,license])=>`<article data-app="${app}" class="repo"><div class="title"><span class="number">${app}</span><strong>${links(name)}</strong></div><p>${escape(features)}</p><small>${links(license)}</small></article>`).join('')}</section>
<p id="empty" hidden>没有找到匹配的项目，请调整筛选条件。</p>
<aside>优先建议综合日常复用价值与使用场景，工作量为相对估计。GitHub 问题单代表用户提出过需求，仓库功能取自公开说明，未逐一安装验证。PasteBar 有非商业限制，AFFiNE 不同目录许可有别。点击来源链接才会访问外部站点。</aside></main>
<footer><div><strong id="count"></strong><span id="ids"></span><span id="status" role="status"></span><div class="actions"><button id="clear">清空</button><button id="export">导出清单</button><button id="copy">复制编号</button></div></div></footer>
<script>(${boot.toString()})()</script></html>`;
await mkdir(out,{recursive:true});
await writeFile(out+'/功能选单.html',html);
console.log(`已生成选单，共 ${projects.length} 个项目，${planned.length} 项候选，${done.length} 项已做。`);
