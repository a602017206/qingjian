import {escapeHTML as e} from './text.mjs';
import {t} from './i18n.mjs';
import {icon} from './icons.mjs';
import {paused} from './clipboard-model.mjs';

export const action=(name,key,glyph='',label=true,attrs='')=>`<button type="button" data-clip="${name}" title="${e(t(key))}" aria-label="${e(t(key))}" ${attrs}>${glyph?icon(glyph,17):''}${label?`<span>${e(t(key))}</span>`:''}</button>`;
const glyphs={text:'text',link:'link',file:'folder',image:'image',color:'palette'};
const hues={text:'#436cc4',link:'#168675',image:'#8b58b0',color:'#bb6233',file:'#457c9c'};
const option=(v,label,selected)=>`<option value="${e(v)}" ${v===selected?'selected':''}>${e(label)}</option>`;
export const when=item=>new Date(item.time).toLocaleString(document.documentElement.lang,{month:'short',day:'numeric',hour:'2-digit',minute:'2-digit'});
export const clipName=item=>item.title||t('clip_'+item.type);
export function preview(item,full=false){
 if(item.image)return `<img src="${e(item.image)}" alt="${e(clipName(item))}" loading="lazy" draggable="false">`;
 const body=e(full?item.text:item.text.slice(0,400));
 if(item.type==='color')return `<i class="clip-swatch" style="background:${e(item.text.trim())}"></i><code>${body}</code>`;
 if(item.type==='link'){
  let host;try{host=new URL(item.text).hostname;}catch{}
  if(host)return `<strong>${e(host)}</strong><div>${body}</div>`;
 }
 return `<div>${body}</div>`;
}
export function card(item,index,selected,board){
 return `<article role="option" aria-selected="${selected}" tabindex="${selected?0:-1}" draggable="true" data-clip-id="${item.id}" class="clip-card" style="--clip-color:${hues[item.type]}">
 <div class="clip-band">${icon(glyphs[item.type],19)}<div><strong>${e(clipName(item))}</strong><small>${e(item.source)} · ${e(when(item))}</small></div>${index<9?`<kbd>${index+1}</kbd>`:''}</div>
 <div class="clip-content clip-${item.type}">${preview(item)}</div>
 <div class="clip-meta">${board?`<span style="--board:${board.color}"><i></i>${e(board.name)}</span>`:`<span>${item.image?''+item.image.slice(11,item.image.indexOf(';')).toUpperCase()+' · '+Math.ceil(item.image.length*0.75/1024)+' KiB':item.file?t('clipFileHint'):item.text.length+' '+t('clipChars')}</span>`}${action('more','more','dots',false)}</div></article>`;
}
export function shell({single,allowWindow}){
 return `${single?'':`<div class="clip-resize" title="${t('clipResize')}"></div>`}
 <div class="clip-head">
 <div class="clip-brand">${icon('clipboard',21)}<strong>${t('clipboard')}</strong></div>
 <label class="clip-search">${icon('search',17)}<input type="search" aria-label="${t('clipSearch')}" placeholder="${t('clipSearch')}" autocomplete="off" spellcheck="false"></label>
 ${action('filters','clipFilter','filter',false)}
 <div class="clip-spacer"></div>
 <span class="clip-state"></span>
 ${action('read','clipRead','download') }${action('new','clipNew','plus')}
 ${allowWindow?action('window','clipWindow','window',false):''}${action('privacy','clipPrivacy','settings',false)}
 ${single?'':action('close','close','close',false)}
 </div>
 <div class="clip-filters" hidden></div>
 <div class="clip-nav"></div><div class="clip-list" role="listbox" aria-multiselectable="true" aria-label="${t('clipHistory')}" tabindex="0"></div>
 <div class="clip-foot"></div>
 <div class="clip-message" role="status" hidden></div>
 <dialog class="clip-popup"></dialog>`;
}
export function tabs(s,board,filtered){
 const name=s.boards.find(b=>b.id===board);
 return `<button data-board="" aria-pressed="${!board&&!filtered}">${icon('clock',16)}${t('clipHistory')}</button>
 ${s.boards.map(b=>`<button data-board="${b.id}" aria-pressed="${board===b.id&&!filtered}" style="--board:${b.color}"><i></i>${e(b.name)}</button>`).join('')}
 ${action('boardNew','clipAddBoard','plus',false)}${name&&!filtered?action('boardEdit','clipBoardEdit','edit',false):''}
 ${filtered?`<small>${t('clipMatch')}</small>`:''}<div class="clip-spacer"></div>
 <button data-clip="stack" aria-pressed="${s.stackActive}">${icon('stack',16)}${t('clipStack')}<b>${s.stack.length}</b></button>`;
}
export function status(s){
 const key=!s.capture?'clipOff':paused(s)?'clipPaused':'clipOn';
 return action(!s.capture?'privacy':paused(s)?'resume':'pause',key,!s.capture?'edit':paused(s)?'play':'pause',true,`class="${key}"`);
}
export function filters(s,filter){
 return `<select name="type" aria-label="${t('clipTypes')}">${option('',t('clipTypes'))}${Object.keys(glyphs).map(type=>option(type,t('clip_'+type),filter.type)).join('')}</select>
 <select name="source" aria-label="${t('clipSources')}">${option('',t('clipSources'))}${[...new Set([...s.items.map(i=>i.source),filter.source].filter(Boolean))].map(v=>option(v,v,filter.source)).join('')}</select>
 <input type="date" name="after" aria-label="${t('clipAfter')}" value="${e(filter.after)}"> – <input type="date" name="before" aria-label="${t('clipBefore')}" value="${e(filter.before)}">
 ${action('reset','clipReset','close')}`;
}
export function footer({count,multi,insert,direct,stack}){
 return `${count?`${action('multi','clipSelectMore','check',true,`aria-pressed="${multi}"`)}
 ${count>1?`<small>${t('clipSelected')} ${count}</small>`:action('preview','clipPreview','eye')}
 ${action('pin','clipPin','pin')}${action('enqueue','clipStackAdd','stack')}${action('more','more','dots',false)}`:''}
 <div class="clip-spacer"></div><small class="clip-tip">${count?t('clipTip'):t('clipLocal')}</small>
 ${stack?action('next','clipNext','play'):''}
 ${count?`${insert||direct?action('copy','clipCopy','copy'):''}${action('use',insert?'clipInsert':direct?'clipPaste':'clipCopy',insert?'arrow':'copy',true,'class="clip-primary"')}`:''}`;
}
export function dialogFrame(key,body,submit='',danger=false){
 return `<div class="clip-popup-head"><strong>${t(key)}</strong>${action('cancel','close','close',false)}</div>
 <form>${body}<p class="clip-error" role="alert" hidden></p>${submit?`<div class="clip-form-foot">${action('cancel','cancel')}<button type="submit" class="${danger?'clip-danger':'clip-primary'}">${t(submit)}</button></div>`:''}</form>`;
}
export function settings(s,env){
 const check=(key,label)=>`<label class="clip-toggle"><input type="checkbox" name="${key}" ${s[key]?'checked':''}>${t(label)}</label>`;
 return `<p>${t('clipLocal')}</p>${check('capture','clipCapture')}<small>${t(env.mac?'clipSystem':'clipBrowser')}</small>
 ${env.mac?check('shortcuts','clipKeys')+check('direct','clipDirect'):''}
 <label>${t('clipExclude')}<input name="excluded" maxlength="512" value="${e(s.excluded)}"></label>
 <label>${t('clipDays')}<select name="days">${[1,7,14,30,90,365,0].map(v=>option(v,v?v+' '+t('clipDay'):t('clipForever'),s.days)).join('')}</select></label>
 <small>${t('clipLimits')}</small>
 <div class="clip-form-foot">${s.capture?action(paused(s)?'resume':'pause',paused(s)?'clipResume':'clipPause'):''}${action('clear','clipClear','trash',true,'class="clip-warn"')}</div>`;
}
export function stackList(s,env){
 return `<label class="clip-toggle"><input type="checkbox" name="stackActive" ${s.stackActive?'checked':''}>${t('clipStackActive')}</label><small>${t('clipStackHint')}</small>${env.mac?`<label class="clip-toggle"><input type="checkbox" name="stackShortcut" ${s.stackShortcut?'checked':''}>${t('clipStackShortcut')}</label><small>${t('clipStackConsent')}</small>`:''}
 <div class="clip-form-foot">${action('reverse','clipReverse','sort')}${action('stackClear','clipStackClear','trash')}${s.stack.length?action('next','clipNext','play',true,'class="clip-primary"'):''}</div>
 ${s.stack.map((id,index)=>{
 const item=s.items.find(i=>i.id===id);
 return `<div class="clip-stack-row" draggable="true" data-index="${index}"><b>${index+1}</b>${item.image?`<img src="${e(item.image)}" alt="">`:''}<span>${e(item.title||item.text.slice(0,100)||clipName(item))}</span>${action('up','moveUp','up',false,index?'':'disabled')}${action('remove','clipRemove','close',false)}</div>`;
 }).join('')}`;
}
