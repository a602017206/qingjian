import {escapeHTML as e} from './text.mjs';
import {t} from './i18n.mjs';

const colors=['#5269ce','#269980','#d08739','#a16dc5','#d45e72','#458ea4'];
const format=value=>value.toLocaleString('zh',{maximumFractionDigits:8});
const select=(key,label,values,current,disabled,form=false)=>`<label class="${form?'form-field':'view-setting'}">${t(label)}<select ${form?`name="${key}"`:key==='groupColumnId'?'id="db-group-property"':`data-chart-option="${key}"`} ${disabled?'disabled':''}>${values.map(([id,text])=>`<option value="${e(id)}" ${id===current?'selected':''}>${e(text)}</option>`).join('')}</select></label>`;
export function chartControls(db,options,locked,form=false){
 return select('chartStyle','chartStyle',['bar','line','donut'].map(id=>[id,t('chart_'+id)]),options.chartStyle||'bar',locked,form)
  +select('chartMetric','chartMetric',[['',t('chartCount')],...db.columns.filter(c=>c.type==='number').map(c=>[c.id,t('chartSum')+' · '+c.name])],options.chartMetric,locked,form);
}
function graphic(groups,style,max,min,total){
 if(!groups.length)return '';
 if(style==='donut'&&total>0&&min>=0){
  let from=0;
  const stops=groups.map(g=>{const start=from;from+=100*g.value/total;return `${g.color} ${start}% ${from}%`;});
  return `<div class="chart-donut" style="background:conic-gradient(${stops.join(',')})"><strong>${format(total)}</strong></div>`;
 }
 if(style!=='line')return '';
 const points=groups.map((g,i)=>[groups.length===1?300:12+576*i/(groups.length-1),150-138*(g.value-min)/(max-min||1)]);
 return `<svg class="chart-line" viewBox="0 0 600 165" aria-hidden="true"><path d="M12 ${150+138*min/(max-min||1)}h576" stroke="var(--line)"/><polyline points="${points.join(' ')}" fill="none" stroke="var(--accent)" stroke-width="2.5"/>${points.map(([x,y],i)=>`<circle cx="${x}" cy="${y}" r="5" fill="${groups[i].color}"><title>${e(groups[i].name)} · ${format(groups[i].value)}</title></circle>`).join('')}</svg>`;
}
export function renderChart({db,rows,options,locked,selectColumn,pick,title}){
 const metric=db.columns.find(c=>c.type==='number'&&c.id===options.chartMetric);
 const controls=select('groupColumnId','groupProperty',db.columns.filter(c=>['select','status'].includes(c.type)).map(c=>[c.id,c.name]),selectColumn?.id,locked);
 const grouped=new Map();
 let invalid=0;
 for(const row of rows){
  const key=selectColumn?row.values[selectColumn.id]||'':null;
  if(!grouped.has(key))grouped.set(key,{name:key===null?t('allRecords'):key||t('chartEmpty'),value:0,rows:[],color:colors[grouped.size%colors.length]});
  const group=grouped.get(key),raw=metric?String(row.values[metric.id]??'').trim():'1';
  group.rows.push(row);
  if(raw&&!Number.isFinite(Number(raw)))invalid++;
  else group.value+=Number(raw);
 }
 const groups=[...grouped.values()],max=groups.reduce((m,g)=>Math.max(m,g.value),0),min=groups.reduce((m,g)=>Math.min(m,g.value),0);
 const total=groups.reduce((n,g)=>n+g.value,0),range=max-min||1;
 const fallback=options.chartStyle==='donut'&&(min<0||total<=0)&&groups.length;
 const legend=groups.map(g=>`<details data-chart-value="${g.value}" style="--series:${g.color}"><summary><span><i></i>${e(g.name)}</span><b><em style="margin-left:${100*(Math.min(0,g.value)-min)/range}%;width:${100*Math.abs(g.value)/range}%"></em></b><strong>${format(g.value)}</strong></summary>
  ${g.rows.map(row=>`<div data-record-id="${e(row.id)}">${pick(row)}<button data-action="openRow" data-id="${e(row.id)}">${e(title(row))}</button><small>${metric?e(row.values[metric.id]||'—'):''}</small></div>`).join('')}</details>`).join('');
 return `<section class="chart-view"><div class="chart-controls">${selectColumn?controls:''}${chartControls(db,options,locked)}</div>
  <h3>${e(metric?metric.name:t('chartCount'))} · ${format(total)}</h3>
  ${invalid?`<p role="alert">${t('chartInvalid')} · ${invalid}</p>`:''}${fallback?`<p>${t('chartFallback')}</p>`:''}
  ${graphic(groups,options.chartStyle,max,min,total)}
  ${legend?`<p>${t('chartDrill')}</p>${legend}`:`<p>${t('chartNone')}</p>`}</section>`;
}
