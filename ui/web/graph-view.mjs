import {escapeHTML as e} from './text.mjs';
import {t} from './i18n.mjs';
import {selectGraph} from './graph-index.mjs';
const kinds=['reference','diagram','hierarchy'];
const kindLabel=kind=>t({reference:'graphReference',diagram:'graphDiagram',hierarchy:'graphHierarchy'}[kind]||'graphReference');
// 图谱排布参数：节点位置由连接关系决定，画布只是外框，缩放和平移都在查看层完成。
const SPRING=190,REPULSION=118000,FRAME=900,NODE_R=26,LABEL_GAP=32,CANVAS_PAD=110;
const validPoint=point=>point&&Number.isFinite(point.x)&&Number.isFinite(point.y)&&point.x>=0&&point.y>=0&&point.x<=100000&&point.y<=100000;
const finite=(value,fallback=0)=>Number.isFinite(value)?value:fallback;
// 斥力与引力的平衡距离：r = C / f，其中 C 是斥力系数，f 是弹簧刚度。
const idealDistance=(adjacent,k)=>k?Math.sqrt(REPULSION/(SPRING*k)):Math.sqrt(REPULSION/(SPRING*.75));
// 力导向布局：连线弹簧吸引 + 节点两两相斥 + 轻微向心力，最后做碰撞松弛拆重叠。
// 与网格排布的区别在于位置由连接关系决定：同一簇的页面自然聚成团，枢纽页面居中，孤立页在核心外围成环。
// 全流程固定迭代次数，不用随机数也不跑动画循环，同一份数据、同一尺寸下每次得到同一张图。
export function graphLayout(nodes,overrides={},edgesArg,options={}){
 const edges=Array.isArray(edgesArg)?edgesArg:[];
 const count=nodes.length,ids=nodes.map(node=>node.id),indexOf=new Map(ids.map((id,index)=>[id,index]));
 // 画布尺寸直接按可见画布面板来定：适配视图后每个页面分到的像素面积决定节点大小，
 // 于是「一屏看得清多少页」只跟面板大小和节点数有关，不靠把整图缩到看不清。
 const panelW=Math.max(320,finite(options.viewportW,1180)-40),panelH=Math.max(220,finite(options.viewportH,560)-30);
 // 每页均分到的面积 → 单元格边长（格子里要放下圆盘和一段标题）。
 // 0.72 的系数让少量页面摊得更开（适配视图后可到 80%+），大量页面时仍收缩到下限。
 // 大图时下限太低会让节点挤成一团：把下限提到 64，并让系数随节点数下降，
 // 少量页面摊得开、大量页面时保持可读间距（代价是整体需要更多平移才能看全）。
 const density=count<=20?.82:count<=50?.74:count<=120?.66:.6;
 const cell=Math.max(64,Math.min(140,Math.sqrt((panelW*panelH)/Math.max(1,count))*density));
 const budgetW=panelW,budgetH=panelH;
 const targetAspect=Math.max(.55,Math.min(2.2,panelW/panelH));
 const links=edges.filter(edge=>edge.source!==edge.target&&indexOf.has(edge.source)&&indexOf.has(edge.target)).map(edge=>[indexOf.get(edge.source),indexOf.get(edge.target)]);
 const adj=ids.map(()=>[]);
 for(const [a,b] of links){adj[a].push(b);adj[b].push(a);}
 // 连通分量：互不相连的页面组各自成团，先各自收拢，最后按“包围盒”摆放，互不穿插。
 const component=new Array(count).fill(-1);
 let parts=0;
 for(let i=0;i<count;i+=1){if(component[i]!==-1)continue;const queue=[i];component[i]=parts;while(queue.length){const current=queue.pop();for(const next of adj[current])if(component[next]===-1){component[next]=parts;queue.push(next);}}parts+=1;}
 const order=ids.map((_,i)=>i).sort((a,b)=>component[a]-component[b]||adj[b].length-adj[a].length);
 // 起始位置：每个分量内先按黄金角螺旋铺开，避免所有节点叠在原点；拖动保存过的节点按坐标固定。
 const xs=new Array(count).fill(0),ys=new Array(count).fill(0),fixed=new Array(count).fill(false);
 const seen=new Map();
 for(const i of order){const k=seen.get(component[i])||0;seen.set(component[i],k+1);const angle=k*2.399963,r=idealDistance(adj[i].length>=2,1)*0.85*(1+Math.sqrt(k)*0.55);xs[i]=Math.cos(angle)*r*1.15;ys[i]=Math.sin(angle)*r*0.85;}
 // 孤立节点（没有任何关系）单独按圆周散布：只靠斥力会把它们推成一条直线，不像图谱。
 const isolated=[];
 for(let i=0;i<count;i+=1)if(adj[i].length===0)isolated.push(i);
 for(let i=0;i<count;i+=1){const point=overrides[ids[i]];if(!validPoint(point))continue;xs[i]=point.x;ys[i]=point.y;fixed[i]=true;}
 const meanOfRing=(values,idx)=>idx.length?idx.reduce((a,i)=>a+values[i],0)/idx.length:0;
 const clampStep=(fx,fy,limit)=>{const m=Math.hypot(fx,fy);return m>limit?[fx/m*limit,fy/m*limit]:[fx,fy];};
 // 迭代分两段：先以引力为主铺开，再加大向心力收紧成团；每段速度逐步降低，结果稳定不发散。
 const relax=(iters,pull)=>{
  for(let round=0;round<iters;round+=1){
   const cool=1-round/iters,fx=new Array(count).fill(0),fy=new Array(count).fill(0);
   for(let i=0;i<count;i+=1)for(let j=i+1;j<count;j+=1){
    let dx=xs[i]-xs[j],dy=ys[i]-ys[j],sq=dx*dx+dy*dy;
    if(sq<1){dx=(i-j)||1;dy=1;sq=dx*dx+dy*dy;}
    // 斥力上限不能太低：节点多时若被截断就推不开，最终会缩成一团或排成一条线。
    // 斥力与弹簧力必须同量级：此前 REPULSION/sq 的绝对值远小于弹簧力，
    // 无连接的节点会互相靠拢成一列（用户反馈的“像站队”）。
    const dist=Math.sqrt(sq),force=Math.min(REPULSION/sq,1200)*1.9,ux=dx/dist,uy=dy/dist;
    fx[i]+=ux*force;fy[i]+=uy*force;fx[j]-=ux*force;fy[j]-=uy*force;
   }
   for(const [a,b] of links){
    const dx=xs[b]-xs[a],dy=ys[b]-ys[a],dist=Math.hypot(dx,dy)||1,ux=dx/dist,uy=dy/dist;
    // 每条连线的理想长度由两端节点的度数决定：连到枢纽的线更长，叶子之间更短。
    const rest=idealDistance(true,Math.max(2,Math.min(adj[a].length,adj[b].length)))*1.15,force=(dist-rest)*SPRING*.006;
    fx[a]+=ux*force;fy[a]+=uy*force;fx[b]-=ux*force;fy[b]-=uy*force;
   }
   // 向心力拉向所在分量的中点，而不是全局原点，否则分量之间会互相挤压。
   const meanX=new Array(parts).fill(0),meanY=new Array(parts).fill(0),tally=new Array(parts).fill(0);
   for(let i=0;i<count;i+=1){const group=component[i];meanX[group]+=xs[i];meanY[group]+=ys[i];tally[group]+=1;}
   for(let group=0;group<parts;group+=1)if(tally[group]){meanX[group]/=tally[group];meanY[group]/=tally[group];}
   for(let i=0;i<count;i+=1){if(fixed[i])continue;const group=component[i],weight=1+adj[i].length*0.12;
    const [mx,my]=clampStep(fx[i]*0.016-(xs[i]-meanX[group])*pull*weight,fy[i]*0.016-(ys[i]-meanY[group])*pull*weight,FRAME*0.55);xs[i]+=mx*cool;ys[i]+=my*cool;}
  }
 };
 relax(260,0.012);relax(220,0.055);relax(160,0.1);
 // 初次收拢：只做整体等比缩放，避免迭代初期的极端尺度影响后续分离与重平衡。
 const spanOfInit=values=>values.length?Math.max(...values)-Math.min(...values):0;
 {
  const spanX=Math.max(1,spanOfInit(xs)),spanY=Math.max(1,spanOfInit(ys));
  const ratio=Math.min(budgetW/spanX,budgetH/spanY,1);
  if(ratio<.999)for(let i=0;i<count;i+=1){xs[i]*=ratio;ys[i]*=ratio;}
 }
 // 碰撞松弛：每个节点占一个矩形（圆盘 + 标签），两两相交时沿连线方向推开，替代旧版的整格吸附。
 // 主标签贴在圆盘右侧，所以按“节点在左、标签向右延伸”估算包围盒，避免文字压到邻居上。
 // 度数前 20% 的页面用右侧标签，标签更宽，碰撞盒也要相应放大。
 const labelRank=new Map([...ids].sort((a,b)=>adj[indexOf.get(b)].length-adj[indexOf.get(a)].length).map((id,index)=>[id,index]));
 // 标签尺寸按 cell 缩放，与渲染使用同一套几何：布局算出来不重叠，画出来就不会重叠。
 const k=cell/96,textW=title=>Math.min(190,10+String(title||'').length*6.6)*k;
 const nodeR=deg=>NODE_R*(deg>=12?1.05:deg>=8?.95:deg>=4?.85:deg>=1?.75:.6);
 const boxOf=i=>{
  const d=adj[i].length,r=nodeR(d),w=textW(nodes[i].title),place=(labelRank.get(ids[i])||0)<Math.max(6,Math.round(count*.2));
  // 侧标签盒把标题向右延伸，同时给左侧留一点圆盘宽度，避免把邻居挤得太远。
  return place?{x:xs[i]-r,y:ys[i]-r-3,w:r+w*1.02,h:r*2+10}:{x:xs[i]-w/2,y:ys[i]-r-3,w,h:(r+LABEL_GAP*.82*k)*2+8};
 };
 const overlap=(a,b)=>a.x<b.x+b.w-4&&b.x<a.x+a.w-4&&a.y<b.y+b.h-4&&b.y<a.y+a.h-4;
 // 圆形本体另设硬性最小间距：标签盒只覆盖文字，两个小圆盘仍可能贴到一起，点起来会误触。
 const minGap=()=>Math.max(26,NODE_R*.9*k);
 const separate=(rounds=220)=>{
  for(let round=0;round<rounds;round+=1){
   let moved=false;
   for(let i=0;i<count;i+=1)for(let j=i+1;j<count;j+=1){
    const a=boxOf(i),b=boxOf(j),gap=minGap(),dist=Math.hypot(xs[j]-xs[i],ys[j]-ys[i]),touch=overlap(a,b);
    if(!touch&&dist>=gap)continue;
    const dxs=xs[j]-xs[i],dys=ys[j]-ys[i];
    let ux,uy,push;
    if(touch&&overlap(a,b)){
     // 标签盒相交时按最小重叠方向推开。标签向右伸得很宽，若一味按水平推，
     // 互不相连的节点会被挤成一列竖队；这里以圆心连线为主方向，标签重叠只做小幅让位。
     const overX=Math.min(a.x+a.w,b.x+b.w)-Math.max(a.x,b.x),overY=Math.min(a.y+a.h,b.y+b.h)-Math.max(a.y,b.y);
     const norm=dist||1,ux0=dxs/norm,uy0=dys/norm;
     if(overX<=overY*1.6){ux=ux0*.85+(overX<=overY?1:0)*.15;uy=uy0*.85;if(!Number.isFinite(ux)||!Number.isFinite(uy)){ux=ux0||1;uy=uy0;}}
     else{ux=ux0*.85;uy=uy0*.85+(overY<overX?1:0)*.15;if(!Number.isFinite(ux)||!Number.isFinite(uy)){ux=ux0||1;uy=uy0;}}
     push=Math.max(4,Math.min(overX,overY)/2+3)/2;
    }else{
     // 圆盘太近：沿圆心连线分开，保证可点区域不重叠。
     const norm=dist||1;ux=dxs/norm;uy=dys/norm;push=Math.max(2,(gap-dist)/2+1);
    }
    if(!fixed[i]){xs[i]-=ux*push;ys[i]-=uy*push;}
    if(!fixed[j]){xs[j]+=ux*push;ys[j]+=uy*push;}
    moved=true;
   }
   if(!moved)break;
  }
 };
 separate(220);
 // 孤立节点放到外围圆周上并保持固定：它们之间没有语义关系，均匀散布比挤成一团更可读。
 if(isolated.length>1){
  // 环心取“有关系的节点”的包围盒中心，环半径贴合该包围盒，避免把整张图撑成一个大圆。
  const linked=[];
  for(let i=0;i<count;i+=1)if(adj[i].length>0)linked.push(i);
  const cx=linked.length?meanOfRing(xs,linked):0,cy=linked.length?meanOfRing(ys,linked):0;
  const spanX=linked.length?Math.max(...linked.map(i=>xs[i]))-Math.min(...linked.map(i=>xs[i])):0;
  const spanY=linked.length?Math.max(...linked.map(i=>ys[i]))-Math.min(...linked.map(i=>ys[i])):0;
  // 孤立节点用黄金角螺旋散布在内容外围的椭圆上：排成矩形周长会像排队，
  // 螺旋能均匀铺开又不留空档，同时椭圆跟随内容宽高比避免把图撑歪。
  const perNode=idealDistance(false,1)*1.5;
  const radius=Math.max(perNode*Math.sqrt(isolated.length)*0.62,(Math.max(spanX,spanY)/2+perNode)*1.15);
  const ratio=targetAspect;
  for(let k=0;k<isolated.length;k+=1){
   const i=isolated[k];
   if(fixed[i])continue;
   const angle=k*2.399963,r=radius*Math.sqrt((k+.5)/isolated.length);
   xs[i]=cx+Math.cos(angle)*r*Math.sqrt(ratio);ys[i]=cy+Math.sin(angle)*r/Math.sqrt(ratio);fixed[i]=true;
  }
 }
 // 重新平衡：碰撞分离倾向于沿纵向推开，内容会越推越高，最终成一条竖带。
 // 这里交替执行「拉回目标宽高比」与「再做一轮分离」，直到宽高比贴合面板，且分离不再产生新重叠。
 {
  const spanOf=values=>values.length?Math.max(...values)-Math.min(...values):0;
  const meanOf=values=>values.reduce((a,b)=>a+b,0)/Math.max(1,values.length);
  for(let pass=0;pass<7;pass+=1){
   const spanX=Math.max(1,spanOf(xs)),spanY=Math.max(1,spanOf(ys)),current=spanX/spanY,goal=targetAspect;
   // 先算横向拉伸比，再按“拉伸后的新尺寸”决定是否还需要整体缩小，避免把拉伸成果又压回去。
   // 拉伸方向：图太窄太高（current<goal）时要拉宽，所以拉伸比是 goal/current，不能反过来。
   const stretch=Math.max(.6,Math.min(1.7,goal/current)),nextW=spanX*stretch,nextH=spanY;
   const shrink=Math.min(1,budgetW/nextW,budgetH/nextH),meanX=meanOf(xs),meanY=meanOf(ys);
   if(Math.abs(stretch-1)<.04&&shrink>=1)break;
   for(let i=0;i<count;i+=1){
    if(fixed[i])continue;
    xs[i]=meanX+(xs[i]-meanX)*stretch*shrink;ys[i]=meanY+(ys[i]-meanY)*shrink;
   }
   separate(90);
  }
 }
 // 已固定的节点最后回放到原始坐标，保证拖动结果和保存的布局一致。
 for(let i=0;i<count;i+=1){const point=overrides[ids[i]];if(validPoint(point)){xs[i]=point.x;ys[i]=point.y;}}
 // 画布按内容收紧：外框留出节点半径、标签和留白的余量，不用固定基准宽高把图挤小。
 const minX=Math.min(0,...xs),maxX=Math.max(0,...xs),minY=Math.min(0,...ys),maxY=Math.max(0,...ys);
 // 画布尺寸取内容外框，宽度贴合视口宽高比（内容比面板窄时就补到面板比例，由适配视图居中）。
 const pad=NODE_R+CANVAS_PAD;
 const contentW=(maxX-minX)+pad*2,contentH=(maxY-minY)+pad*2;
 // 画布取内容外框再留一档余量：内容比面板宽高比更“扁”时按比例补齐，让适配视图后图形居中而不是缩在角落。
 const width=Math.ceil(Math.max(contentW,Math.min(contentH*targetAspect,budgetW)));
 const height=Math.ceil(Math.max(contentH,Math.min(contentW/targetAspect,budgetH)));
 const positions=new Map();
 for(let i=0;i<count;i+=1)positions.set(ids[i],{x:Math.round(xs[i]-minX+NODE_R+CANVAS_PAD),y:Math.round(ys[i]-minY+NODE_R+CANVAS_PAD)});
 for(let i=0;i<count;i+=1){const point=overrides[ids[i]];if(validPoint(point))positions.set(ids[i],{x:Math.round(point.x),y:Math.round(point.y)});}
 return {positions,width,height,cell,degree:new Map(ids.map((id,i)=>[id,adj[i].length]))};
}
export function graphHTML(graph,options={}){
 const view=selectGraph(graph,options),names=new Map(graph.nodes.map(n=>[n.id,n.title])),selected=graph.nodes.find(n=>n.id===options.selected),relations=selected?graph.edges.filter(edge=>(options.kinds||kinds).includes(edge.kind)&&(edge.source===selected.id||edge.target===selected.id)):[],tags=[...new Set(graph.nodes.flatMap(n=>n.tags))].sort((a,b)=>a.localeCompare(b)),scale=options.zoom||1;
 const {positions,width,height,degree,cell}=graphLayout(view.nodes,options.positions,view.edges,{viewportW:options.viewportW,viewportH:options.viewportH});
 const neighbours=id=>degree.get(id)||0;
 const lines=view.edges.filter(x=>x.source!==x.target).map((edge,index)=>{
  const a=positions.get(edge.source),b=positions.get(edge.target);if(!a||!b)return '';
  // 终点缩到圆边，避免箭头压进节点圆盘；index 用于错开流光动画延迟。
  const dx=b.x-a.x,dy=b.y-a.y,dist=Math.hypot(dx,dy)||1,ux=dx/dist,uy=dy/dist,x1=a.x+ux*20,y1=a.y+uy*20,x2=b.x-ux*20,y2=b.y-uy*20,hot=options.selected&&(edge.source===options.selected||edge.target===options.selected);
  return `<line x1="${x1.toFixed(1)}" y1="${y1.toFixed(1)}" x2="${x2.toFixed(1)}" y2="${y2.toFixed(1)}" data-graph-source="${e(edge.source)}" data-graph-target="${e(edge.target)}" class="graph-edge graph-edge-${e(edge.kind)}${hot?' hot':''}" style="--edge-delay:${(index%12)*0.18}s;--edge-scale:${Math.max(1,1/Math.max(.4,scale)).toFixed(2)}" marker-end="url(#graph-arrow)" />`;
 }).join('');
 const rank=new Map([...view.nodes].sort((a,b)=>neighbours(b.id)-neighbours(a.id)).map((node,index)=>[node.id,index]));
 const circles=view.nodes.map((node,index)=>{
  const p=positions.get(node.id),deg=neighbours(node.id),isCenter=node.id===options.center,isSel=node.id===options.selected;
  // 半径按连接数分档：0 度节点最小，中枢页面最大，视觉权重与真实权重一致。
  const k=cell/96,r=(isCenter?22:deg>=12?19:deg>=8?17:deg>=4?15:deg>=1?13:10)*k,ring=r+6*k,glow=r+13*k,label=node.title||t('emptyTitle');
  // 画布缩小后标签会退化成像素点：按反比补足字号，保证筛出的主要页面在全局视图里仍可读。
  // 标签按屏幕像素恒定显示（与 GitHub 一致），缩放只影响圆盘；枢纽页面字重更重，形成层级。
  // 标签与图形同比例缩放，字号只按连接度分档，避免缩放时刻度与布局对不上。
  const labelScale=(deg>=8?1.2:deg>=4?1.1:deg>=1?1:.95)*(cell/96);
  const place=rank.get(node.id)<Math.max(6,Math.round(view.nodes.length*.2));
  return `<g class="graph-node ${isSel?'selected':''} ${isCenter?'center':''} ${deg>=4?'major':deg?'minor':'leaf'}" data-graph-drag="${e(node.id)}" data-x="${p.x}" data-y="${p.y}" data-action="graphSelect" data-id="${e(node.id)}" transform="translate(${p.x} ${p.y})">
 <g class="graph-node-body" style="--node-delay:${Math.min(index,24)*0.03}s">
 <circle class="graph-node-glow" r="${glow}"/>
 <circle class="graph-node-ring" r="${ring}"/>
 <circle class="graph-node-disc" r="${r}"/>
 <text class="graph-node-label ${place?'side':''}" ${place?`x="${r+7}" y="${Math.round(r*.36)}" text-anchor="start"`:`y="${r+16}" text-anchor="middle"`} style="--label-scale:${labelScale.toFixed(2)}">${e(label.slice(0,20))}</text></g><title>${e(label)}</title></g>`;
 }).join('');
 const relationList=relations.map(edge=>{const outgoing=edge.source===selected.id,other=outgoing?edge.target:edge.source,loc=edge.locations?.[0]||{};return `<li><div><span class="graph-direction">${e(t(outgoing?'graphOutgoing':'graphIncoming'))}</span><button type="button" data-action="page" data-id="${e(other)}">${e(names.get(other)||other)}</button></div><small>${e(kindLabel(edge.kind))}${loc.nodeId||loc.blockId?` · ${e(t('graphBlock'))} ${e(String(loc.nodeId||loc.blockId).slice(0,6))}`:''}</small><p>${e(loc.text||'')}</p></li>`;}).join('');
 const kindsSelected=options.kinds||kinds;
 return `<section class="graph-workspace"><header class="graph-heading"><div><span class="graph-eyebrow">${e(t('graphWorkspace'))}</span><h1>${e(t(options.center?'graphLocal':'graphTitle'))}</h1><p>${e(t('graphDescription'))}</p></div><div><button type="button" class="button plain" data-action="graphRefresh">${e(t('graphRefresh'))}</button><button type="button" class="button plain" data-action="graphGlobal">${e(t('graphAll'))}</button></div></header>
 <div class="graph-filters"><label>${e(t('search'))}<input id="graph-query" type="search" value="${e(options.query||'')}" placeholder="${e(t('graphSearch'))}"></label><label>${e(t('tag'))}<select id="graph-tag"><option value="">${e(t('graphAllTags'))}</option>${tags.map(tag=>`<option value="${e(tag)}" ${options.tag===tag?'selected':''}>${e(tag)}</option>`).join('')}</select></label>${options.center?`<label>${e(t('graphDistance'))}<select id="graph-hops"><option value="1" ${options.hops===1?'selected':''}>${e(t('graphOneHop'))}</option><option value="2" ${options.hops===2?'selected':''}>${e(t('graphTwoHops'))}</option></select></label>`:''}<fieldset><legend>${e(t('graphRelations'))}</legend>${kinds.map(kind=>`<label><input type="checkbox" data-graph-kind="${kind}" ${kindsSelected.includes(kind)?'checked':''}>${e(kindLabel(kind))}</label>`).join('')}</fieldset></div>
 <p class="graph-count">${e(t('graphShowing'))} ${view.nodes.length} / ${view.total} ${e(t('graphPages'))}${view.truncated?' · '+e(t('graphLimited')):''}</p>
 <div class="graph-grid"><div class="graph-primary"><div class="graph-canvas-toolbar"><span>${e(t('graphCanvasHint'))}</span><div class="graph-zoom-controls"><button type="button" data-action="graphZoomOut" aria-label="${e(t('mindmapZoomOut'))}">−</button><button type="button" data-action="graphZoomReset" title="${e(t('graphFit'))}">${Math.round(scale*100)}%</button><button type="button" data-action="graphZoomIn" aria-label="${e(t('mindmapZoomIn'))}">＋</button><button type="button" data-action="graphFit" aria-label="${e(t('graphFit'))}">${e(t('graphFit'))}</button></div></div><div class="graph-canvas is-panning" data-graph-width="${width}" data-graph-height="${height}" tabindex="0" aria-label="${e(t('graphCanvas'))}"><svg class="graph-svg" style="--graph-scale:${scale};--graph-width:${width}px;--graph-height:${height}px" aria-hidden="true"><defs><marker id="graph-arrow" viewBox="0 0 10 10" refX="18" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 0 0 L 10 5 L 0 10 z" /></marker></defs><g class="graph-layer" data-graph-layer>${lines}${circles}</g></svg><div class="graph-drag-handle">${e(t('graphPanHint'))}</div></div></div><div class="graph-side"><div class="graph-node-list"><h2>${e(t('graphPageList'))}</h2>${view.nodes.length?view.nodes.map(n=>`<button type="button" data-action="graphSelect" data-id="${e(n.id)}" class="${n.id===options.selected?'selected':''}">${e(n.title||t('emptyTitle'))}</button>`).join(''):`<p>${e(t('graphEmpty'))}</p>`}</div>
 <aside class="graph-details">${selected?`<h2>${e(selected.title||t('emptyTitle'))}</h2><div class="graph-detail-actions"><button type="button" class="button small" data-action="page" data-id="${e(selected.id)}">${e(t('graphOpenPage'))}</button><button type="button" class="button small" data-action="graphFocus" data-id="${e(selected.id)}">${e(t('graphFocus'))}</button></div><h3>${e(t('graphConnections'))} · ${relations.length}</h3><ul class="graph-relations">${relationList||`<li>${e(t('graphNoConnections'))}</li>`}</ul>`:`<h2>${e(t('graphSelectPage'))}</h2><p>${e(t('graphSelectHint'))}</p>`}<h3>${e(t('graphIssues'))} · ${view.issues.length}</h3><ul class="graph-issues">${view.issues.slice(0,50).map(issue=>`<li><button type="button" data-action="page" data-id="${e(issue.source)}">${e(names.get(issue.source)||issue.source)}</button><small>${e(t(issue.reason==='ambiguous'?'graphAmbiguous':'graphMissing'))}：${e(issue.value)}</small><p>${e(issue.text||'')}</p></li>`).join('')||`<li>${e(t('graphNoIssues'))}</li>`}</ul>${view.issues.length>50?`<p>${e(t('graphIssuesLimited'))}</p>`:''}</aside></div></div></section>`;
}
