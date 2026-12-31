// node render.mjs <pt|en> [out folder] [fps] [workers]
// Photographs the film scene by scene, in parallel, and joins the scenes with the soundtrack. A scene already rendered is kept: delete its file to make it again.
import {createRequire} from 'node:module';import fs from 'node:fs';import path from 'node:path';import {spawn,execFileSync} from 'node:child_process';import {once} from 'node:events';
const {chromium}=createRequire(import.meta.url)('playwright');
const [lang='en',out='out',fps='60',workers='3']=process.argv.slice(2),F=+fps,here=import.meta.dirname,dir=path.resolve(out),seg=path.join(dir,`${lang}-${fps}`);fs.mkdirSync(seg,{recursive:true});
const cuts=[0,7.2,12,18,24,28.8,33.6,38.4,45.6,50.4,55.2,60,62.4,67.2,72,79.2],jobs=cuts.slice(1).map((b,i)=>({a:cuts[i],b,file:path.join(seg,`${String(i).padStart(2,'0')}.mp4`)})).filter(j=>!fs.existsSync(j.file)).sort((x,y)=>(y.b-y.a)-(x.b-x.a));
const run=async()=>{const br=await chromium.launch(),p=await br.newPage({viewport:{width:1920,height:1080}});p.on('pageerror',e=>{console.error(e);process.exit(1)});await p.goto('file://'+path.join(here,`film-${lang}.html`));await p.evaluate(()=>ready);const cdp=await p.context().newCDPSession(p);
for(let j;(j=jobs.shift());){const tmp=j.file+'.part.mp4',ff=spawn('ffmpeg',['-y','-loglevel','error','-f','image2pipe','-c:v','mjpeg','-framerate',fps,'-i','-','-c:v','libx264','-preset','veryfast','-crf','8','-pix_fmt','yuv420p','-threads','1',tmp],{stdio:['pipe','inherit','inherit']});
for(let f=Math.round(j.a*F);f<Math.round(j.b*F);f++){await p.evaluate(t=>new Promise(r=>{frame(t);requestAnimationFrame(()=>r())}),f/F);const {data}=await cdp.send('Page.captureScreenshot',{format:'jpeg',quality:98,optimizeForSpeed:true});if(!ff.stdin.write(Buffer.from(data,'base64')))await once(ff.stdin,'drain')}
ff.stdin.end();const [code]=await once(ff,'close');if(code)process.exit(code);fs.renameSync(tmp,j.file);console.log(lang,j.a,'→',j.b)}await br.close()};
const t0=Date.now();await Promise.all(Array.from({length:+workers},run));console.log('pictures',Math.round((Date.now()-t0)/1000),'s');
const list=path.join(seg,'list.txt'),wav=path.join(dir,'music.wav');fs.writeFileSync(list,cuts.slice(1).map((_,i)=>`file '${String(i).padStart(2,'0')}.mp4'`).join('\n'));
if(!fs.existsSync(wav))execFileSync('python3',[path.join(here,'music.py'),wav],{stdio:'inherit'});
// Two files: one to keep, and one under the 10 MB that GitHub accepts in a comment or in the editor of a README. The grain is mostly
// smoothed out: it is there against bands in the dark, and it costs more than everything else.
const src=['-y','-loglevel','error','-f','concat','-safe','0','-i',list],sound=['-i',wav,'-c:a','aac'],x264=['-c:v','libx264','-pix_fmt','yuv420p','-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709'],end=['-shortest','-movflags','+faststart'],ff=a=>execFileSync('ffmpeg',a,{stdio:'inherit',cwd:seg});
ff([...src,...sound,'-b:a','192k','-vf','hqdn3d=1:1:4:4',...x264,'-preset','medium','-crf','20',...end,path.join(dir,`nocthly-${lang}-hq.mp4`)]);
const small=['-vf','hqdn3d=1.5:1.5:6:6',...x264,'-preset','slow','-aq-mode','3','-b:v','850k','-maxrate','4M','-bufsize','8M'];
ff([...src,...small,'-pass','1','-an','-f','null','-']);
ff([...src,...sound,'-b:a','112k',...small,'-pass','2',...end,path.join(dir,`nocthly-${lang}.mp4`)]);
