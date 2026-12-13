import test from 'node:test';
import assert from 'node:assert/strict';
import {emptyClips,addClip,pruneClips,clipResults,updateBoard,pinClips,removeBoard,queueClips,consumeClip,deleteClips,editClip} from '../ui/web/clipboard-model.mjs';

const day=86400000, now=20000*day;
test('自动记录须先开启，暂停、机密标记、忽略的来源和常见密钥不会入库',()=>{
 const s=emptyClips(),auto=(text,extra={})=>addClip(s,{text,source:'编辑器',...extra},now,true);
 assert.equal(auto('关闭时'),null);
 s.capture=true;
 s.excluded='钱包, 密码库';
 assert.equal(auto('忽略',{source:'系统钱包'}),null);
 assert.equal(auto('密文',{confidential:true}),null);
 assert.equal(auto('-----BEGIN PRIVATE KEY-----'),null);
 assert.equal(auto('ghp_'+'a'.repeat(36)),null);
 s.pausedUntil=now+1000;
 assert.equal(auto('暂停'),null);
 s.pausedUntil=0;
 assert.ok(auto('正常文本'));
 assert.equal(s.items.length,1);
});
test('按时间去重，重复制顶内容保留命名，搜索可筛来源、类型与日期',()=>{
 const s=emptyClips(),a=addClip(s,{text:'https://example.com',source:'Safari'},now),b=addClip(s,{text:'正文'},now+1);
 const board=updateBoard(s,{name:'项目',color:'#4572cb'});
 pinClips(s,[a.id],board.id);
 editClip(s,a.id,{title:'资料站'});
 addClip(s,{text:a.text,source:'浏览器'},now+2);
 assert.deepEqual(s.items.map(i=>i.id),[a.id,b.id]);
 assert.equal(s.items[0].board,board.id);
 assert.equal(clipResults(s,{q:'资料',type:'link',source:'浏览器',after:now+2}).length,1);
 assert.equal(clipResults(s,{q:'资料',before:now+1}).length,0);
 assert.throws(()=>updateBoard(s,{name:' 项目 ',color:'#4572cb'}));
});
test('到期和清空只清历史，置顶板单归属，删除板保留未过期记录',()=>{
 const s=emptyClips(),a=addClip(s,{text:'甲'},now),b=addClip(s,{text:'乙'},now);
 s.days=1;
 const one=updateBoard(s,{name:'一',color:'#4572cb'}),two=updateBoard(s,{name:'二',color:'#4572cb'});
 pinClips(s,[a.id,b.id],one.id);pinClips(s,[b.id],two.id);
 assert.deepEqual(clipResults(s,{board:one.id}).map(i=>i.text),['甲']);
 removeBoard(s,two.id);
 assert.equal(s.items.length,2);
 pruneClips(s,now+2*day);
 assert.deepEqual(s.items.map(i=>i.text),['甲']);
 assert.equal(clipResults(s,{}).length,0);
 addClip(s,{text:'临时'},now+2*day);
 pruneClips(s,now+2*day,true);
 assert.equal(s.items.length,1);
 pinClips(s,[a.id],'');
 assert.equal(s.items.length,0);
});
test('粘贴栈依次出队，重复复制可保留顺序，过期或删除同步清理',()=>{
 const s=emptyClips(),a=addClip(s,{text:'甲'},now),b=addClip(s,{text:'乙'},now);
 queueClips(s,[a.id,b.id,a.id]);
 assert.equal(consumeClip(s,b.id),false);
 assert.deepEqual(s.stack,[a.id,b.id,a.id]);
 assert.equal(consumeClip(s,a.id),true);
 s.stack.reverse();
 deleteClips(s,[a.id]);
 assert.deepEqual(s.stack,[b.id]);
 pruneClips(s,now,true);
 assert.deepEqual(s.stack,[]);
});
test('限制剪贴板图像类型和体积，禁止以网页作为图片',()=>{
 const s=emptyClips();
 assert.throws(()=>addClip(s,{image:'data:text/html;base64,PHNjcmlwdD4='},now));
 assert.throws(()=>addClip(s,{text:'a'.repeat(2*1024*1024)},now));
 assert.equal(s.items.length,0);
});

test('文件保留原始路径列表，编辑路径文本后不再按文件回贴',()=>{
 const s=emptyClips(),files=['/tmp/示例文档.txt','/tmp/换行\n文件.pdf'];
 const item=addClip(s,{file:true,files,text:files.join('\n')});
 assert.deepEqual(item.files,files);
 editClip(s,item.id,{text:'普通文本'});
 assert.equal(item.type,'text');
 assert.equal(item.files,undefined);
});
test('清理旧历史后重新收集图片保留识别出的文字',()=>{
 const s=emptyClips(),image='data:image/png;base64,YQ==';
 const item=addClip(s,{image});
 editClip(s,item.id,{text:'识别完成'});
 addClip(s,{image});
 assert.equal(s.items[0].text,'识别完成');
});

test('系统顺序粘贴须单独开启，暂停时不能接管普通粘贴',async()=>{
 const {stackHead}=await import('../ui/web/clipboard-model.mjs');
 const s=emptyClips(),a=addClip(s,{text:'第一项'});
 queueClips(s,[a.id]);s.stackActive=true;
 assert.equal(stackHead(s),null);
 s.stackShortcut=true;
 assert.equal(stackHead(s).id,a.id);
 s.pausedUntil=Number.MAX_SAFE_INTEGER;
 assert.equal(stackHead(s),null);
 s.pausedUntil=0;consumeClip(s,a.id);
 assert.equal(stackHead(s),null);
});
