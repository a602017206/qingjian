import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';

// 独立网页只提供剪贴板资源，不启动笔记核心或 API。
const files=new Map([['clipboard.html','text/html'],['clipboard.mjs','text/javascript'],['style.css','text/css'],['clipboard.css','text/css']]);
const port=Number(process.env.QINGJIAN_CLIP_PORT||3415);
createServer(async(req,res)=>{
 const file=req.url==='/'?'clipboard.html':req.url.slice(1);
 if(req.method!=='GET'||!files.has(file)){res.writeHead(404).end();return;}
 try{
  const data=await readFile(new URL('../dist/'+file,import.meta.url));
  res.writeHead(200,{'content-type':files.get(file)+'; charset=utf-8','x-content-type-options':'nosniff','cache-control':'no-store'}).end(data);
 }catch{res.writeHead(500).end();}
}).listen(port,'127.0.0.1',()=>console.log(`剪贴板已启动 http://127.0.0.1:${port}/clipboard.html`));
