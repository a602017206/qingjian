import test from 'node:test';
import assert from 'node:assert/strict';
import {measureWriting,findBlocks,resultExcerpt,codeText} from '../ui/web/page-tools.mjs';
const blocks=[
 {id:'a',type:'h1',text:'开会 · 日程'},
 {id:'b',type:'toggle',text:'附件',collapsed:true},
 {id:'c',type:'code',parentId:'b',text:'  demo()<b>\n汉字 demo()\n'},
 {id:'d',type:'todo',text:'Demo() 报告'},
 {id:'e',type:'todo',checked:true,text:'demo() 完成'}
];
test('页内查找按内容块定位，保留折叠后代，支持字面量和筛选',()=>{
 assert.deepEqual(findBlocks(blocks,'DEMO()').map(b=>b.id),['c','d','e']);
 assert.deepEqual(findBlocks(blocks,'demo()','todo').map(b=>b.id),['d']);
 assert.deepEqual(findBlocks(blocks,'','heading').map(b=>b.id),['a']);
 assert.deepEqual(findBlocks(blocks,'Demo()','all',true).map(b=>b.id),['d']);
 assert.equal(blocks[1].collapsed,true);
 assert.equal(codeText(blocks,'c'),'  demo()<b>\n汉字 demo()\n');
 assert.equal(codeText(blocks,'d'),null);
});
test('搜索命中不执行标记或正则，长内容围绕命中截取',()=>{
 const result=resultExcerpt('我'.repeat(2000)+'<img src=x> [.*]','[.*]');
 assert.ok(result.length<180);
 assert.match(result,/&lt;img src=x&gt; <mark>\[\.\*\]<\/mark>/);
 assert.doesNotMatch(result,/<img/);
});
test('混合中英数字、空白和表情统计',()=>{
 assert.deepEqual(measureWriting('轻笺 Hello 2026 👋'),{words:4,characters:12,minutes:1});
 assert.deepEqual(measureWriting('\n \t'),{words:0,characters:0,minutes:0});
 assert.equal(measureWriting('甲'.repeat(301)).minutes,2);
});
