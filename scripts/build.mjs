import { build } from 'esbuild';
import { mkdir,copyFile } from 'node:fs/promises';
await mkdir('dist',{recursive:true});
await build({entryPoints:['ui/web/app.mjs','ui/web/clipboard.mjs'],outdir:'dist',outExtension:{'.js':'.mjs'},bundle:true,format:'esm',target:['es2022'],minify:true,legalComments:'none'});
for(const file of ['index.html','clipboard.html','style.css','clipboard.css'])await copyFile(`ui/web/${file}`,`dist/${file}`);
await copyFile('src-tauri/icons/128x128.png','dist/qingjian.png');
console.log('共享界面构建完成');
