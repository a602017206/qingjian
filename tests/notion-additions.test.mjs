import test from 'node:test';
import assert from 'node:assert/strict';
import {makeDatabaseView,validateDatabaseViews,queryDatabase,pruneViewReferences,resolveViewOptions} from '../ui/web/database-views.mjs';
import {applyBlockCommand} from '../ui/web/block-commands.mjs';
import {searchBlockCommands} from '../ui/web/block-menu.mjs';
import {toMarkdown,parseMarkdown} from '../ui/web/markdown.mjs';
import {renderDatabase} from '../ui/web/database-ui.mjs';

test('图表按筛选后记录分组，数字汇总保留零值，可下钻且转义标题',()=>{
 const view={...makeDatabaseView('统计','chart'),groupColumnId:'status',chartMetric:'amount',chartStyle:'bar'};
 const db={columns:[{id:'name',name:'名称',type:'text'},{id:'status',name:'状态',type:'status'},{id:'amount',name:'金额',type:'number'}],rows:[{id:'a',values:{name:'<img>',status:'甲',amount:'0'}},{id:'b',values:{name:'乙',status:'乙',amount:'8'}},{id:'c',values:{name:'丙',status:'乙',amount:'-3'}}],views:[view]};
 validateDatabaseViews(db);
 const page={database:db},options=resolveViewOptions(page,{});
 assert.equal(options.chartMetric,'amount');
 const html=renderDatabase(page,[],options);
 assert.match(html,/data-chart-value="5"/);
 assert.match(html,/data-chart-value="0"/);
 assert.match(html,/data-action="openRow" data-id="a"/);
 assert.ok(!html.includes('<img>'));
 assert.equal(queryDatabase(page,[],{query:'丙'}).rows.length,1);
 assert.match(renderDatabase(page,[],{query:'丙'}),/data-chart-value="-3"/);
 view.chartMetric='status';assert.throws(()=>validateDatabaseViews(db));
 assert.equal(pruneViewReferences(db),1);
 view.chartStyle='javascript';assert.throws(()=>validateDatabaseViews(db));
});
test('目录作为原子块通过斜线插入，保留后续文本，支持文档往返',()=>{
 assert.equal(searchBlockCommands('toc')[0]?.type,'toc');
 const {blocks}=applyBlockCommand([{id:'b',type:'paragraph',text:'/toc后文'}],{type:'toc',mode:'slash',blockId:'b',trigger:{start:0,end:4},value:'/toc后文'});
 assert.deepEqual(blocks.map(b=>[b.type,b.text]),[['toc',''],['paragraph','后文']]);
 assert.equal(parseMarkdown(toMarkdown(blocks))[0].type,'toc');
});
