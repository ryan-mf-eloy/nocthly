// Moves the film. frame(t) draws the moment t, in seconds, always the same way, so it can be photographed frame by frame.
// Everything falls on the beat: 100 per minute, 2.4 s per bar.
const $=q=>document.querySelector(q),$$=(q,r=document)=>[...r.querySelectorAll(q)],id=n=>document.getElementById(n);
const cl=(v,a=0,b=1)=>Math.min(Math.max(v,a),b),mix=(a,b,p)=>a+(b-a)*p,TAU=Math.PI*2;
const out=p=>1-(1-p)**3,out5=p=>1-(1-p)**5,into=p=>p**3,io=p=>p<.5?4*p**3:1-(-2*p+2)**3/2,io5=p=>p<.5?16*p**5:1-(-2*p+2)**5/2,lin=p=>p;
const P=(t,a,d=.6,e=out)=>e(cl((t-a)/d));
const sp=(t,r=.5,z=.78)=>{if(t<=0)return 0;const w=TAU/r;if(z>=1)return 1-Math.exp(-w*t)*(1+w*t);const d=w*Math.sqrt(1-z*z);return 1-Math.exp(-z*w*t)*(Math.cos(d*t)+z*w/d*Math.sin(d*t))};
const SP=(t,a,r,z)=>sp(t-a,r,z);
/** In at a, out at b. */
const IO=(t,a,b,i=.4,o=.3)=>P(t,a,i)*(1-P(t,b,o,lin));
const vis=(e,o)=>{e.style.visibility=o>.003?'inherit':'hidden';e.style.opacity=o>.997?1:cl(o)};
const tr=(e,{x=0,y=0,s=1,r=0,o,b,t3=''}={})=>{e.style.transform=`${t3}translate(${x}px,${y}px)${r?` rotate(${r}deg)`:''}${s!==1?` scale(${s})`:''}`;if(o!==undefined)vis(e,o);if(b!==undefined)e.style.filter=b>.15?`blur(${b.toFixed(2)}px)`:''};
/** Values that go from one state to the next, each move from wherever the one before is. */
const moves=(t,start,list)=>{const v={...start};for(const [a,d,to,z] of list){if(t<=a)break;const p=z?SP(t,a,d,z):P(t,a,d,io);for(const k in to)v[k]=k==='s'&&!z?Math.exp(mix(Math.log(v[k]),Math.log(to[k]),p)):mix(v[k],to[k],p)}return v};

const T={logo:7.2,desk:9.6,eff:28.8,meet:33.6,hide:45.6,day:50.4,notes:55.2,shots:57.6,rec:60,conn:62.4,words:67.2,end:72,lock:74.4,over:79.2};

// ---- Pictures made once
const skyC=id('sky'),SK=skyC.getContext('2d');
function sky(t,tint,lum){const W=320,H=180;SK.globalCompositeOperation='source-over';SK.fillStyle='#07070d';SK.fillRect(0,0,W,H);SK.globalCompositeOperation='lighter';
const c=[[[74,64,190],[168,70,130],[30,60,150],[230,120,90]],[[24,80,120],[60,150,130],[40,50,150],[120,90,220]],[[130,40,110],[220,90,80],[70,40,150],[240,160,90]]][tint];
[[.2,.25,.55],[.82,.62,.5],[.6,.05,.42],[.35,.95,.4]].forEach(([x,y,r],i)=>{const X=W*(x+.09*Math.sin(t*.31+i*2)),Y=H*(y+.12*Math.cos(t*.27+i*1.7)),R=W*r,g=SK.createRadialGradient(X,Y,0,X,Y,R),k=.5*lum;const a=c[i];g.addColorStop(0,`rgba(${a},${k})`);g.addColorStop(.45,`rgba(${a},${k*.36})`);g.addColorStop(1,`rgba(${a},0)`);SK.fillStyle=g;SK.fillRect(0,0,W,H)})}
function grain(){const c=document.createElement('canvas');c.width=c.height=256;const g=c.getContext('2d'),d=g.createImageData(256,256);let s=7;for(let i=0;i<d.data.length;i+=4){s=(s*16807)%2147483647;const v=s%256;d.data[i]=d.data[i+1]=d.data[i+2]=v;d.data[i+3]=255}g.putImageData(d,0,0);id('grain').style.background=`url(${c.toDataURL()})`}

// ---- The face
const FC={};$$('.fc').forEach(e=>FC[e.dataset.face]={svg:e,el:e.querySelector('.el'),er:e.querySelector('.er'),no:e.querySelector('.no'),mo:e.querySelector('.mo')});
const blinkAt=(t,...a)=>a.reduce((v,b)=>Math.min(v,1-Math.max(0,1-Math.abs(t-b)/.09)),1);
function face(n,{open=1,look=0,up=0,smile=1,nose=1,wink=0}={}){const f=FC[n],h=8*Math.max(open,.02),dx=look*5,dy=up*4,y=30+dy;
f.el.setAttribute('d',`M${22+dx} ${y-h}V${y+h}`);
if(wink>.02){const q=wink*7;f.er.setAttribute('d',`M${70+dx} ${mix(y,y+3,wink)}Q${78+dx} ${y-q} ${86+dx} ${mix(y,y+3,wink)}`)}else f.er.setAttribute('d',`M${78+dx} ${y-h}V${y+h}`);
f.el.style.opacity=f.er.style.opacity=open>.01?1:0;
f.no.setAttribute('d',`M${52+dx*.7} 20v32c0 5-4 7-10 6`);f.no.setAttribute('pathLength',1);f.no.style.strokeDasharray=`${nose} 2`;f.no.style.opacity=nose>.02?1:0;
const w=mix(6,30,cl(smile)),d=mix(0,13.5,cl(smile,0,1.4));f.mo.setAttribute('d',`M${50-w} ${68+dy*.3}C${50-w*.66} ${68+d*1.34} ${50+w*.66} ${68+d*1.34} ${50+w} ${68+dy*.3}`);f.mo.style.opacity=smile>.02?1:0}

// ---- Shapes
/** The notch: concave shoulders, round bottom, hanging from y. */
const notch=(cx,y,w,h,a,b)=>{b=Math.min(b,h/2,w/2);const l=cx-w/2,r=cx+w/2,k=.6;return `M${l-a} ${y}C${l-a*(1-k)} ${y} ${l} ${y+a*(1-k)} ${l} ${y+a}V${y+h-b}C${l} ${y+h-b*(1-k)} ${l+b*(1-k)} ${y+h} ${l+b} ${y+h}H${r-b}C${r-b*(1-k)} ${y+h} ${r} ${y+h-b*(1-k)} ${r} ${y+h-b}V${y+a}C${r} ${y+a*(1-k)} ${r+a*(1-k)} ${y} ${r+a} ${y}Z`};
function cap(n,t,a,b,{rise=44,step=.045,d=.75}={}){const e=typeof n==='string'?id(n):n;if(t<a||t>b+.7){e.style.visibility='hidden';return}e.style.visibility='inherit';(e._w||(e._w=$$('.w',e))).forEach((w,i)=>{const p=P(t,a+i*step,d,out5),q=P(t,b+i*.014,.34,into);tr(w,{y:(1-p)*rise-q*26,o:p*(1-q),b:(1-p)*13+q*9})})}
const CLOSED={w:185,h:32,a:6,b:10},EARS={w:330,h:32,a:7,b:12},HOME={w:680,h:216,a:16,b:26},TALL={w:680,h:440,a:16,b:26};

// ---- Navigation pill
const NI=$$('#nav .it'),NS=$('#nav .sel');let NW=[];
function nav(sel,y,o,s=1){let x=5;const n=id('nav'),L=[];NI.forEach((e,i)=>{const p=cl(1-Math.abs(sel-i)),w=32+p*(NW[i]+7);e.style.left=x+'px';e.style.width=w+'px';e.style.opacity=.6+.4*p;e.querySelector('b').style.opacity=p;L.push([x,w]);x+=w+2});const i=Math.floor(sel),f=sel-i,a=L[i],b=L[Math.min(i+1,6)];NS.style.left=mix(a[0],b[0],f)+'px';NS.style.width=mix(a[1],b[1],f)+'px';const W=x+3;n.style.width=W+'px';n.style.left=380-W/2+'px';n.style.top=y+'px';tr(n,{s,o})}

// ---- The Mac and its camera
const camera=(e,c)=>{e.style.transform=`translate3d(${c.sx}px,${c.sy}px,${c.z||0}px) rotateX(${c.rx||0}deg) rotateY(${c.ry||0}deg) scale(${c.s/2}) translate(${-c.x*2}px,${-c.y*2}px)`};
const CAM0={x:756,y:491,sx:960,sy:566,s:.92,rx:0,ry:0};
const CAMS=[[9.6,2.4,{s:.985}],[12,1.7,{s:1.58,x:756,y:120,sx:960,sy:330}],[14.35,1.6,{s:1.3,y:330,sy:430}],[16.2,1.6,{s:1.34}],[18,1.5,{s:1.6,y:220,sy:428}],[21,2.8,{s:1.63}],[24,1.2,{s:1.78,x:700,y:226,sx:900,sy:430}],[26.6,1.4,{s:1.7,x:740,sx:940}],[28.09,.001,{x:960,y:414,sx:1314,sy:749.6}],[28.1,.8,{s:7,sx:960,sy:560}],
[33.59,.001,{x:756,y:440,sx:960,sy:500,s:.98}],[33.6,2.2,{s:1.06}],[35.7,1.8,{s:1.13,y:400,sy:470}],[38.3,1.5,{s:1.6,y:220,sy:428}],[41,2.4,{s:1.7,x:790,sx:985}],[43.6,1.5,{s:1.66,x:756,sx:960}],[45,.7,{s:1.2,y:300,sy:430}],
[71.99,.001,{...CAM0,s:1.02,y:420,sy:520}],[72,1.1,{s:1.1}],[73.29,.001,{y:14,sy:73.4}],[73.3,1.12,{s:15,sy:420}]];
const cam=t=>moves(t,CAM0,CAMS);
const SHAPES=[[12,.46,HOME,.76],[18.1,.42,TALL,.84],[33.58,.001,CLOSED,1],[34.0,.46,EARS,.7],[37.15,.2,{w:352,h:36,b:14},.8],[37.3,.4,EARS,.6],[38.4,.48,TALL,.78],[71.98,.001,HOME,1],[72.6,.4,CLOSED,.9]];

const E={};['bub','read1','read2','srcs','appr','sendb','notb','sentb','tick','ptr','ring','scroll','sug','calm','shots','gsrc','fly','flash','dim','earL','pface','pgHome','pgAsst','pgMeet','pshape','pshadow','docw','callw','typed','caret','keys','tpad','cover','shade','nshots'].forEach(n=>E[n]=id(n));
let SEND;
const AW=$$('#desk .aw'),ISR=$$('#desk .isr'),GW=$$('#desk .gw'),SAY=$$('#pgMeet .say');
const waves=(t,on)=>$$('.wave').forEach(w=>[...w.children].forEach((b,i)=>{const v=on*(.35+.65*Math.abs(Math.sin(t*5.2+i*1.1)*Math.cos(t*2.3+i*.7)));b.style.transform=`scaleY(${.16+.84*v})`}));

function desk(t){const s=id('desk'),on=(t>=T.desk&&t<T.eff)||(t>=T.meet&&t<T.hide)||(t>=T.end&&t<T.lock);if(!on){s.style.visibility='hidden';return}s.style.visibility='visible';
const c=cam(t),meet=t>=T.meet&&t<T.end;camera(id('cam'),c);
const dive=P(t,28.35,.45,lin);s.style.opacity=t<T.eff&&t>28?1-dive:1;s.style.filter=dive>0&&t<T.eff?`blur(${dive*14}px)`:'';
E.docw.style.visibility=meet?'hidden':'inherit';const dof=t<T.eff?5*P(t,12.3,.8)*(1-P(t,14.3,.7,io))+7*P(t,18.3,.8,io):0;E.docw.style.filter=dof>.1?`blur(${dof.toFixed(2)}px)`:'';E.callw.style.visibility=meet?'inherit':'hidden';
// The black of the opening folds into the notch.
const cv=P(t,T.desk,1.05,io5);if(t<T.desk+1.1){const nx=c.sx+(756-c.x)*c.s,ny=c.sy-c.y*c.s;E.cover.setAttribute('d',notch(mix(960,nx,cv),mix(-40,ny,cv),mix(2100,185*c.s,cv),mix(1200,32*c.s,cv),mix(0,6*c.s,cv),mix(0,10*c.s,cv)+90*Math.sin(cv*Math.PI)));E.cover.style.visibility='inherit'}else E.cover.style.visibility='hidden';
// Shape
const g=moves(t,CLOSED,SHAPES),op=cl((g.h-32)/180);E.pshape.style.clipPath=`path('${notch(380,-2,g.w,g.h+2,g.a,g.b)}')`;
tr(E.pshadow,{o:op*.75});E.pshadow.style.height=Math.max(g.h-20,20)+'px';
const sel=meet?2:t>=T.end?0:P(t,17.8,.62,io);nav(sel,g.h+10-(1-op)*26,t>=T.end?1-P(t,72.55,.16,lin):meet?P(t,38.75,.35):P(t,12.3,.35),.86+.14*(meet?SP(t,38.75,.42,.7):SP(t,12.3,.42,.7)));
// Home
const h1=P(t,12.1,.45),hx=P(t,17.75,.6,io);if(t<19||t>=T.end)tr(E.pgHome,{x:t<19?-hx*90:0,y:(1-h1)*-14,o:t<19?h1*(1-hx):1-P(t,72.55,.14,lin),b:t<19?(1-h1)*9+hx*7:P(t,72.55,.14)*7});else vis(E.pgHome,0);
face('home',{open:blinkAt(t,13.3,16.4),look:.7*Math.sin(cl((t-13.6)/1.4)*TAU),smile:1});
// The document goes on
const tx=TX.docType,n=t<T.end?Math.floor(cl((t-14.7)/4.6)*tx.length):tx.length;if(E.typed._n!==n){E.typed.textContent=tx.slice(0,n);E.typed._n=n}E.caret.style.opacity=t>14.7&&t<19.3?1:(t*1.7%1)<.55?1:0;
// Keys
const kp=[11.4,11.7,12];if(t<13.6){E.keys.style.visibility='inherit';[...E.keys.children].forEach((k,i)=>{const p=SP(t,10.35+i*.07,.55,.7),d=P(t,kp[i],.09)*(1-P(t,12.35,.22)),q=P(t,12.7+i*.04,.4,into);tr(k,{y:(1-p)*170+d*11+q*190,s:1-d*.045,o:cl(p*1.6)*(1-q)});k.style.filter=`brightness(${1+d*.5})`})}else E.keys.style.visibility='hidden';
// Two fingers
const tp=IO(t,16.95,18.75,.5,.35);if(tp>0){tr(E.tpad,{y:(1-P(t,16.95,.6,out5))*70,o:tp});const m=P(t,17.72,.66,io),pr=P(t,17.45,.2)*(1-P(t,18.45,.2));['tp1','tp2'].forEach((k,i)=>tr(id(k),{x:258-m*170+i*66,y:96+i*-14-Math.sin(m*Math.PI)*8,s:.8+.2*pr,o:.25+.75*pr}))}else vis(E.tpad,0);
// Assistant
if(t>17.7&&t<T.eff){tr(E.pgAsst,{x:(1-hx)*90,o:hx,b:(1-hx)*7});
const b=SP(t,19.5,.45,.72);tr(E.bub,{x:(1-b)*40,s:.86+.14*b,o:P(t,19.5,.2)});E.bub.style.transformOrigin='100% 50%';
tr(E.read1,{y:(1-P(t,20,.35))*8,o:IO(t,20,20.75,.3,.2)});tr(E.read2,{y:(1-P(t,20.85,.35))*8-P(t,21.5,.2)*6,o:IO(t,20.85,21.45,.3,.2)});$$('.shim').forEach(e=>e.style.backgroundPosition=`${100-((t*.9)%1)*100}% 0`);
tr(E.srcs,{y:(1-P(t,21.6,.35))*6,o:P(t,21.6,.35)});
AW.forEach((w,i)=>tr(w,{o:P(t,21.8+i*.05,.3),b:(1-P(t,21.8+i*.05,.3))*4}));ISR.forEach((w,i)=>{const p=P(t,22.5+i*.16,.5,out5);tr(w,{y:(1-p)*14,o:p})});
tr(E.scroll,{y:-P(t,24,.8,io)*150});tr(E.appr,{y:(1-P(t,24.15,.7,out5))*26,o:P(t,24.15,.4)});
const done=P(t,26.42,.22);tr(E.sendb,{s:1-.06*P(t,26.4,.07)*(1-P(t,26.5,.1)),o:1-done});tr(E.notb,{o:1-done});E.sendb.style.background=t>25.9&&t<26.7?'#e9e9f2':'#fff';tr(E.sentb,{x:(1-P(t,26.55,.4,out5))*-8,o:P(t,26.55,.25)});E.tick.style.strokeDashoffset=1-P(t,26.65,.35)}else vis(E.pgAsst,0);
// Pointer
const pp=P(t,24.75,1.25,io),pq=P(t,27,.9,io),px=mix(mix(1080,SEND.x,pp),900,pq),py=mix(mix(520,SEND.y,pp)-Math.sin(pp*Math.PI)*34,560,pq);tr(E.ptr,{x:px,y:py,s:1-.14*P(t,26.36,.06)*(1-P(t,26.46,.12)),o:IO(t,24.75,27.6,.3,.3)});const rg=P(t,26.4,.5);tr(E.ring,{x:SEND.x-20,y:SEND.y-20,s:.2+1.1*rg,o:t>26.4?(1-rg)*.9:0});
// Meeting
const mt=t>=T.meet&&t<T.hide;tr(E.earL,{o:mt?P(t,34.15,.3)*(1-P(t,38.4,.12,lin)):0});waves(t,1);
if(mt){const sB=P(t,36,.55,io5);const A=$('#callw .slA'),B=$('#callw .slB');tr(A,{x:-sB*886});tr(B,{x:(1-sB)*886});id('spk').style.boxShadow=`inset 0 0 0 ${2.5+1.2*Math.sin(t*9)}px rgba(255,255,255,${.75+.2*Math.sin(t*7)})`;
tr(E.flash,{o:t>36.6?(1-P(t,36.6,.42))*.95:0});const f=P(t,36.66,.72,io);if(t>36.6&&t<37.42){const s=mix(1,.032,f);tr(E.fly,{x:mix(190,756-14,f),y:mix(213,12,f)-Math.sin(f*Math.PI)*-30,s,r:Math.sin(f*Math.PI)*-7,o:1-P(t,37.3,.1)});E.fly.style.filter=`drop-shadow(0 ${20/s*.3}px ${40}px #000a)`}else vis(E.fly,0);
const mm=P(t,38.5,.45);tr(E.pgMeet,{y:(1-mm)*-12,o:mm,b:(1-mm)*9});const sec=t<38.4?23*60+51+Math.floor(t-34):t<40.4?23*60+40:23*60+58+Math.floor(t-41);$$('.mtime').forEach(e=>e.textContent=`${Math.floor(sec/60)}:${String(sec%60).padStart(2,'0')}`);
const ys=[0,150,206];SAY.forEach((e,i)=>{const a=[38.75,39.75,40.5][i],p=P(t,a,.5,out5);tr(e,{y:ys[i]+(1-p)*16,o:p});(e._w||(e._w=$$('.sw',e))).forEach((w,j)=>w.style.opacity=mix(.0,1,P(t,a+.1+j*.05,.25)));const im=e.querySelector('.inl');if(im){const q=SP(t,39.2,.5,.75);tr(im,{s:.8+.2*q,o:P(t,39.2,.3)});im.style.transformOrigin='0 0'}const hl=e.querySelector('.hl');if(hl){const q=P(t,40.95,.35);hl.style.background=`rgba(139,124,255,${.42*q})`;hl.style.color=q>.5?'#DAD4FF':''}});
const aw=P(t,41.1,.35);tr(E.calm,{y:-aw*22,s:1-aw*.3,o:P(t,38.7,.4)*(1-aw)});face('calm',{open:blinkAt(t,39.6)*(1+.15*P(t,40.8,.2)),look:-.8*P(t,40.6,.3),smile:mix(.75,1.1,P(t,40.8,.2))});
tr(E.sug,{y:(1-P(t,41.3,.6,out5))*22,o:P(t,41.3,.35)});GW.forEach((w,i)=>{const p=P(t,41.55+i*.085,.35);tr(w,{o:p,b:(1-p)*5})});tr(E.gsrc,{o:P(t,42.9,.4)});
tr(E.shots,{o:P(t,38.8,.4)});const la=SP(t,39.3,.5,.62);tr($('#shots .st0'),{x:-11*la,y:3*la,r:-13*la,o:.6});tr($('#shots .st1'),{x:12*la,y:1*la,r:11*la,o:.85});tr($('#shots .st2'),{y:(1-la)*-60,s:1+(1-la)*.5,o:P(t,39.3,.15)});const ns=t>39.45?3:2;if(E.nshots.textContent!=ns)E.nshots.textContent=ns}else{vis(E.pgMeet,0);vis(E.fly,0);vis(E.flash,0)}
// The face in the closed notch
const fo=t>=T.end?P(t,72.95,.25)*(1-P(t,73.85,.4)):(t>=T.desk&&t<12)?P(t,10.4,.1)*(1-P(t,11.95,.08)):0;tr(E.pface,{o:fo});if(fo>0)face('notch',{open:t<20?blinkAt(t,11.1):blinkAt(t,73.2),look:t<20?.9*Math.sin(cl((t-10.6)/1.3)*TAU):0,smile:1});
// Dim and words
tr(E.dim,{o:mt?.42*P(t,38.5,.8):t<T.eff?.2*P(t,12.1,.6)+.26*P(t,18,.8):0});const cs=[['cap_open',12.55,14.25],['cap_type',14.95,16.85],['cap_swipe',17.35,19.05],['cap_ask',19.75,23.65],['cap_ok',24.35,28],['cap_meet',33.85,35.75],['cap_shot',36.3,38.15],['cap_text',38.75,40.75],['cap_say',41.15,45]];cs.forEach(x=>cap(...[x[0],t,x[1],x[2]]));
E.shade.style.opacity=Math.max(...cs.map(x=>IO(t,x[1]-.2,x[2]+.2,.5,.4)))*.95}

function hook(t){const s=id('hook');if(t>=T.logo+.02){s.style.visibility='hidden';return}s.style.visibility='visible';const z=1+.085*io(cl(t/7.2)),fill=P(t,6.42,.78,io5);
tr(id('hk'),{s:z+fill*.5});id('hk').style.opacity=P(t,.05,1.1,lin)*(1-P(t,6.7,.45,lin));
const w0=620*z,h0=107*z,b=SP(t,4.8,.55,.52),peep=SP(t,3.6,.5,.7),y=170-90*z-4;let w=w0+b*150+peep*10,h=h0+b*92+peep*8;w=mix(w,2300,fill);h=mix(h,1300,fill);
id('hn').setAttribute('d',notch(960,mix(y,-60,fill),w,h,mix(22,0,fill),mix(36+b*26,0,fill)+160*Math.sin(fill*Math.PI)));id('hn').style.opacity=P(t,.05,1.1,lin);
const eyes=SP(t,3.6,.34,.6),fs=1+.72*b;const fx=0,fy=(h-h0)*.36+(z-1)*60+fill*230;FC.hook.svg.style.transformOrigin='50% 50%';tr(FC.hook.svg,{x:fx,y:fy,s:fs*(1+fill*.6),o:1-P(t,7.05,.15,lin)});
const look=t<4.7?-1.3*P(t,3.95,.14)+2.6*P(t,4.3,.14):1.3-1.3*P(t,4.72,.12);face('hook',{open:cl(eyes,0,1.15)*blinkAt(t,4.18,5.75),look,smile:SP(t,4.8,.5,.5),nose:P(t,4.8,.35)});
cap('hook1',t,.55,2.15);cap('hook2',t,2.45,4.35);cap('hook3',t,4.8,6.35,{rise:70})}

function logo(t){const s=id('logo');s.style.zIndex=5;if(t<T.logo||t>10.7){s.style.visibility='hidden';return}s.style.visibility='visible';s.style.background=t<T.desk?'#000':'transparent';
const f=P(t,9.45,1.05,io5),c=cam(t),b=SP(t,T.logo,.6,.6);const pulse=1+.03*Math.sin((t-7.2)*2);tr(id('halo'),{s:(.5+.5*out5(cl((t-7.2)/1.4)))*pulse,o:P(t,7.2,.5)*(1-P(t,9.2,.5))});
const ty=c.sy-c.y*c.s+16*c.s-365;tr(FC.logo.svg,{y:mix(0,ty,f),s:mix(.55+.45*b,22*c.s/250,f),o:1-P(t,10.4,.12)});face('logo',{open:blinkAt(t,8.55),smile:.6+.4*b,look:0});
cap('wordmark',t,7.3,9.2,{rise:90,d:.9});cap('tag',t,7.75,9.15,{step:.035,rise:26})}

function effort(t){const s=id('eff'),u=t-T.eff;if(u<0||t>=T.meet){s.style.visibility='hidden';return}s.style.visibility='visible';s.style.opacity=P(t,T.eff,.3,lin)*(1-P(t,33.35,.25,lin));
const ks=[0,.6,1.2,1.8,2.4],pos=ks.slice(1).reduce((v,a)=>v+SP(u,a,.3,.72),0),L=$$('.lvl');const lv=ks.filter(a=>u>=a).length-1;
const z=P(t,31.75,.95,io5),grow=1.18-.18*P(t,T.eff,1,out5);
tr(id('slid'),{s:grow*(1-.4*z)*(1+.02*u),y:-z*40,o:1-P(t,31.85,.4,lin),b:z*10});
L.forEach((e,i)=>{const w=e.firstElementChild||(e.innerHTML=`<span class=w>${e.textContent}</span>`,e.firstElementChild);const p=P(u,ks[i]+(i?0:.1),.4,out5),q=i<4?P(u,ks[i+1],.22,into):0;tr(w,{y:(1-p)*90-q*80,o:p*(1-q),b:(1-p)*12+q*10,s:i==4?1+.12*(1-SP(u,2.4,.5,.5)):1})});
const k=id('knob');k.style.transform=`translateX(${pos*300}px) scale(${1+.25*Math.max(...ks.map(a=>u>a?1-P(u,a,.3):0))})`;id('fill').style.width=pos*300+'px';$$('.dt').forEach((d,i)=>d.style.background=pos>=i-.05?'#fff':'#5a5a62');
const o=SP(u,2.4,.55,.7);const bw=id('bandw');bw.style.clipPath=`inset(${(1-cl(o))*50}% 0 ${(1-cl(o))*50}% 0 round 44px)`;tr(bw,{s:.94+.06*o,o:u>2.4?1:0});
const w=id('wallw');if(t>31.7){vis(w,P(t,31.75,.5));const q=P(t,31.75,1.1,out5),r=t-31.75;id('wallg').style.transform=`translate3d(${-20*r}px,${200-q*70-r*34}px,${mix(620,-120,q)}px) rotateX(${mix(30,24,q)}deg) rotateZ(${mix(-14,-9,q)}deg)`;$$('.mc').forEach((e,i)=>{const p=P(t,31.75+(i%3+Math.floor(i/3))*.045,.5);e.style.opacity=p})}else vis(w,0);
$$('#eff canvas').forEach((c,i)=>{if(i==0?(u>2.4&&t<32.5):t>31.7)draw(c,c.dataset.fx,i==0?u-2.4:t-31.4+i*.13)});cap('cap_eff',t,31.95,33.2)}

let HA,HB;
function hide(t){const s=id('hide');if(t<T.hide||t>=T.day){s.style.visibility='hidden';return}s.style.visibility='visible';const u=t-T.hide,p=P(u,.05,1.25,io),leave=P(t,49.95,.42,into);s.style.opacity=1-P(t,50.1,.28,lin);
const f=Math.sin(u*.8)*1.2;camera(HA,{x:756,y:mix(300,491,p),sx:mix(960,492,p)-leave*300,sy:mix(430,430,p),s:mix(1.2,.56,p),ry:mix(0,13,p)+f,rx:mix(0,3,p)});
camera(HB,{x:756,y:491,sx:mix(2700,1428,P(u,.25,1.25,out5))+leave*300,sy:430,s:.56,ry:-13-f,rx:3});
const g=P(t,47.9,.75,io),gh=HB._p;gh.style.opacity=1-g;gh.style.filter=g>0&&g<1?`blur(${g*22}px) brightness(${1+g*2})`:'';gh.style.transform=`scale(${1+g*.06})`;
const bA=id('bA'),bB=id('bB');bA._w=bA._w||bA.offsetWidth;bB._w=bB._w||bB.offsetWidth;tr(bA,{x:492-bA._w/2-leave*300,y:762+(1-P(t,46.7,.6,out5))*30,o:P(t,46.7,.4)});tr(bB,{x:1428-bB._w/2+leave*300,y:762+(1-P(t,47,.6,out5))*30,o:P(t,47,.4)});cap('cap_hide',t,48,49.95);cap('hide_note',t,48.25,49.95,{step:.012,rise:16})}

const HX=h=>(h-13.42)*(1920/5.05);
function day(t){const s=id('day');if(t<T.day||t>=T.notes){s.style.visibility='hidden';return}s.style.visibility='visible';const u=t-T.day,q=P(t,54.75,.45,into);tr(id('dayw'),{s:1.05-.05*P(u,0,1.4)+q*.12,o:1-q,b:q*12});
tr(id('dayh'),{y:(1-P(u,.1,.7,out5))*24,o:P(u,.1,.4)});const n=mix(13.3,15.23,P(u,.1,1.5,io))+Math.max(0,u-1.6)*.012,nx=HX(n);id('l0').style.width=1920*P(u,0,.8,io)+'px';id('l1').style.width=Math.max(nx,0)+'px';$$('.hr').forEach(e=>{const x=HX(+e.dataset.h);e.style.left=x+'px';tr(e,{y:(1-P(u,.25+x/1920*.5,.5,out5))*-16,o:P(u,.25+x/1920*.5,.4)})});
const ev=[[14.45,15.24,118,.9],[15.5,16.5,330,1.2],[16.54,17.5,166,1.8],[17.54,18.4,156,2.4]];$$('.bev').forEach((e,i)=>{const [a,b,H,at]=ev[i],p=SP(u,at,.62,.52),x=HX(a),w=HX(b)-x,h=Math.max(H*p+(i==1?6*Math.sin(u*1.7):3*Math.sin(u*1.5+i)),1);tr(e,{x,o:u>at?(i==0?.75:1):0});e.querySelector('.bp').setAttribute('d',notch(w/2,0,w-14,h,Math.min(18,h/2),i==1?48:34));const o=P(u,at+.12,.4);const tx=e.querySelector('.bt');tr(tx,{y:(1-o)*-26,o});if(i==1){const a=P(u,at+.45,.5,out5);tr(id('evx'),{y:(1-a)*20,o:a});const j=id('evj');tr(j,{x:w-j.offsetWidth-34,y:(1-a)*20,o:a});j.style.right='auto';j.style.left=0}});
tr(id('nowf'),{x:nx,s:SP(u,.1,.5,.6)});face('now',{open:blinkAt(t,52.3,54),look:u<1.6?.9:mix(.9,-.2,P(u,1.6,.3)),smile:1+.25*P(u,1.7,.3)});cap('cap_day',t,51.2,54.65)}

const card3=(e,u,{from=1,ry=10,rx=3,len=2.4})=>{const p=P(u,0,.95,out5),q=P(u,len-.3,.3,into);e.style.transform=`translate3d(${from*(1-p)*900-from*q*260}px,${Math.sin(u*1.3)*5}px,${(1-p)*-300}px) rotateY(${-from*mix(38,ry-u*1.6,p)}deg) rotateX(${rx}deg)`;vis(e,cl(p*2)*(1-q));};
function notes(t){const s=id('mnotes'),u=t-T.notes;if(u<0||u>=2.4){s.style.visibility='hidden';return}s.style.visibility='visible';card3(id('ncard'),u,{});cap('w_notes',t,T.notes+.02,T.notes+2.05,{rise:90});cap('d_notes',t,T.notes+.2,T.notes+2.05,{rise:20});
const n=Math.floor(cl((u-.2)/.42)*TX.nTitle.length),e=id('nt');if(e._n!==n)e.textContent=TX.nTitle.slice(0,n),e._n=n;id('nc').style.opacity=u<.7?1:0;tr(id('np'),{y:(1-P(u,.55,.5,out5))*16,o:P(u,.55,.35)});
$$('.nl').forEach((l,i)=>{const p=P(u,.62+i*.09,.5,out5),a=[.9,1.2,1.65][i],d=i<2?SP(u,a,.35,.55):0;tr(l,{y:(1-p)*20,o:p});l.querySelector('.cf').style.transform=`scale(${d})`;l.querySelector('.cf').style.transformOrigin='21px 21px';l.querySelector('.ck').style.strokeDashoffset=1-P(u,a+.05,.22)*(i<2);l.querySelector('.ck').style.opacity=d>0?1:0;l.querySelector('.lt').style.opacity=1-.5*cl(d)});const m=SP(u,1.35,.36,.7);tr(id('slash'),{s:.85+.15*m,y:(1-m)*-20,o:P(u,1.35,.15)});id('slash').style.transformOrigin='60px 0'}
function shots(t){const s=id('mshots'),u=t-T.shots;if(u<0||u>=2.4){s.style.visibility='hidden';return}s.style.visibility='visible';card3(id('scard'),u,{from:-1});cap('w_shots',t,T.shots+.02,T.shots+2.05,{rise:90});cap('d_shots',t,T.shots+.2,T.shots+2.05,{rise:20});
const p=P(u,.3,.55,io),x=130,y=96,w=mix(4,740,p),h=mix(4,500,p),m=id('smar');Object.assign(m.style,{left:x+'px',top:y+'px',width:w+'px',height:h+'px'});id('smarc').style.left=-x+'px';id('smarc').style.top=-y+'px';vis(m,P(u,.25,.1));id('sdim').style.opacity=P(u,.15,.2);const z=id('ssize');z.textContent=`${Math.round(w*2)} × ${Math.round(h*2)}`;tr(z,{x:x+w-130,y:y+h+12,o:p>0?1-P(u,.95,.2):0});
id('sflash').style.opacity=u>.9?(1-P(u,.9,.35))*.95:0;id('sarr').style.strokeDashoffset=1-P(u,1.12,.36,io);id('sarr').style.opacity=u>1.12?1:0;id('sarh').style.opacity=P(u,1.42,.08);const k=SP(u,1.45,.4,.55);tr(id('stxt'),{s:.6+.4*k,o:P(u,1.45,.12)});tr(id('stool'),{y:(1-SP(u,.95,.5,.7))*120-0,o:P(u,.95,.2)*(1-P(u,2.1,.25))})}
function rec(t){const s=id('mrec'),u=t-T.rec;if(u<0||u>=2.4){s.style.visibility='hidden';return}s.style.visibility='visible';card3(id('rcard'),u,{});cap('w_rec',t,T.rec+.02,T.rec+2.05,{rise:90});cap('d_rec',t,T.rec+.2,T.rec+2.05,{rise:20});
id('rdot').style.opacity=.45+.55*Math.abs(Math.sin(u*3.2));id('rtime').textContent=`0:${String(8+Math.floor(u*2)).padStart(2,'0')}`;$$('.lv').forEach((l,j)=>[...l.children].forEach((b,i)=>b.style.transform=`scaleY(${.14+.86*Math.abs(Math.sin(t*(7+j*2)+i*1.3)*Math.cos(t*3.1+i*.6+j))})`));
const a=P(u,.7,.8,io),L=mix(0,150,a),R=mix(0,190,a);id('sL').style.width=L+'px';id('sR').style.width=R+'px';Object.assign(id('trim').style,{left:L-4+'px',width:900-L-R+8+'px'});id('playh').style.left=mix(L+30,900-R-120,cl((u-.5)/1.9))+'px'}

function conn(t){const s=id('conn'),u=t-T.conn;if(u<0||t>=T.words){s.style.visibility='hidden';return}s.style.visibility='visible';const q=P(t,66.7,.5,into);s.style.opacity=1-P(t,66.95,.25,lin);tr(id('chalo'),{s:.6+.4*P(u,0,1.4,out5)+.03*Math.sin(u*2)+q*.6});
$$('.ch').forEach((e,i)=>{const inner=i<6,n=inner?6:10,k=inner?i:i-6,p=SP(u,.12+i*.055,.85,.72),a=k/n*TAU+u*(inner?.5:-.32)+(inner?.4:0)-(1-cl(p))*1.6,rx=(inner?430:760)*p*(1-q),ry=(inner?130:250)*p*(1-q),d=Math.sin(a);const z=.78+.3*d;tr(e,{x:960+Math.cos(a)*rx,y:440+d*ry,s:z*(inner?.92:1.06)*(.3+.7*cl(p)),o:cl(p*1.5)*(.5+.5*cl(.6+d*.6)),b:Math.max(0,-d*2.4-1)});e.style.zIndex=d>0?3:1});FC.conn.svg.style.zIndex=2;id('orb').style.opacity=P(u,.2,1)*(1-q);tr(FC.conn.svg,{s:SP(u,0,.6,.6)*(1+q*.5)});FC.conn.svg.style.transformOrigin='50% 50%';face('conn',{open:blinkAt(t,64.2,65.9),look:1.1*Math.sin(u*1.35),up:.35*Math.sin(u*.9),smile:1.05});cap('cap_conn',t,T.conn+.6,66.55);cap('conn_note',t,T.conn+1.25,66.55,{rise:22})}
function wordsc(t){const s=id('wordsc'),u=t-T.words;if(u<0||t>=T.end){s.style.visibility='hidden';return}s.style.visibility='visible';$$('.big').forEach((e,i)=>{const v=u-i*1.2;e.style.transform=`scale(${1+.035*cl(v,0,1.4)})`;cap(e,u,i*1.2+(i?0:.02),i*1.2+.98,{rise:150,step:.06,d:.55})})}
function end(t){const s=id('end');if(t<T.lock-.4){s.style.visibility='hidden';return}s.style.visibility='visible';id('endv').style.opacity=P(t,T.lock-.4,.35,lin);const f=1-P(t,78.45,.6,lin),b=SP(t,T.lock,.6,.6);tr(FC.end.svg,{s:t<T.lock?0:.5+.5*b,o:(t<T.lock?0:1)*f});FC.end.svg.style.transformOrigin='50% 50%';face('end',{open:blinkAt(t,77.6),wink:P(t,75.9,.12)*(1-P(t,76.45,.14)),smile:1+.3*P(t,75.9,.15)*(1-P(t,76.5,.2))});cap('eword',t,T.lock+.05,90,{rise:90,d:.9});cap('end1',t,T.lock+.55,90,{step:.03,rise:24});tr(id('eurl'),{y:(1-P(t,T.lock+1,.7,out5))*20,o:P(t,T.lock+1,.5)*f});cap('fine',t,T.lock+1.4,90,{step:.006,rise:8});['eword','end1','fine'].forEach(n=>id(n).style.opacity=f)}

window.DUR=T.over;
window.frame=t=>{const tint=t<33?0:t<50?1:t<58?2:0;const lit=(t>=T.desk&&t<T.day)||(t>=T.notes&&t<T.conn)||(t>=T.end&&t<T.lock);skyC.style.visibility=lit?'visible':'hidden';if(lit)sky(t,t>=T.notes&&t<T.conn?(t<T.shots?0:t<T.rec?1:2):t>=T.meet&&t<T.day?1:0,t<T.desk+1?P(t,T.desk+.2,.8):1);
hook(t);logo(t);desk(t);effort(t);hide(t);day(t);notes(t);shots(t);rec(t);conn(t);wordsc(t);end(t);const g=Math.floor(t*30);id('grain').style.transform=`translate(${(g*97)%256}px,${(g*61)%256}px)`};
window.ready=(async()=>{await document.fonts.ready;await Promise.all(['400','500','600'].map(w=>document.fonts.load(w+' 20px G')));grain();$$('canvas.wall').forEach(wall);NW=NI.map(e=>{const b=e.querySelector('b');return b.offsetWidth});
const r=e=>{const b=e.getBoundingClientRect();return{x:(b.left+b.width/2)/2,y:(b.top+b.height/2)/2}};id('cam').style.transform='none';id('scroll').style.transform='none';SEND=r(id('sendb'));SEND.y-=150;SEND.x-=2;SEND.y-=2;
for(const sh of document.styleSheets)for(const q of sh.cssRules)if(q.selectorText?.includes('#'))q.selectorText=q.selectorText.replace(/#([A-Za-z][\w-]*)/g,':is(#$1,.was-$1)');
frame(45.5);const mk=()=>{const c=id('cam').cloneNode(true);[c,...c.querySelectorAll('[id]')].forEach(e=>{e.classList.add('was-'+e.id);e.removeAttribute('id')});id('hA').appendChild(c);$$('canvas.wall',c).forEach(wall);return c};HA=mk();HB=mk();HB._p=HB.querySelector('.was-pbox');HB._p.style.transformOrigin='380px 0';
frame(0);return true})();
