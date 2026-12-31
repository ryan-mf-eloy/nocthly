// node still.mjs <lang> <out.png> <t...>: a contact sheet of moments.
import {createRequire} from 'node:module';import path from 'node:path';import fs from 'node:fs';import {execFileSync} from 'node:child_process';
const {chromium}=createRequire(import.meta.url)('playwright');const [lang,o,...ts]=process.argv.slice(2);const dir=o+'.d';fs.rmSync(dir,{recursive:true,force:true});fs.mkdirSync(dir,{recursive:true});
const b=await chromium.launch();const p=await b.newPage({viewport:{width:1920,height:1080}});p.on('pageerror',e=>console.log('ERR',e.message));p.on('console',m=>console.log(m.text()));await p.goto('file://'+path.resolve(import.meta.dirname,`film-${lang}.html`));await p.evaluate(()=>ready);
let i=0,t0=Date.now();for(const t of ts){await p.evaluate(t=>frame(t),+t);await p.screenshot({path:`${dir}/${String(i++).padStart(3,'0')}.png`})}console.log('ms/frame',(Date.now()-t0)/ts.length);await b.close();
if(ts.length>1)execFileSync('ffmpeg',['-y','-loglevel','error','-i',`${dir}/%03d.png`,'-vf',`scale=960:-1,tile=3x${Math.ceil(ts.length/3)}:padding=8:color=0x333333`,'-frames:v','1',o]);else fs.copyFileSync(`${dir}/000.png`,o)
