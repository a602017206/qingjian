import test from 'node:test';
import assert from 'node:assert/strict';
import {createPluginRegistry,workspaceTasks} from '../ui/web/plugins.mjs';
const data={version:1,id:'meeting',name:'例会',description:'插入会议片段',commands:[{key:'standup',name:'会议纪要',text:'记录 <script> 仅文本'}]};
function fixture(){
 const map=new Map();
 const storage=()=>({getItem:key=>map.get(key)??null,setItem:(key,value)=>map.set(key,value),removeItem:key=>map.delete(key)});
 const registry=()=>createPluginRegistry({storage,onChange:()=>{}});
 return {map,registry};
}
test('安装本机命令插件，重启、关闭与卸载互相独立',()=>{
 const {registry}=fixture(),plugins=registry();
 plugins.install(data);
 assert.equal(registry().commands()[0].text,data.commands[0].text);
 assert.throws(()=>plugins.install(data));
 plugins.toggle('pack-meeting');
 assert.deepEqual(registry().commands(),[]);
 plugins.toggle('pack-meeting');
 plugins.uninstall('pack-meeting');
 assert.equal(registry().commands().length,0);
});
test('拒绝未知字段、重复命令和外部脚本，错误时不写本机数据',()=>{
 const {map,registry}=fixture(),plugins=registry();
 for(const bad of [{...data,version:2},{...data,script:'fetch()'},{...data,commands:[...data.commands,...data.commands]},{...data,id:'../unsafe'},{...data,commands:[{...data.commands[0],action:'sync'}]}])assert.throws(()=>plugins.install(bad));
 assert.equal(map.size,0);
});
test('工作区待办过滤模板和回收站，引用子页不会重复汇总',()=>{
 const blocks=[{id:'todo',type:'todo',text:'检查'}];
 const tasks=workspaceTasks([{id:'a',title:'项目',blocks,database:{columns:[{id:'name'}],rows:[{id:'row',values:{name:'记录'},blocks},{id:'linked',pageId:'a',blocks}]}},{isTemplate:true,blocks},{deleted:true,blocks}]);
 assert.deepEqual(tasks.map(t=>t.row),['','row']);
});
