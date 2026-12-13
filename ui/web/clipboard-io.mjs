import {invoke,isTauri} from '@tauri-apps/api/core';
import {listen} from '@tauri-apps/api/event';
import {t} from './i18n.mjs';

async function native(input){
 let result;
 try{result=await invoke('clip_native',{input});}catch{throw new Error(t('clipInvalid'));}
 if(result.error)throw new Error(t(result.error));
 return result;
}
export async function clipboardEnvironment(){
 if(isTauri())try{return {...await invoke('clip_environment'),desktop:true};}catch{}
 return {};
}
export function fileImage(blob){
 if(!['image/png','image/jpeg','image/gif','image/webp'].includes(blob.type))throw new Error(t('clipInvalid'));
 if(blob.size>9*1024*1024)throw new Error(t('clipSize'));
 return new Promise((resolve,reject)=>{
  const reader=new FileReader();
  reader.onerror=()=>reject(new Error(t('clipReadError')));
  reader.onload=()=>resolve({image:reader.result});
  reader.readAsDataURL(blob);
 });
}
async function canvasImage(item,rotate=false){
 const image=new Image();
 image.src=item.image;await image.decode();
 if(image.width*image.height>32*1024*1024)throw new Error(t('clipSize'));
 const canvas=document.createElement('canvas');
 canvas.width=rotate?image.height:image.width;
 canvas.height=rotate?image.width:image.height;
 const ctx=canvas.getContext('2d');
 if(rotate){ctx.translate(canvas.width,0);ctx.rotate(Math.PI/2);}
 ctx.drawImage(image,0,0);
 return canvas;
}
export const rotateImage=async item=>(await canvasImage(item,true)).toDataURL();
export const recognizeImage=async item=>(await native({action:'ocr',image:item.image})).text;
export async function readClip(env){
 if(env.mac)return native({action:'read'});
 try{
  if(navigator.clipboard?.read){
   for(const data of await navigator.clipboard.read()){
    if(data.types.includes('image/png'))return fileImage(await data.getType('image/png'));
    if(data.types.includes('text/plain'))return {text:await (await data.getType('text/plain')).text()};
   }
  }else return {text:await navigator.clipboard.readText()};
 }catch{}
 throw new Error(t('clipReadError'));
}
export async function writeClips(env,items,{plain=false,direct=false}={}){
 const item=items[0],image=items.some(i=>i.image);
 if(image&&items.length>1&&!plain)throw new Error(t('clipMixed'));
 if(plain&&items.some(i=>!i.text))throw new Error(t('clipNoText'));
 const text=items.map(i=>i.text).join('\n');
 if(env.mac)return native({action:'write',text,files:!plain&&items.every(i=>i.files?.length)?items.flatMap(i=>i.files):[],image:!plain&&item.image||'',rtf:!plain&&items.length===1&&item.rtf||'',direct});
 try{
  if(image&&!plain){
   const png=canvasImage(item).then(canvas=>new Promise((resolve,reject)=>canvas.toBlob(blob=>blob?resolve(blob):reject(),'image/png')));
   await navigator.clipboard.write([new ClipboardItem({'image/png':png})]);
  }else await navigator.clipboard.writeText(text);
  return {};
 }catch{throw new Error(t('clipWriteError'));}
}
export const dismissClipboard=()=>invoke('clip_dismiss');
export async function launchClipboard(env){
 try{
  if(env.desktop)return await invoke('clip_open',{title:t('app')+' · '+t('clipboard')});
  if(isTauri())throw new Error();
  const win=window.open(new URL('clipboard.html',location.href),'qingjian-clips','popup,width=1130,height=440');
  if(!win)throw new Error();
  win.focus();
 }catch{throw new Error(t('clipWindowError'));}
}
export async function watchClipboard(env,{onCapture,onShortcut,onMenu,onConsume,onError}){
 if(!env.primary)return ()=>{};
 await listen('qingjian-clip-menu',onMenu);
 if(!env.mac)return ()=>{};
 let previous='',previousHead='';
 await listen('qingjian-clip',({payload})=>{
  if(payload.error)onError(new Error(t(payload.error)));
  else if(payload.consumed){previousHead=null;onConsume(payload.consumed);}
  else if(payload.hotkey)onShortcut(payload.hotkey);
  else onCapture(payload);
 });
 return (capture,shortcuts,head,excluded)=>{
  const signature=head?JSON.stringify([head.id,head.time,head.text,head.image,head.rtf,head.files]):'';
  if(previousHead!==signature){
   previousHead=signature;
   native({action:'stack',head}).catch(error=>{previousHead='';onError(error);});
  }
  const latest=JSON.stringify([capture,shortcuts,excluded]);
  if(previous===latest)return;
  previous=latest;
  native({action:'watch',capture,shortcuts,excluded}).catch(error=>{onError(error);});
 };
}
