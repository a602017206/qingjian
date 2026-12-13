import {createClipboard} from './clipboard-panel.mjs';
import {setLocale,t} from './i18n.mjs';
import {installMobileViewport} from './mobile-ui.mjs';
import {createDesktopActions} from './desktop-actions.mjs';
import {native,listenDesktopActions,pendingDesktopActions,completeDesktopAction,setDesktopLocale} from './api.mjs';
import {clipboardEnvironment} from './clipboard-io.mjs';

function preferences(){
 let language='zh-CN',theme='system';
 try{language=localStorage.getItem('qingjian:clipLang')||language;theme=localStorage.getItem('qingjian:clipTheme')||theme;}catch{}
 setLocale(language);document.title=t('app')+' · '+t('clipboard');
 document.documentElement.dataset.theme=theme==='system'?matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light':theme;
}
preferences();installMobileViewport();
window.addEventListener('storage',event=>{if(['qingjian:clipLang','qingjian:clipTheme'].includes(event.key))preferences();});
const toast=message=>document.querySelector('#toast-root').textContent=message;
const clipboard=createClipboard({single:true,toast});
clipboard.start().catch(error=>toast(error.message));
if(native())clipboardEnvironment().then(async env=>{
 if(!env.desktop)return;
 const desktop=createDesktopActions({listen:listenDesktopActions,pending:pendingDesktopActions,complete:completeDesktopAction,
  perform:async action=>{
   if(['new','search'].includes(action))return clipboard.command(action);
   if(clipboard.editing())throw new Error(t('clipLostDraft'));
   await clipboard.idle();
  },failed:error=>toast(error.message)});
 await desktop.start();
 if(env.primary)await setDesktopLocale(document.documentElement.lang);
}).catch(error=>toast(error.message));
