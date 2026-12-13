import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
const base='http://127.0.0.1:3490';
const server=spawn(process.execPath,['scripts/clipboard.mjs'],{env:{...process.env,QINGJIAN_CLIP_PORT:'3490'},stdio:'pipe'});
let browser;
try{
 for(let n=0;n<100;n++){try{if((await fetch(base)).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
 assert.equal((await fetch(base+'/api/bootstrap')).status,404);
 assert.equal((await fetch(base+'/app.mjs')).status,404);
 browser=await chromium.launch({headless:true,...(process.platform==='darwin'?{channel:'chrome'}:{})});
 const page=await browser.newPage({viewport:{width:1090,height:430}});
 page.setDefaultTimeout(4500);
 const errors=[];page.on('pageerror',error=>errors.push(error.message));
 await page.addInitScript(()=>{
  const callbacks=new Map(),events=new Map();
  let next=0;
  const stub=window.testClips={calls:[],emit:payload=>events.get('qingjian-clip')({payload}),deny:true};
  window.isTauri=true;
  window.__TAURI_INTERNALS__={transformCallback:fn=>{callbacks.set(++next,fn);return next;},invoke:async(command,args)=>{
   if(command==='clip_environment')return {mac:true,primary:true,standalone:true};
   if(command==='plugin:event|listen'){events.set(args.event,callbacks.get(args.handler));return ++next;}
   if(command==='desktop_pending')return [];
   if(command==='desktop_locale')return;
   if(command==='clip_native'){
    stub.calls.push(args.input);
    if(args.input.action==='write'&&stub.deny)return {error:'clipWriteError'};
    return {};
   }
   throw new Error('未预期的调用 '+command);
  }};
 });
 await page.goto(base,{waitUntil:'networkidle'});
 const click=name=>page.locator(`[data-clip="${name}"]:visible`).last().click();
 const emit=data=>page.evaluate(payload=>window.testClips.emit(payload),data);
 const cards=page.locator('.clip-card');
 const watch=value=>page.waitForFunction(value=>window.testClips.calls.filter(c=>c.action==='watch').at(-1)?.capture===value,value);
 await watch(false);
 await emit({text:'默认关闭'});
 await click('privacy');
 await page.locator('[name=capture]').check();
 await page.locator('[name=excluded]').fill('工作钱包');
 await page.locator('.clip-popup [type=submit]').click();
 await watch(true);
 await emit({text:'不可见',source:'工作钱包'});
 await emit({text:'不可见',confidential:true});
 await emit({text:'<a>隔离文字',source:'测试编辑器'});
 await cards.first().waitFor();
 assert.equal(await cards.count(),1);assert.equal(await cards.locator('a').count(),0);
 await click('pause');await page.locator('[data-time="5"]').click();
 await watch(false);
 await emit({text:'暂停期间'});
 await click('resume');await watch(true);
 assert.equal(await cards.count(),1);
 await click('stack');await page.locator('[name=stackActive]').check();
 await page.waitForFunction(()=>document.querySelector('[data-clip=stack]').ariaPressed==='true');
 await page.locator('[name=stackShortcut]').check();
 await click('cancel');
 await emit({text:'组内第一条',change:'7'});
 await emit({text:'组内第二条',change:'8'});
 await page.waitForFunction(()=>document.querySelector('[data-clip=stack] b').textContent==='2');
 await page.waitForFunction(()=>window.testClips.calls.filter(c=>c.action==='stack').at(-1)?.head?.text==='组内第一条');
 await click('next');
 await page.locator('.clip-message.failed').waitFor();
 assert.equal(await page.locator('[data-clip=stack] b').textContent(),'2','复制失败不移出队列');
 await page.evaluate(()=>window.testClips.deny=false);
 await click('next');
 await page.waitForFunction(()=>window.testClips.calls.filter(c=>c.action==='stack').at(-1)?.head?.text==='组内第二条');
 const head=await page.evaluate(()=>window.testClips.calls.filter(c=>c.action==='stack').at(-1).head.id);
 await emit({consumed:head});
 await page.waitForFunction(()=>window.testClips.calls.filter(c=>c.action==='stack').at(-1)?.head===null);
 assert.equal(await page.locator('[data-clip=stack] b').textContent(),'0');
 assert.deepEqual(errors,[]);
 console.log('独立静态服务、默认关闭、机密与来源过滤、暂停、失败保留栈首、顺序出栈和快捷键释放通过，Mac 事件使用测试替身');
}finally{await browser?.close();server.kill('SIGTERM');}
