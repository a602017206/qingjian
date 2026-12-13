import {uid} from './text.mjs';
import {t} from './i18n.mjs';

export const emptyClips=()=>({
 version:1,items:[],boards:[],stack:[],stackActive:false,stackShortcut:false,days:30,
 capture:false,pausedUntil:0,excluded:'',shortcuts:false,direct:false
});
const size=item=>item.text.length*2+(item.image?.length||0)+(item.rtf?.length||0);
const tooLarge=()=>new Error(t('clipSize'));
const missing=()=>new Error(t('clipMissing'));
const checkSize=item=>{
 if(item.text.length>1024*1024||size(item)>12*1024*1024)throw tooLarge();
 if(item.image&&(!/^data:image\/(png|jpeg|webp|gif);base64,/.test(item.image)||!/^[a-z0-9+/]+=*$/i.test(item.image.split(',')[1])))throw new Error(t('clipInvalid'));
};
const kind=({image,text,file})=>image?'image':file?'file':/^https?:\/\/\S+$/i.test(text.trim())?'link':/^#(?:[\da-f]{3}|[\da-f]{6}|[\da-f]{8})$/i.test(text.trim())?'color':'text';
export const paused=s=>s.pausedUntil>Date.now();
function excluded(s,input){
 const source=[input.source,input.bundle].join(' ').toLowerCase();
 const ignored=s.excluded.toLowerCase().split(/[,，\n]/).map(v=>v.trim()).filter(Boolean);
 return input.confidential||ignored.some(name=>source.includes(name))
  ||/1password|bitwarden|keepass|dashlane|lastpass|com\.apple\.passwords/.test(source)
  ||/-----BEGIN [\w ]*PRIVATE KEY-----|(?:gh[pousr]_|github_pat_|sk-)[\w-]{20,}|(?:password|token|密码)\s*[:=]\s*\S+/i.test(input.text||'');
}
function cleanup(s){
 s.items=s.items.filter(i=>i.history||i.board);
 const ids=new Set(s.items.map(i=>i.id));
 s.stack=s.stack.filter(id=>ids.has(id));
}
export function pruneClips(s,now=Date.now(),clear=false){
 let count=0,bytes=0;
 for(const item of s.items){
  if(!item.history)continue;
  if(clear||s.days&&item.time<now-s.days*86400000||++count>500||(bytes+=size(item))>48*1024*1024)item.history=false;
 }
 cleanup(s);
}
export function addClip(s,input,now=Date.now(),auto=false){
 if(auto&&(!s.capture||s.pausedUntil>now||excluded(s,input)))return null;
 const text=String(input.text||''),image=input.image||'';
 if(!text.trim()&&!image)throw new Error(t('clipEmpty'));
 const data={text,image,rtf:input.rtf||'',file:!!input.file};
 checkSize(data);
 if(data.file&&Array.isArray(input.files)&&input.files.every(p=>typeof p==='string'&&p.startsWith('/'))&&input.files.join('\n')===text)data.files=[...input.files];
 const type=kind(data),index=s.items.findIndex(i=>i.type===type&&(image?i.image===image:i.text===text));
 const previous=index<0?null:s.items[index];
 if(image&&previous?.text&&!text)data.text=previous.text;
 if(previous&&input.change&&input.change===previous.change)return null;
 const item={id:previous?.id||uid(),title:String(input.title||previous?.title||'').slice(0,120),
  board:previous?.board||'',order:previous?.order||0,source:String(input.source||t('clipManual')).slice(0,120),
  time:now,history:true,change:input.change||'',type,...data};
 if(previous)s.items.splice(index,1);
 s.items.unshift(item);
 if(s.stackActive)queueClips(s,[item.id]);
 pruneClips(s,now);
 return item;
}
export function editClip(s,id,patch){
 const item=s.items.find(i=>i.id===id);
 if(!item)throw missing();
 const edited={...item,title:String(patch.title??item.title).trim().slice(0,120)};
 if(patch.text!==undefined&&patch.text!==item.text){
  if(!item.image&&!patch.text.trim())throw new Error(t('clipEmpty'));
  edited.text=patch.text;edited.rtf='';edited.file=false;edited.files=undefined;
 }
 if(patch.image)edited.image=patch.image;
 checkSize(edited);edited.type=kind(edited);
 Object.assign(item,edited);
}
export function updateBoard(s,{id,name,color}){
 name=name.trim();
 if(!name||name.length>40||s.boards.some(b=>b.id!==id&&b.name===name)||!/^#[a-f\d]{6}$/i.test(color))throw new Error(t('clipBoardError'));
 const board={id:id||uid(),name,color};
 if(id){
  const old=s.boards.find(b=>b.id===id);
  if(!old)throw missing();
  Object.assign(old,board);
 }else s.boards.push(board);
 return board;
}
export function removeBoard(s,id){
 s.boards=s.boards.filter(b=>b.id!==id);
 for(const item of s.items)if(item.board===id)item.board='';
 cleanup(s);
}
export function pinClips(s,ids,board,before=''){
 if(board&&!s.boards.some(b=>b.id===board))throw missing();
 const items=ids.map(id=>s.items.find(i=>i.id===id));
 if(items.some(i=>!i))throw missing();
 if(board){
  const list=clipResults(s,{board}).filter(i=>!ids.includes(i.id)),index=list.findIndex(i=>i.id===before);
  list.splice(index<0?list.length:index,0,...items);
  list.forEach((i,index)=>{i.board=board;i.order=index;});
 }else for(const item of items)item.board='';
 cleanup(s);
}
export function deleteClips(s,ids){
 s.items=s.items.filter(i=>!ids.includes(i.id));cleanup(s);
}
export function queueClips(s,ids){
 if(ids.some(id=>!s.items.some(i=>i.id===id)))throw missing();
 if(s.stack.length+ids.length>1000)throw new Error(t('clipStackFull'));
 s.stack.push(...ids);
}
export function stackHead(s){
 return s.stackActive&&s.stackShortcut&&!paused(s)?s.items.find(i=>i.id===s.stack[0])||null:null;
}
export function consumeClip(s,id){
 if(!id||s.stack[0]!==id)return false;
 s.stack.shift();return true;
}
export function clipResults(s,{q='',type='',source='',after=0,before=Infinity,board=''}={}){
 const words=q.toLowerCase().trim().split(/\s+/).filter(Boolean);
 const filtered=!!(words.length||type||source||after||before!==Infinity);
 const result=s.items.filter(i=>(filtered|| (board?i.board===board:i.history))&&(!type||i.type===type)&&(!source||i.source===source)
  &&i.time>=after&&i.time<=before&&(!words.length||words.every(word=>[i.text,i.title,i.source].some(v=>v.toLowerCase().includes(word)))));
 return board&&!filtered?result.sort((a,b)=>a.order-b.order):result;
}
