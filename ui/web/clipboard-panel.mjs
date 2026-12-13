import {isTauri} from '@tauri-apps/api/core';
import {escapeHTML as e} from './text.mjs';
import {icon} from './icons.mjs';
import {t} from './i18n.mjs';
import {openExternal} from './api.mjs';
import {createClipStore} from './clipboard-store.mjs';
import {emptyClips,addClip,editClip,pruneClips,clipResults,updateBoard,pinClips,removeBoard,deleteClips,paused,queueClips,consumeClip,stackHead} from './clipboard-model.mjs';
import {clipboardEnvironment,watchClipboard,readClip,writeClips,rotateImage,recognizeImage,launchClipboard,dismissClipboard,fileImage} from './clipboard-io.mjs';
import {action,shell,tabs,status,filters,footer,card,settings,preview,when,dialogFrame,stackList} from './clipboard-view.mjs';

const emptyFilter=()=>({q:'',type:'',source:'',after:'',before:''});
const dayTime=(day,end=false)=>new Date(day+(end?'T23:59:59.999':'T00:00:00')).getTime();
const editable=el=>el?.closest?.('input,textarea,select,[contenteditable=true]');
export function createClipboard({single=false,enabled=()=>true,insertion=()=>null,toast,disabledMenu}){
 const root=document.createElement(single?'section':'dialog');
 root.className='clip-panel'+(single?' clip-full':'');
 document.body.append(root);
 const find=selector=>root.querySelector(selector);
 let s=emptyClips(),env={},active=false,selected=[],anchor='',board='',filter=emptyFilter(),multi=false,results=[];
 let popup,list,search,watch,insert,timeout,wake,dragged,dialogIds=[],formKey='',running=false,initialized=false;
 const clips=()=>selected.map(id=>s.items.find(i=>i.id===id)).filter(Boolean);
 const filtered=()=>Object.values(filter).some(Boolean);
 function message(value,error=false){
  if(!active){toast(value,error);return;}
  const node=popup?.open?find('.clip-error'):find('.clip-message');
  if(!node)return;
  clearTimeout(timeout);node.textContent=value;node.hidden=false;node.classList.toggle('failed',error);
  timeout=setTimeout(()=>node.hidden=true,error?6000:2200);
 }
 const fail=error=>message(error?.message||t('operationFailed'),true);
 const run=fn=>Promise.resolve().then(fn).catch(fail);
 function configure(){
  const capture=enabled()&&s.capture&&!paused(s);
  watch?.(capture,enabled()&&s.shortcuts,enabled()?stackHead(s):null,s.excluded);
  clearTimeout(wake);
  if(s.pausedUntil>Date.now()&&s.pausedUntil<Number.MAX_SAFE_INTEGER)
   wake=setTimeout(()=>{configure();paint();},Math.min(2147483647,s.pausedUntil-Date.now()+10));
 }
 const store=createClipStore(state=>{
  s=state;configure();
  if(active)paint();
 },fail);
 function drawFooter(){
  find('.clip-foot').innerHTML=footer({count:selected.length,multi,insert:!!insert,direct:single&&env.mac&&s.direct,stack:s.stack.length});
 }
 function mark(scroll=false){
  for(const node of list.querySelectorAll('[data-clip-id]')){
   const on=selected.includes(node.dataset.clipId);
   node.setAttribute('aria-selected',String(on));node.tabIndex=on?0:-1;
   if(scroll&&node.dataset.clipId===selected.at(-1))node.scrollIntoView({block:'nearest',inline:'nearest'});
  }
  drawFooter();
 }
 function paint(reset=false){
  if(!active||!list)return;
  if(!s.boards.some(b=>b.id===board))board='';
  const pos=reset?0:list.scrollLeft;
  results=clipResults(s,{...filter,board,after:filter.after?dayTime(filter.after):0,before:filter.before?dayTime(filter.before,true):Infinity});
  selected=reset?[]:selected.filter(id=>results.some(i=>i.id===id));
  if(!selected.length&&results.length)selected=[results[0].id];
  if(reset||!selected.includes(anchor))anchor=selected[0];
  root.setAttribute('aria-label',t('clipboard'));
  find('.clip-state').innerHTML=status(s);
  find('.clip-nav').innerHTML=tabs(s,board,filtered());
  find('.clip-filters').innerHTML=filters(s,filter);
  find('[data-clip=filters]').setAttribute('aria-pressed',String(!find('.clip-filters').hidden||filtered()));
  list.innerHTML=results.map((item,index)=>card(item,index,selected.includes(item.id),s.boards.find(b=>b.id===item.board))).join('')||
   `<div class="clip-empty">${icon(filtered()?'search':board?'pin':'clipboard',36)}<div><strong>${t(filtered()?'clipNone':board?'clipBoard':'clipStart')}</strong><p>${t(filtered()?'clipSearchHint':board?'clipBoardEmpty':'clipStartHint')}</p></div>${filtered()?action('reset','clipReset'):action('read','clipRead','download',true,'class="clip-primary"')}</div>`;
  list.scrollLeft=pos;
  drawFooter();
 }
 function select(id,extend=false,toggle=false){
  if(extend&&anchor){
   const a=results.findIndex(i=>i.id===anchor),b=results.findIndex(i=>i.id===id);
   selected=results.slice(Math.min(a,b),Math.max(a,b)+1).map(i=>i.id);
   if(a>b)selected.reverse();
  }else{
   selected=toggle?(selected.includes(id)?selected.filter(x=>x!==id):[...selected,id]):[id];
   anchor=id;
  }
  mark(true);
 }
 function switchBoard(id=''){
  filter=emptyFilter();search.value='';board=id;multi=false;paint(true);
  find('.clip-nav [aria-pressed=true]')?.scrollIntoView({block:'nearest',inline:'nearest'});
 }
 function closePopup(){
  if(popup?.open)popup.close();
  formKey='';popup?.replaceChildren();
  list?.focus({preventScroll:true});
 }
 function close(){
  if(!active)return;
  if(popup.open){closePopup();return;}
  if(single){
   if(env.desktop&&!board&&!filtered())run(dismissClipboard);
   switchBoard();return;
  }
  active=false;insert=null;root.close();root.replaceChildren();
 }
 function show(){
  if(!enabled())return disabledMenu?.();
  if(active){if(!popup.open)list.focus({preventScroll:true});return;}
  active=true;insert=insertion();
  root.innerHTML=shell({single,allowWindow:!single&&(!isTauri()||env.desktop)});
  popup=find('.clip-popup');list=find('.clip-list');search=find('.clip-search input');
  popup.oncancel=event=>{event.preventDefault();closePopup();};
  popup.onclick=event=>{if(event.target===popup)closePopup();};
  list.addEventListener('wheel',event=>{
   if(Math.abs(event.deltaX)<Math.abs(event.deltaY)&&list.scrollWidth>list.clientWidth){
    list.scrollLeft+=event.deltaY;event.preventDefault();
   }
  },{passive:false});
  search.oninput=()=>{filter.q=search.value;paint(true);};
  find('.clip-filters').onchange=event=>{filter[event.target.name]=event.target.value;paint(true);};
  if(!single){
   root.showModal();
   const handle=find('.clip-resize');
   handle.onpointerdown=event=>handle.setPointerCapture(event.pointerId);
   handle.onpointermove=event=>{
    if(handle.hasPointerCapture(event.pointerId))root.style.height=Math.min(innerHeight-16,Math.max(264,innerHeight-event.clientY+5))+'px';
   };
  }
  switchBoard();list.focus({preventScroll:true});
  if(initialized)store.prune();
 }
 function dialog(key,body,submit='',apply=null,danger=false){
  formKey=key;dialogIds=[...selected];
  popup.innerHTML=dialogFrame(key,body,submit,danger);
  const form=find('.clip-popup form');
  form.onsubmit=event=>{
   event.preventDefault();if(!apply||running)return;
   running=true;
   run(async()=>{try{await apply(Object.fromEntries(new FormData(form)));if(form.isConnected)closePopup();}finally{running=false;}});
  };
  if(!popup.open)popup.showModal();
  (form.querySelector('[autofocus],input:not([type=checkbox]),textarea')||form.querySelector('button'))?.focus();
 }
 const confirm=(key,hint,apply)=>dialog(key,`<p>${t(hint)}</p>`,key,apply,true);
 function edit(item){
  const id=item?.id;
  dialog(id?'clipEdit':'clipNew',`<label>${t('clipTitle')}<input name="title" maxlength="120" value="${e(item?.title)}"></label>
  ${item?.image?preview(item):''}<label>${t('clipBody')}<textarea name="text" rows="6" autofocus ${item?.image?'':'required'}>${e(item?.text)}</textarea></label>`,'save',async data=>{
   const saved=await store.update(state=>{
    if(id){
     const current=state.items.find(i=>i.id===id);
     if(!current||current.text!==item.text||current.title!==item.title||current.image!==item.image)throw new Error(t('clipMissing'));
     editClip(state,id,data);return id;
    }
    const created=addClip(state,data);
    if(board&&!filtered())pinClips(state,[created.id],board);
    return created.id;
   });
   if(!id&&filtered())switchBoard();
   if(results.some(i=>i.id===saved))select(saved);
  });
  find('.clip-popup textarea').focus();
 }
 function editBoard(b){
  dialog(b?'clipBoardEdit':'clipAddBoard',`<label>${t('clipBoardName')}<input required name="name" maxlength="40" value="${e(b?.name)}"></label>
   <label>${t('clip_color')}<input type="color" name="color" value="${b?.color||'#476ac4'}"></label>
   ${b?action('boardDelete','clipBoardDelete','trash',true,'class="clip-warn"'):''}`,'save',async data=>{
    const saved=await store.update(state=>updateBoard(state,{id:b?.id,...data}));
    if(formKey==='clipAddBoard'&&popup.dataset.pin==='true')await store.update(state=>pinClips(state,selected,saved.id));
    switchBoard(saved.id);
   });
 }
 function showStack(){
  dialog('clipStack',stackList(s,env));
  for(const input of popup.querySelectorAll('input[type=checkbox]'))input.onchange=()=>run(async()=>{
   await store.update(state=>{state[input.name]=input.checked;if(!state.stackActive&&input.name==='stackActive')state.stackShortcut=false;});
   showStack();
  });
 }
 async function collect(data,auto=false){
  if(!enabled())return;
  const saved=await store.update(state=>addClip(state,data,Date.now(),auto));
  if(!auto&&saved&&active){switchBoard();select(saved.id);message(t('saved'));}
 }
 async function use(items,{plain=false,copy=false,next=false}={}){
  if(!items.length||running)return;
  running=true;
  try{
   const intoNote=!!insert&&!copy;
   if(intoNote){
    if(plain&&items.some(i=>!i.text))throw new Error(t('clipNoText'));
    await insert(items,plain);
   }else{
    const direct=!!(single&&env.mac&&s.direct&&!copy);
    const result=await writeClips(env,items,{plain,direct});
    if(popup.open)closePopup();
    if(result.sent&&env.desktop)await dismissClipboard();
    if(!result.sent)message(t(direct?'clipFallback':'clipCopied'));
   }
   if(next)await store.update(state=>{if(!consumeClip(state,items[0].id))throw new Error(t('clipMissing'));});
   if(popup.open)closePopup();
   if(intoNote)close();
  }finally{running=false;}
 }
 function more(item){
  dialog('more',`<div class="clip-actions">${selected.length===1?action('preview','clipPreview','eye')+action('edit','clipEdit','edit'):''}
   ${action('copy','clipCopy','copy')}${action('plain','clipPlain','text')}${action('pin','clipPin','pin')}${action('enqueue','clipStackAdd','stack')}
   ${selected.length===1&&item?.type==='link'?action('link','clipOpen','arrowUpRight'):''}
   ${action('delete','clipDelete','trash',true,'class="clip-warn"')}</div>`);
 }
 async function act(name,node){
  const ids=popup.open?dialogIds:[...selected];
  const items=ids.map(id=>s.items.find(i=>i.id===id)).filter(Boolean),item=items[0];
  if(popup.open&&['clipPin','clipPreview','more'].includes(formKey)&&name!=='cancel'&&(items.length!==ids.length||selected.join()!==ids.join()))throw new Error(t('clipMissing'));
  switch(name){
   case 'cancel':return closePopup();
   case 'close':return close();
   case 'read':return collect(await readClip(env));
   case 'new':return edit();
   case 'window':return launchClipboard(env);
   case 'privacy':return dialog('clipPrivacy',settings(s,env),'save',values=>store.update(state=>{
    Object.assign(state,{capture:!!values.capture,days:Number(values.days),excluded:values.excluded,pausedUntil:values.capture?state.pausedUntil:0});
    if(env.mac)Object.assign(state,{shortcuts:!!values.shortcuts,direct:!!values.direct});
   }));
   case 'pause':return dialog('clipPause',`<div class="clip-actions">${[5,15,60,0].map(n=>`<button type="button" data-clip="duration" data-time="${n}">${n?n+' '+t('clipMinutes'):t('clipUntil')}</button>`).join('')}</div>`);
   case 'resume':case 'duration':{
    const n=Number(node?.dataset.time);
    await store.update(state=>{state.pausedUntil=name==='resume'?0:n?Date.now()+n*60000:Number.MAX_SAFE_INTEGER;});
    closePopup();return;
   }
   case 'clear':return confirm('clipClear','clipClearHint',()=>store.update(state=>pruneClips(state,Date.now(),true)));
   case 'filters':find('.clip-filters').hidden=!find('.clip-filters').hidden;return paint();
   case 'reset':find('.clip-filters').hidden=true;return switchBoard(board);
   case 'boardEdit':return editBoard(s.boards.find(b=>b.id===board));
   case 'boardNew':popup.dataset.pin=String(formKey==='clipPin');return editBoard();
   case 'boardDelete':return confirm('clipBoardDelete','clipBoardWarning',async()=>{const id=board;await store.update(state=>removeBoard(state,id));switchBoard();});
   case 'stack':return showStack();
   case 'next':return use(s.stack.length?[s.items.find(i=>i.id===s.stack[0])]:[],{next:true});
   case 'remove':case 'up':case 'reverse':case 'stackClear':{
    const index=Number(node.closest('[data-index]')?.dataset.index);
    await store.update(state=>{
     if(state.stack.join()!==s.stack.join())throw new Error(t('clipMissing'));
     if(name==='remove')state.stack.splice(index,1);
     if(name==='up'&&index>0)state.stack.splice(index-1,0,state.stack.splice(index,1)[0]);
     if(name==='reverse')state.stack.reverse();
     if(name==='stackClear')state.stack=[];
    });return showStack();
   }
   case 'multi':multi=!multi;if(!multi)selected=selected.slice(0,1);return mark();
  }
  if(!item)return;
  switch(name){
   case 'more':return more(item);
   case 'edit':return edit(item);
   case 'use':case 'copy':case 'plain':return use(items,{copy:name==='copy',plain:name==='plain'});
   case 'enqueue':await store.update(state=>queueClips(state,ids));closePopup();return message(t('clipStack')+' · '+s.stack.length);
   case 'delete':return confirm('clipDelete','clipDeleteWarning',()=>store.update(state=>deleteClips(state,ids)));
   case 'pin':return dialog('clipPin',`<div class="clip-actions">${s.boards.map(b=>`<button type="button" data-clip="pinOn" data-id="${b.id}" style="--board:${b.color}"><i></i>${e(b.name)}${items.every(i=>i.board===b.id)?icon('check'):''}</button>`).join('')}${action('boardNew','clipAddBoard','plus')}${items.some(i=>i.board)?action('unpin','clipUnpin','close'):''}</div>`);
   case 'pinOn':case 'unpin':{
    const pin=()=>store.update(state=>pinClips(state,ids,node.dataset.id||''));
    if(name==='unpin'&&items.some(i=>!i.history))return confirm('clipUnpin','clipUnpinWarning',pin);
    await pin();return closePopup();
   }
   case 'link':return openExternal(item.text.trim());
   case 'preview':return dialog('clipPreview',`<small>${e(item.source)} · ${e(when(item))}</small><div class="clip-detail">${preview(item,true)}${item.image?e(item.text):''}</div><div class="clip-form-foot">${item.image?action('rotate','clipRotate','restore')+(env.mac?action('ocr','clipOcr','text'):''):''}${action('edit','clipEdit','edit')}${action('copy','clipCopy','copy')}</div>`);
   case 'rotate':case 'ocr':{
    const change=name==='rotate'?{image:await rotateImage(item)}:{text:await recognizeImage(item)};
    await store.update(state=>editClip(state,item.id,change));
    return act('preview');
   }
  }
 }

 root.addEventListener('click',event=>{
  event.stopPropagation();
  if(event.target===root&&!single&&event.clientY<root.getBoundingClientRect().top){close();return;}
  const tab=event.target.closest('[data-board]'),node=event.target.closest('[data-clip]'),card=event.target.closest('[data-clip-id]');
  if(tab)return switchBoard(tab.dataset.board);
  if(card&&(!node||!selected.includes(card.dataset.clipId)))select(card.dataset.clipId,event.shiftKey,event.metaKey||event.ctrlKey||multi);
  if(node)run(()=>act(node.dataset.clip,node));
 });
 root.ondblclick=event=>{if(event.target.closest('[data-clip-id]')&&!event.target.closest('button'))run(()=>use(clips(),{plain:event.shiftKey}));};
 root.oncontextmenu=event=>{
  const card=event.target.closest('[data-clip-id]');
  if(!card)return;
  event.preventDefault();event.stopPropagation();
  if(!selected.includes(card.dataset.clipId))select(card.dataset.clipId);
  more(clips()[0]);
 };
 root.addEventListener('cancel',event=>{event.preventDefault();close();});
 root.ondragstart=event=>{
  const row=event.target.closest('[data-index]'),card=event.target.closest('[data-clip-id]');
  if(row){dragged={index:Number(row.dataset.index)};event.dataTransfer.setData('application/qingjian-stack',row.dataset.index);return;}
  if(!card)return;
  if(!selected.includes(card.dataset.clipId))select(card.dataset.clipId);
  dragged={ids:[...selected]};
  event.dataTransfer.setData('text/plain',clips().map(i=>i.text).join('\n'));
 };
 root.ondragover=event=>{if(!editable(event.target)){event.preventDefault();event.stopPropagation();}};
 root.ondragend=()=>dragged=null;
 root.ondrop=event=>{
  if(editable(event.target))return;
  event.preventDefault();event.stopPropagation();
  const drag=dragged,tab=event.target.closest('[data-board]'),card=event.target.closest('[data-clip-id]'),row=event.target.closest('[data-index]');
  if(drag?.ids){
   if(tab?.dataset.board||board&&card&&!filtered())run(()=>store.update(state=>pinClips(state,drag.ids,tab?.dataset.board||board,card?.dataset.clipId)));
   else if(event.target.closest('[data-clip=stack]'))run(()=>store.update(state=>queueClips(state,drag.ids)));
  }else if(row&&drag?.index!=null){
   run(async()=>{await store.update(state=>{state.stack.splice(Number(row.dataset.index),0,state.stack.splice(drag.index,1)[0]);});showStack();});
  }else if(!popup.open)acceptData(event.dataTransfer);
 };
 function acceptData(data){
  const file=data.files?.[0],text=data.getData('text/plain');
  if(file)run(async()=>collect(await fileImage(file)));
  else if(text)run(()=>collect({text}));
  else return false;
  return true;
 }
 root.onpaste=event=>{
  event.stopPropagation();
  if(!editable(event.target)&&acceptData(event.clipboardData))event.preventDefault();
 };
 function toggleStack(){
  return store.update(state=>{state.stackActive=!state.stackActive;if(!state.stackActive)state.stackShortcut=false;}).then(()=>{if(active&&!popup.open)showStack();});
 }
 root.onkeydown=event=>{
  event.stopPropagation();
  if(event.isComposing||event.keyCode===229)return;
  const key=event.key,cmd=event.metaKey||event.ctrlKey,k=key.toLowerCase();
  const trigger=fn=>{event.preventDefault();run(fn);};
  if(key==='Escape')return trigger(close);
  if(popup?.open){
   if(formKey==='clipPreview'&&key===' ')trigger(closePopup);
   return;
  }
  if(cmd&&k==='f')return trigger(()=>document.activeElement===search?act('filters'):search.focus());
  if(cmd&&k==='n')return trigger(()=>act(event.shiftKey?'boardNew':'new'));
  if(cmd&&k==='t')return trigger(()=>act(!s.capture?'privacy':paused(s)?'resume':'pause'));
  if(cmd&&k==='v'&&event.shiftKey)return trigger(close);
  if(cmd&&k==='c'&&event.shiftKey)return trigger(toggleStack);
  if(cmd&&/^[1-9]$/.test(k)&&results[Number(k)-1])return trigger(()=>use([results[Number(k)-1]],{plain:event.shiftKey}));
  if(event.target===search&&(key==='ArrowDown'||key==='Enter'))return trigger(()=>list.focus());
  if(editable(event.target))return;
  if(cmd&&k==='a')return trigger(()=>{selected=results.map(i=>i.id);mark();});
  if(cmd&&k==='c')return trigger(()=>act('copy'));
  if(cmd&&['e','r'].includes(k))return trigger(()=>act('edit'));
  if(key==='Enter'&&!event.target.closest('button'))return trigger(()=>cmd&&s.stack.length?act('next'):use(clips(),{plain:event.shiftKey}));
  if(key===' '&&!event.target.closest('button'))return trigger(()=>act('preview'));
  if(key==='Backspace'||key==='Delete')return trigger(()=>act('delete'));
  if(key==='ArrowLeft'||key==='ArrowRight'){
   const delta=key==='ArrowLeft'?-1:1;
   if(cmd){
    const boards=['',...s.boards.map(b=>b.id)];
    return trigger(()=>switchBoard(boards[(boards.indexOf(board)+delta+boards.length)%boards.length]));
   }
   const i=results.findIndex(item=>item.id===selected.at(-1));
   if(results[i+delta])return trigger(()=>{select(results[i+delta].id,event.shiftKey);list.focus({preventScroll:true});});
  }
  if(!cmd&&!event.altKey&&key.length===1&&key!==' ')trigger(()=>{search.focus();filter.q=search.value+=key;paint(true);});
 };
 function copySelection(event){
  if(env.mac||!enabled()||!s.capture||paused(s)||!event.isTrusted||root.contains(event.target)||event.defaultPrevented)return;
  const el=event.target;
  if(el.closest?.('input[type=password],#auth-form,#repo-form,#modal-root,[autocomplete=one-time-code],[data-private]'))return;
  const text=el.matches?.('textarea,input')?el.value.slice(el.selectionStart,el.selectionEnd):String(window.getSelection());
  if(text)run(()=>collect({text,source:t('app')},true));
 }
 async function start(){
  if(initialized)return;
  initialized=true;env=await clipboardEnvironment();
  const onShortcut=key=>run(async()=>{
   if(!enabled())return;
   if(key==='stack'||key==='localStack')await toggleStack();
   if(key==='external'||key==='stack'){await launchClipboard(env);return;}
   if(active&&key==='local')close();else show();
  });
  if(env.mac&&env.primary)await store.update(state=>{if(!state.stackShortcut)return null;state.stackShortcut=false;}).catch(fail);
  const onConsume=id=>run(async()=>{
   await store.update(state=>{
    if(!consumeClip(state,id))throw new Error(t('clipMissing'));
    if(!state.stack.length)state.stackShortcut=false;
   });
   if(formKey==='clipStack')showStack();
  });
  watch=await watchClipboard(env,{onConsume,onCapture:data=>run(()=>collect(data,true)),onShortcut,onMenu:show,onError:error=>{if(error.message===t('clipStackDenied'))store.update(state=>{state.stackShortcut=false;}).catch(fail);fail(error);}});
  if(!env.mac){
   document.addEventListener('copy',copySelection);
   document.addEventListener('cut',copySelection);
  }
  if(!single)window.addEventListener('keydown',event=>{
   if(!enabled()||active||event.isComposing||!event.shiftKey||!(event.metaKey||event.ctrlKey)||document.querySelector('#modal-root .modal'))return;
   const key=event.key.toLowerCase();
   if(!['v','c'].includes(key))return;
   event.preventDefault();event.stopPropagation();
   show();if(key==='c')run(toggleStack);
  },true);
  if(single)show();
  if(enabled())await store.prune();
  setInterval(()=>{if(enabled()&&s.items.length)store.prune();},3600000);
  window.addEventListener('focus',()=>{if(enabled())store.reload();});
 }
 function refresh(){
  if(!enabled()&&active){closePopup();close();}
  configure();
  if(enabled())store.reload();
 }
 return {show,start,refresh,idle:store.idle,active:()=>active,editing:()=>!!(active&&popup?.open&&popup.querySelector('input,textarea,select')),command:action=>{
  if(!active)show();if(action==='search')search?.focus();if(action==='new'&&!popup.open)edit();
 }};
}
