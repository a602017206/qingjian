import {escapeHTML as e} from './text.mjs';
import {t} from './i18n.mjs';
import {icon} from './icons.mjs';

const prefix='qingjian:plugin:';
const packKey='qingjian:command-packs:v1';
const checkFields=(object,names)=>object&&Object.keys(object).length===names.length&&names.every(key=>Object.hasOwn(object,key));
const short=(value,max)=>typeof value==='string'&&value.trim()&&value.length<=max;
const validKey=value=>typeof value==='string'&&/^[a-z][a-z0-9-]{0,31}$/.test(value);
export function validateCommandPack(pack){
 const fail=()=>{throw new Error(t('pluginInvalid'));};
 if(!checkFields(pack,['version','id','name','description','commands'])||pack.version!==1||!validKey(pack.id)||!short(pack.name,48)||!short(pack.description,240))fail();
 if(!Array.isArray(pack.commands)||!pack.commands.length||pack.commands.length>20)fail();
 const keys=new Set();
 for(const command of pack.commands){
  if(!checkFields(command,['key','name','text'])||!validKey(command.key)||keys.has(command.key)||!short(command.name,48)||!short(command.text,4096))fail();
  keys.add(command.key);
 }
 return pack;
}
function readPacks(storage){
 const data=JSON.parse(storage().getItem(packKey)??'[]');
 if(!Array.isArray(data)||data.length>24)throw new Error(t('pluginInvalid'));
 return data.map(validateCommandPack);
}
export function createPluginRegistry({onChange,storage}){
 const plugins=new Map();
 let packages=[],invalid=false;
 function reload(){
  try{packages=readPacks(storage);invalid=false;}catch{invalid=true;}
 }
 reload();
 function install(value){
  const pack=validateCommandPack(value),all=readPacks(storage);
  if(all.length>=24||all.some(p=>p.id===pack.id||p.commands.some(c=>pack.commands.some(cmd=>cmd.key===c.key))))throw new Error(t('pluginDuplicate'));
  storage().setItem(packKey,JSON.stringify([...all,pack]));
  reload();changed(packKey);
 }
 function uninstall(id){
  const all=readPacks(storage);
  if(!all.some(p=>'pack-'+p.id===id))return;
  storage().setItem(packKey,JSON.stringify(all.filter(p=>'pack-'+p.id!==id)));
  storage().removeItem(prefix+id);
  reload();changed(packKey);
 }
 const commands=()=>packages.filter(p=>enabled('pack-'+p.id)).flatMap(p=>p.commands.map(cmd=>({
  type:'pack:'+p.id+':'+cmd.key,icon:'plugins',label:cmd.name+' · '+p.name,aliases:cmd.key+' '+p.name,text:cmd.text
 })));
 const packSettings=()=>`<div class="plugin-packs"><button class="button small" data-action="pluginInstall" type="button">${icon('plus',15)}${t('pluginInstall')}</button>
 <p class="form-hint">${t(invalid?'pluginInvalid':'pluginPackHint')}</p>
 ${packages.map(p=>{
  const id='pack-'+p.id;
  return `<section class="plugin-option">${icon('plugins',18)}<div><strong>${e(p.name)}</strong><p>${e(p.description)}</p>
  <details><summary>${t('pluginCommands')} · ${p.commands.length}</summary>${p.commands.map(c=>`<p>/${e(c.key)} · ${e(c.name)}</p><pre>${e(c.text)}</pre>`).join('')}</details></div>
  <button type="button" class="button small" data-action="pluginToggle" role="switch" aria-checked="${enabled(id)}" data-plugin="${id}">${t(enabled(id)?'pluginDisable':'pluginEnable')}</button>
  <button type="button" data-action="pluginRemove" data-plugin="${id}" aria-label="${t('pluginUninstall')}">${icon('trash',16)}</button></section>`;
 }).join('')}</div>`;
 function register(plugin){
  if(!/^[a-z][a-zA-Z0-9]+$/.test(plugin.id)||plugins.has(plugin.id)||typeof plugin.open!=='function')throw new Error(t('operationFailed'));
  plugins.set(plugin.id,plugin);
 }
 const known=id=>plugins.has(id)||packages.some(p=>'pack-'+p.id===id);
 function enabled(id){
  if(!known(id))return false;
  try{return storage().getItem(prefix+id)!=='off';}catch{return true;}
 }
 function changed(id){plugins.get(id)?.onChange?.(enabled(id));onChange(id);}
 function toggle(id){
  if(!known(id))return;
  storage().setItem(prefix+id,enabled(id)?'off':'on');changed(id);
 }
 function sync(key){if(key===packKey){reload();changed(key);return;}if(key?.startsWith(prefix)&&known(key.slice(prefix.length)))changed(key.slice(prefix.length));}
 const open=id=>{if(plugins.has(id)&&enabled(id))return plugins.get(id).open();};
 const sidebar=()=>[...plugins.values()].filter(p=>enabled(p.id)).map(p=>`<button data-action="pluginOpen" data-plugin="${p.id}">${icon(p.icon)}<span>${t(p.id)}</span>${p.shortcut?`<kbd>${p.shortcut}</kbd>`:''}</button>`).join('');
 const settings=()=>`<p class="form-hint">${t('pluginsHint')}</p>${[...plugins.values()].map(p=>`<section class="plugin-option">${icon(p.icon,20)}<div><strong>${t(p.id)}</strong><p>${t(p.id+'Desc')}</p>
  ${enabled(p.id)?`<button type="button" data-action="pluginOpen" data-plugin="${p.id}">${t('pluginOpen')} ${icon('arrowUpRight',14)}</button>`:''}</div>
  <button type="button" class="button small" role="switch" aria-checked="${enabled(p.id)}" data-action="pluginToggle" data-plugin="${p.id}">${t(enabled(p.id)?'pluginDisable':'pluginEnable')}</button></section>`).join('')}${packSettings()}`;
 return {register,enabled,open,toggle,sync,sidebar,settings,commands,install,uninstall};
}

export function workspaceTasks(pages){
 const result=[];
 for(const page of pages){
  if(page.deleted||page.isTemplate)continue;
  const collect=(blocks,row)=>{for(const block of blocks||[])if(block.type==='todo'){
   const name=row?.values[page.database.columns[0].id];
   result.push({title:page.title+(row?' / '+(name||t('emptyRecord')):''),id:page.id,row:row?.id||'',block:block.id,text:block.text,checked:!!block.checked});
  }};
  collect(page.blocks);
  for(const row of page.database?.rows||[])if(!row.pageId)collect(row.blocks,row);
 }
 return result;
}

export function showTaskHub(pages,modal){
 const tasks=workspaceTasks(pages);
 modal(t('taskHub'),`<div class="task-bar"><input type="search" aria-label="${t('search')}" placeholder="${t('search')}"><select aria-label="${t('filter')}">${['taskPending','taskDone','taskAll'].map(k=>`<option value="${k}">${t(k)}</option>`).join('')}</select></div><div class="task-list"></div>`);
 const query=document.querySelector('.task-bar input'),status=document.querySelector('.task-bar select');
 function paint(){
  const match=tasks.filter(task=>(status.value==='taskAll'||task.checked===(status.value==='taskDone'))&&(task.title+' '+task.text).toLowerCase().includes(query.value.toLowerCase().trim()));
  document.querySelector('.task-list').innerHTML=match.map(task=>`<button data-action="taskJump" data-id="${e(task.id)}" data-row="${e(task.row)}" data-block-ref="${e(task.block)}">${icon(task.checked?'select':'status')}<span>${e(task.text||t('todo'))}<small>${e(task.title)}</small></span>${icon('chevron',15)}</button>`).join('')||`<p>${t('taskNone')}</p>`;
 }
 query.oninput=status.onchange=paint;paint();
}
