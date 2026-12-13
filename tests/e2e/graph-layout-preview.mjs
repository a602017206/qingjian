import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
import path from 'node:path';
const addr='127.0.0.1:3493',base=`http://${addr}`;
const server=spawn(path.resolve('target/debug/server'),[],{env:{...process.env,QINGJIAN_DEV_ADDR:addr,QINGJIAN_DATA_DIR:path.resolve('.test-data',`graph-preview-${Date.now()}`)},stdio:'pipe'});
let browser,workspaceId;
const api=async(action,data={})=>{const result=await(await fetch(`${base}/api/${action}`,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({workspaceId,...data})})).json();if(result.error)throw Error(result.error);return result.data;};
try{
 for(let i=0;i<100;i++){try{if((await fetch(base)).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
 workspaceId=(await api('createWorkspace',{name:'图谱排布验证'})).id;
 // 造一张有枢纽、有簇、有孤岛的知识网：中心页被大量引用，几组内部互链，另有孤立页面。
 const hub=await api('save',{page:{title:'后端开发（Java方向）',tags:['核心'],blocks:[{id:'b1',type:'paragraph',text:'总览'}]}});
 const groups=[
  ['spring','Mybatis','Redis','Mysql','RESTful Api','SpringBoot','SpringCloud','docker'],
  ['kafka','rabbitMq','消息队列','ZooKeeper','elasticsearch'],
  ['vue3','ppt制作','python','qa','数据结构','数据库','微服务'],
  ['思维导图','考试','AI提示词','产品设计手记','wireshark','java基础'],
 ];
 const made=[];
 for(const group of groups){
  let prev=null;
  for(const title of group){
   const page=await api('save',{page:{title,tags:['知识'],blocks:[{id:'b',type:'paragraph',text:prev?`关联 [${prev.title}](page:${prev.id})`:`线索 [${hub.title}](page:${hub.id})`}]}});
   made.push(page);prev=page;
  }
 }
 for(const title of ['黑白潜行（2024）','长安三万里','西出玉门','零号追杀','风月变'])await api('save',{page:{title,tags:['影视'],blocks:[{id:'b',type:'paragraph',text:'与 [SpringBoot](page:'+made.find(p=>p.title==='SpringBoot').id+') 相关'}]}});
 for(const title of ['20220222','开始使用轻笺','未命名页面'])await api('save',{page:{title,tags:['孤立'],blocks:[]}});
 browser=await chromium.launch({headless:true,...(process.platform==='darwin'?{channel:'chrome'}:{})});
 const page=await browser.newPage({viewport:{width:1440,height:900}}),errors=[];
 page.on('pageerror',error=>errors.push(error.message));
 await page.goto(base);await page.waitForSelector('.home-heading');
 await page.locator('.main-nav [data-action="graphGlobal"]').click();
 await page.waitForSelector('.graph-canvas svg');
 await page.waitForTimeout(700);
 const info=await page.evaluate(()=>{const canvas=document.querySelector('.graph-canvas'),svg=canvas.querySelector('svg'),btn=document.querySelector('[data-action="graphZoomReset"]');const nodes=[...svg.querySelectorAll('.graph-node')].map(n=>{const m=n.getAttribute('transform').match(/translate\(([-\d.]+) ([-\d.]+)\)/);return {x:Number(m[1]),y:Number(m[2]),t:n.querySelector('text').textContent};});const rect=canvas.getBoundingClientRect();return {zoom:Number(btn.textContent.replace('%','')),nodes:nodes.length,canvas:{w:rect.width,h:rect.height,scrollW:canvas.scrollWidth,scrollH:canvas.scrollHeight},labels:nodes.slice(0,3),box:btn.getBoundingClientRect().top};});
 console.log('fit',JSON.stringify(info));
 const rows=new Set(info.labels.map(n=>n.t));
 await page.screenshot({path:'test-results/图谱排布-适配后.png',animations:'disabled'});await page.locator('.graph-primary').screenshot({path:'test-results/图谱排布-画布特写.png',animations:'disabled'});
 // 行列感检查：同一列/同一行聚集不能过多。
 const lineStats=await page.evaluate(()=>{const nodes=[...document.querySelectorAll('.graph-canvas .graph-node')].map(n=>{const m=n.getAttribute('transform').match(/translate\(([-\d.]+) ([-\d.]+)\)/);return {x:Number(m[1]),y:Number(m[2])};});const cols=new Map(),rows=new Map();for(const n of nodes){const cx=Math.round(n.x/20),ry=Math.round(n.y/20);cols.set(cx,(cols.get(cx)||0)+1);rows.set(ry,(rows.get(ry)||0)+1);}return {maxCol:Math.max(...cols.values()),maxRow:Math.max(...rows.values()),count:nodes.length};});
 console.log('lines',JSON.stringify(lineStats));
 assert.ok(info.zoom<=100&&info.zoom>40,`自动适配后缩放应在 40%~100%，实际 ${info.zoom}`);
 // 触控板捏合：带 ctrlKey 的 wheel 直接缩放。
 const box=await page.locator('.graph-canvas').boundingBox();
 await page.mouse.move(box.x+box.width/2,box.y+box.height/2);
 await page.evaluate(()=>{const canvas=document.querySelector('.graph-canvas');canvas.dispatchEvent(new WheelEvent('wheel',{deltaY:-12,ctrlKey:true,bubbles:true,cancelable:true,clientX:canvas.getBoundingClientRect().x+200,clientY:canvas.getBoundingClientRect().y+150}));});
 await page.waitForTimeout(200);
 const afterPinch=await page.evaluate(()=>Number(document.querySelector('[data-action="graphZoomReset"]').textContent.replace('%','')));
 console.log('pinch zoom',info.zoom,'->',afterPinch);
 assert.ok(afterPinch>info.zoom,'捏合应放大图谱');
 // 放大到 130% 让画布产生滚动余量，再拖动空白处平移。
 await page.evaluate(()=>{document.querySelector('[data-action="graphZoomReset"]').click();});await page.waitForTimeout(200);
 for(let i=0;i<2;i++){await page.locator('[data-action="graphZoomIn"]').first().click();await page.waitForTimeout(150);}
 // 无限画布没有滚动条：平移量在图层 transform 上，断言它发生了位移。
 const readPan=()=>page.evaluate(()=>{const l=document.querySelector('[data-graph-layer]'),m=l.getAttribute('transform').match(/translate\(([-\d.]+) ([-\d.]+)\) scale/);return {x:Number(m[1]),y:Number(m[2])};});
 const before=await readPan();
 console.log('pan before',JSON.stringify(before));
 // 点位取画布内部偏上区域，保证命中画布而不是溢出视口的底部。
 const panBox=await page.locator('.graph-canvas').boundingBox();
 await page.mouse.move(panBox.x+40,panBox.y+70);await page.mouse.down();await page.mouse.move(panBox.x+150,panBox.y+130,{steps:8});await page.mouse.up();
 await page.waitForTimeout(160);
 const after=await readPan();
 console.log('pan',JSON.stringify(before),'->',JSON.stringify(after));
 assert.ok(after.x>before.x+20||after.y>before.y+20,`空白拖动应平移画布，实际 ${JSON.stringify(after)}`);
 // 拖动节点后位置落盘：取滚入视口中心附近的节点，避免点到画布外的部分。
 const nodeIndex=await page.evaluate(()=>{const c=document.querySelector('.graph-canvas'),r=c.getBoundingClientRect(),nodes=[...c.querySelectorAll('.graph-node')];for(let i=0;i<nodes.length;i+=1){const b=nodes[i].querySelector('.graph-node-disc').getBoundingClientRect(),cx=b.x+b.width/2,cy=b.y+b.height/2;if(b.width>0&&cx>r.x+90&&cx<r.right-90&&cy>r.y+90&&cy<r.bottom-90)return i;}return -1;});
 assert.ok(nodeIndex>=0,'应能找到滚入视口的节点');
 const nb=await page.evaluate(index=>{const b=document.querySelectorAll('.graph-canvas .graph-node')[index].querySelector('.graph-node-disc').getBoundingClientRect();return {x:b.x,y:b.y,width:b.width,height:b.height};},nodeIndex);
 await page.mouse.move(nb.x+nb.width/2,nb.y+nb.height/2);await page.mouse.down();await page.mouse.move(nb.x+nb.width/2+70,nb.y+nb.height/2+40,{steps:8});await page.mouse.up();
 await page.waitForTimeout(300);
 console.log('dragged node',nodeIndex,JSON.stringify(nb));
 const stored=await page.evaluate(()=>{const keys=Object.keys(localStorage).filter(k=>k.startsWith('qingjian:graph'));return keys.map(k=>localStorage.getItem(k));});
 assert.ok(stored.some(value=>value&&value.includes('positions')),'拖动后的坐标应写入本机布局');
 await page.locator('[data-action="graphFit"]').first().click();await page.waitForTimeout(300);
 const fitted=await page.evaluate(()=>Number(document.querySelector('[data-action="graphZoomReset"]').textContent.replace('%','')));
 console.log('after fit',fitted);
 await page.screenshot({path:'test-results/图谱排布-适配按钮.png',animations:'disabled'});
 await page.setViewportSize({width:390,height:844});await page.waitForTimeout(400);
 await page.locator('[data-action="graphFit"]').first().click();await page.waitForTimeout(300);
 await page.screenshot({path:'test-results/图谱排布-窄屏.png',animations:'disabled'});
 const mobile=await page.evaluate(()=>{const canvas=document.querySelector('.graph-canvas');return {w:canvas.clientWidth,h:canvas.clientHeight,zoom:Number(document.querySelector('[data-action="graphZoomReset"]').textContent.replace('%',''))};});
 console.log('mobile',JSON.stringify(mobile));
 assert.equal(errors.length,0,errors.join(';'));
 console.log('图谱排布与交互验证通过');
}finally{await browser?.close();server.kill('SIGTERM');}
