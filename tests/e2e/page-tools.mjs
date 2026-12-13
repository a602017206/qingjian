import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
import {mkdir} from 'node:fs/promises';
import path from 'node:path';

const addr='127.0.0.1:3497',base='http://'+addr;
const child=spawn(path.resolve('target/debug/server'),[],{env:{...process.env,QINGJIAN_DEV_ADDR:addr,QINGJIAN_DATA_DIR:path.resolve('.test-data','page-tools-'+Date.now())},stdio:'pipe'});
let browser,workspaceId;
const api=async(action,data={})=>{
 const result=await(await fetch(base+'/api/'+action,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({workspaceId,...data})})).json();
 if(result.error)throw new Error(result.error);
 return result.data;
};
try {
 await mkdir('test-results',{recursive:true});
 for(let i=0;i<100;i++){try{if((await fetch(base)).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
 workspaceId=(await api('createWorkspace',{name:'内容工作室'})).id;
 const code='  let release = "随贴 <发布>";\n  console.log(release);\n';
 const other=await api('save',{page:{title:'另一个页面',blocks:[{id:'z',type:'paragraph',text:'随贴'}]}});
 const note=await api('save',{page:{title:'十二月发布清单',blocks:[
  {id:'h',type:'h1',text:'随贴体验版'},{id:'i',type:'paragraph',text:'先核对安装包，再发出体验邀请。'},
  {id:'flip',type:'toggle',text:'交付说明',collapsed:true},{id:'code',type:'code',text:code,parentId:'flip',depth:1},
  {id:'task',type:'todo',text:'随贴的安装说明',checked:false},{id:'done',type:'todo',text:'随贴图标',checked:true},
  {id:'h2',type:'h2',text:'下周计划'},{id:'j',type:'paragraph',text:'收集首轮体验反馈。'}
 ]}});
 browser=await chromium.launch({headless:true,...(process.platform==='darwin'?{channel:'chrome'}:{})});
 const page=await browser.newPage({viewport:{width:1400,height:900}});
 const errors=[];page.on('pageerror',err=>errors.push(err.message));page.setDefaultTimeout(5000);
 // 在浏览器内隔离复制结果，避免接触系统通用剪贴板。
 await page.addInitScript(()=>Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async value=>{window.copiedValue=value;}}}));
 await page.goto(base,{waitUntil:'networkidle'});
 const nav=id=>page.locator(`.page-nav[data-id="${id}"]`).first().click();
 await nav(note.id);
 const tool=page.locator('.page-finder'),input=tool.locator('input');
 const open=()=>page.locator('[data-action=findPage]').first().click();
 await page.locator('[data-edit=i]').click();
 const edit=page.locator('[data-input-block=i]');
 await edit.evaluate(el=>el.setSelectionRange(0,3));
 await page.keyboard.press('Control+f');
 await input.waitFor();
 assert.match(await tool.locator('footer').textContent(),/选区.*3 字词/);
 await input.fill('随贴');
 assert.equal(await tool.locator('[data-hit]').count(),4);
 await input.press('Enter');
 await page.locator('[data-block-id=code].page-hit').waitFor();
 await page.screenshot({path:'test-results/page-tools.png'});
 await tool.locator('[data-scope=todo]').click();
 assert.equal(await tool.locator('[data-hit]').count(),1);
 await tool.locator('[data-scope=heading]').click();
 await input.fill('');
 assert.equal(await tool.locator('[data-hit]').count(),2);
 await input.press('Escape');
 await tool.waitFor({state:'hidden'});
 await page.locator('[data-action=wrapCode]').click();
 assert.equal(await page.locator('[data-action=wrapCode]').getAttribute('aria-pressed'),'true');
 await page.locator('[data-action=copyCode]').click();
 assert.equal(await page.evaluate(()=>window.copiedValue),code);
 await open();
 await input.fill('release');
 await nav(other.id);
 await tool.waitFor({state:'hidden'});
 await nav(note.id);
 await page.reload({waitUntil:'networkidle'});
 await nav(note.id);
 await page.locator('[data-edit=h]').waitFor();
 assert.equal(await page.locator('[data-block-id=code]').isVisible(),false);
 await page.setViewportSize({width:390,height:844});
 await open();
 await input.fill('下周');
 await page.screenshot({path:'test-results/page-tools-mobile.png'});
 assert.ok(await tool.evaluate(el=>el.getBoundingClientRect().right<=innerWidth&&el.scrollWidth<=el.clientWidth+1));
 await tool.locator('[data-hit]').first().click();
 await tool.waitFor({state:'hidden'});
 await page.locator('[data-edit=h2]').click();
 await page.locator('[data-input-block=h2]').fill('新的后续安排');
 await open();
 await input.fill('后续安排');
 assert.equal(await tool.locator('[data-hit]').count(),1);
 assert.deepEqual(errors,[]);
 console.log('通过页内查找、选区统计、临时展开、代码原文复制、跨页清理、手机布局和标题更新。');
} finally { await browser?.close();child.kill(); }
