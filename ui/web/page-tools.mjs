import {escapeHTML as e} from './text.mjs';
import {icon} from './icons.mjs';
import {t} from './i18n.mjs';

// 按正文源文本统计。中日韩文字逐字计算，其他文字按连续的字母或数字计算。
export function measureWriting(text) {
 const characters=Array.from(text.replace(/\s/gu,'')).length;
 const words=text.replace(/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/gu,' 字 ').match(/[\p{L}\p{N}]+/gu)?.length||0;
 return {characters,words,minutes:Math.ceil(words/300)};
}
const literal=(value,sensitive)=>value.trim()?new RegExp(value.trim().replace(/[.*+?^${}()|[\]\\]/g,'\\$&'),sensitive?'u':'iu'):null;
export function findBlocks(blocks,query,scope='all',sensitive=false) {
 const pattern=literal(query,sensitive);
 return blocks.filter(b=>b.text?.trim()&&(scope!=='heading'||/^h[1-6]$/.test(b.type))&&
  (scope!=='todo'||(b.type==='todo'&&!b.checked))&&(!pattern||pattern.test(b.text)));
}
export function resultExcerpt(text,query,sensitive=false) {
 const hit=literal(query,sensitive)?.exec(text);
 if(!hit)return e(text.slice(0,90))+(text.length>90?'…':'');
 const start=Math.max(0,hit.index-27),end=hit.index+hit[0].length;
 return (start?'…':'')+e(text.slice(start,hit.index))+'<mark>'+e(hit[0].slice(0,90))+'</mark>'+e(text.slice(end,end+45))+(end+45<text.length?'…':'');
}
export function codeText(blocks,id) { return blocks.find(b=>b.id===id&&b.type==='code')?.text??null; }

export function installPageTools({context,go,toast}) {
 let panel,input,scope,query,exact,key,hits=[],index=0,limit=80,selected='',summary,scrollFrame;
 const root=()=>document.querySelector('.record-peek .editor')||document.querySelector('.main-scroll .editor:not(.peek-background *)');
 function selectionText(){
  const editor=root(),field=document.activeElement;
  if(!editor)return '';
  if(editor.contains(field)&&field.matches('textarea'))return field.value.slice(field.selectionStart,field.selectionEnd);
  const range=window.getSelection();
  return range&&editor.contains(range.anchorNode)&&editor.contains(range.focusNode)?range.toString():'';
 }
 function close(){
  panel?.remove();panel=input=null;
  document.querySelectorAll('.page-hit').forEach(n=>n.classList.remove('page-hit'));
  hits=[];selected='';key=null;
 }
 function metrics(text) {
  const {characters,words,minutes}=measureWriting(text);
  return `${words} ${t('writingUnits')} · ${characters} ${t('writingChars')} · ${minutes} ${t('writingMinutes')}`;
 }
 function draw(){
  if(!panel)return;
  panel.querySelector('[data-count]').textContent=hits.length?`${index+1} / ${hits.length} ${t('foundBlocks')}`:t('noPageMatch');
  for(const button of panel.querySelectorAll('[data-step]'))button.disabled=!hits.length;
  const results=panel.querySelector('.finder-results'),y=results.scrollTop;
  results.innerHTML=hits.slice(0,limit).map((b,i)=>`<button type="button" data-hit="${i}" aria-current="${i===index}" style="--level:${scope==='heading'?Number(b.type[1])-1:0}"><small>${e(t(b.type))}</small><span>${resultExcerpt(b.text,query,exact)}</span></button>`).join('')+
   (hits.length>limit?`<button type="button" data-next-list>${t('morePageHits')}</button>`:'');
  results.scrollTop=y;
  panel.querySelector('[data-metrics]').textContent=selected?`${t('selectedWriting')} · ${metrics(selected)}`:summary;
 }
 function highlight(){
  document.querySelectorAll('.page-hit').forEach(n=>n.classList.remove('page-hit'));
  if(!hits[index])return;
  const node=go(hits[index].id);
  node?.classList.add('page-hit');
 }
 function choose(i){
  if(!hits.length||!panel)return;
  index=(i+hits.length)%hits.length;limit=Math.max(limit,index+1);
  draw();
  panel.querySelector('[aria-current=true]')?.scrollIntoView({block:'nearest'});
  highlight();
 }
 function search(){
  const ctx=context();
  if(!ctx||ctx.key!==key){close();return;}
  index=0;limit=80;query=input.value;
  hits=findBlocks(ctx.blocks,query,scope,exact);
  panel.querySelector('.finder-results').scrollTop=0;
  draw();
  if(query.trim())highlight();
  else document.querySelectorAll('.page-hit').forEach(n=>n.classList.remove('page-hit'));
 }
 function update(){
  if(!panel)return;
  const ctx=context();
  if(!ctx||ctx.key!==key){close();return;}
  summary=metrics(ctx.blocks.map(b=>b.text).join('\n'));
  const previous=hits[index]?.id;
  hits=findBlocks(ctx.blocks,query,scope,exact);
  index=Math.max(0,hits.findIndex(b=>b.id===previous));
  draw();
 }
 function open(){
  const ctx=context();
  if(!ctx||!root())return;
  if(panel&&key===ctx.key){input.focus();input.select();return;}
  close();
  key=ctx.key;scope='all';exact=false;query='';limit=80;
  selected=selectionText();
  panel=document.createElement('section');
  panel.className='page-finder';
  panel.setAttribute('aria-label',t('findPage'));
  panel.innerHTML=`<div class="finder-bar">${icon('search',16)}<input type="search" autocomplete="off" maxlength="256" placeholder="${t('findPageHint')}" aria-label="${t('findPage')}"><button data-exact aria-label="${t('matchCase')}" title="${t('matchCase')}" aria-pressed="false">Aa</button><button data-step="-1" aria-label="${t('previousMatch')}">${icon('up')}</button><button data-step="1" aria-label="${t('nextMatch')}">${icon('down')}</button><button data-exit aria-label="${t('close')}">${icon('close')}</button></div>
   <div class="finder-filters">${['all','heading','todo'].map((s,i)=>`<button data-scope="${s}" aria-pressed="${i===0}">${t(['findAll','outline','findTodos'][i])}</button>`).join('')}<span role="status" data-count></span></div>
   <div class="finder-results"></div><footer data-metrics title="${t('writingRule')}"></footer>`;
  document.body.append(panel);
  input=panel.querySelector('input');
  input.oninput=event=>{if(!event.isComposing)search();};
  input.oncompositionend=search;
  input.onkeydown=event=>{
   if(event.isComposing||event.keyCode===229)return;
   if(['Enter','ArrowUp','ArrowDown'].includes(event.key)){
    event.preventDefault();
    choose(index+((event.shiftKey||event.key==='ArrowUp')?-1:1));
   }
  };
  panel.onclick=event=>{
   const btn=event.target.closest('button');if(!btn)return;
   if(btn.hasAttribute('data-exit')){close();return;}
   if(btn.dataset.scope){
    scope=btn.dataset.scope;
    for(const b of panel.querySelectorAll('[data-scope]'))b.setAttribute('aria-pressed',String(b===btn));
    search();
   }else if(btn.hasAttribute('data-exact')){
    exact=!exact;btn.setAttribute('aria-pressed',String(exact));search();
   }else if(btn.hasAttribute('data-hit')){
    choose(Number(btn.dataset.hit));
    if(innerWidth<760)close();
   }else if(btn.dataset.step)choose(index+Number(btn.dataset.step));
   else if(btn.hasAttribute('data-next-list')){limit+=80;draw();}
  };
  update();input.focus({preventScroll:true});
 }
 document.addEventListener('keydown',event=>{
  if(event.isComposing||event.keyCode===229||event.defaultPrevented||document.querySelector('.modal,.clip-panel[open]'))return;
  if((event.metaKey||event.ctrlKey)&&!event.altKey&&!event.shiftKey&&event.key.toLowerCase()==='f'&&root()){
   event.preventDefault();open();
  }else if(panel&&event.key==='Escape'){event.preventDefault();close();}
 },true);
 document.addEventListener('selectionchange',()=>{
  if(!panel||panel.contains(document.activeElement))return;
  const value=selectionText();
  if(value!==selected){selected=value;draw();}
 });
 document.addEventListener('scroll',event=>{
  const scroll=event.target;
  if(!scroll.matches?.('.main-scroll,.record-peek-scroll')||scrollFrame)return;
  const aside=scroll.querySelector('.details-open .document-aside');
  if(!aside)return;
  scrollFrame=requestAnimationFrame(()=>{
   scrollFrame=null;
   const top=scroll.getBoundingClientRect().top+65;
   const heads=[...scroll.querySelectorAll('.block:is(.block-h1,.block-h2,.block-h3,.block-h4,.block-h5,.block-h6)')].filter(h=>h.getClientRects().length);
   const current=heads.filter(h=>h.getBoundingClientRect().top<=top).at(-1)??heads[0];
   for(const btn of aside.querySelectorAll('[data-action=scrollBlock]'))btn.setAttribute('aria-current',String(btn.dataset.id===current?.dataset.blockId));
  });
 },true);
 async function copyCode(id){
  const value=codeText(context()?.blocks||[],id);
  if(value===null||!value){toast(t('emptyCode'),true);return;}
  try{await navigator.clipboard.writeText(value);toast(t('codeCopied'));}
  catch{toast(t('codeCopyFailed'),true);}
 }
 return {open,update,close,copyCode};
}
