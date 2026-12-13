import {emptyClips,pruneClips} from './clipboard-model.mjs';
import {t} from './i18n.mjs';

// 同一来源的窗口共享一笔读写事务，避免用旧列表覆盖其他窗口的新剪贴。
export function createClipStore(onChange,onError){
 let connection,channel,lastWrite=Promise.resolve();
 const key='qingjian-clipboard-v1';
 function open(){
  if(!connection)connection=new Promise((resolve,reject)=>{
   const request=indexedDB.open(key,1);
   request.onupgradeneeded=()=>request.result.createObjectStore('local');
   request.onerror=()=>reject(new Error(t('clipStorage')));
   request.onsuccess=()=>resolve(request.result);
  }).catch(error=>{connection=null;throw error;});
  return connection;
 }
 async function transaction(change){
  const db=await open();
  return new Promise((resolve,reject)=>{
   let state,result,error,written=false;
   const tx=db.transaction('local',change?'readwrite':'readonly');
   const store=tx.objectStore('local'),request=store.get('history');
   request.onsuccess=()=>{
    try{
     state=request.result??emptyClips();
     if(state.version!==1)throw new Error(t('clipStorage'));
     if(change){
      result=change(state);
      if(result!==null){pruneClips(state);store.put(state,'history');written=true;}
     }
    }catch(reason){error=reason;tx.abort();}
   };
   tx.onabort=()=>reject(error||new Error(t('clipStorage')));
   tx.oncomplete=()=>{
    if(written){if(channel)channel.postMessage('changed');else try{localStorage.setItem(key,String(Date.now()));}catch{}}
    resolve(result);
    onChange(state);
   };
  });
 }
 const reload=()=>transaction().catch(onError);
 if(globalThis.BroadcastChannel){
  channel=new BroadcastChannel(key);
  channel.onmessage=reload;
 }else window.addEventListener('storage',event=>{if(event.key===key)reload();});
 const update=change=>{
  const operation=transaction(change);
  lastWrite=operation.catch(()=>{});
  return operation;
 };
 const prune=()=>update(s=>{
  const count=s.items.length,history=s.items.filter(i=>i.history).length;
  pruneClips(s);
  if(count===s.items.length&&history===s.items.filter(i=>i.history).length)return null;
 }).catch(onError);
 return {update,prune,reload,idle:()=>lastWrite};
}
