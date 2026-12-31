// The same drawing as EffortEffect.swift, on a canvas.
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16));const rgba=(h,a)=>`rgba(${(typeof h=='string'?hex(h):h).join(',')},${a})`;
const chance=(x,y,s=0)=>{const v=Math.sin(x*127.1+y*311.7+s*74.7)*43758.5453;return v-Math.floor(v)};
const clamp=(v,a=0,b=1)=>Math.min(Math.max(v,a),b);
const FX={opus:['mosaic','#231A4D','#40318A','#A99BFF','#F0A88C'],fable:['mosaic','#2B1230','#5A2456','#F2A6C8','#F6C98A'],sonnet:['mosaic','#101F45','#22407E','#8FB7FF','#F0A88C'],haiku:['mosaic','#0C2A2A','#17504A','#7FE0C2','#F0C48C'],
astra:['ripple','#0D0D0F','#17171B','#FFFFFF'],sol:['rays','#1B1206','#2A1C08','#FFD48A'],terra:['hills','#0A1710','#10261A','#9BE8B4'],luna:['moon','#0C1220','#141D33','#C6D8FF']};
function light(p,x,px,py,t){const d=Math.hypot(px,py),f=clamp((x-.3)/.45);let v=0;
if(p=='ripple')v=(.5+.5*Math.sin(d/9-t*2.4))*Math.max(1-d/190,.12);
if(p=='rays')v=d<9?1:(.5+.5*Math.sin(Math.atan2(py,px)*10+t*1.1))*Math.max(1-(d-9)/110,.06);
if(p=='hills'){const h=7*Math.sin(px/26+t*.9)+4*Math.sin(px/11-t*1.3);v=py>h?Math.min(.35+(py-h)/22,1):Math.max(.1-(h-py)/200,0)}
if(p=='moon'){v=d>16?.0:(Math.hypot(px-7-5*Math.sin(t*.6),py+3)<14?.16:1)}
return v*f}
function draw(c,name,t){const g=c.getContext('2d'),k=c._k||(c._k=c.width/c.clientWidth),W=c.clientWidth,H=c.clientHeight,e=FX[name];g.setTransform(k,0,0,k,0,0);if(!e)return gemini(g,W,H,name,t);
const bg=g.createLinearGradient(0,0,W,0);bg.addColorStop(0,e[1]);bg.addColorStop(1,e[2]);g.fillStyle=bg;g.fillRect(0,0,W,H);
const rev=x=>clamp((t/.55-(1-x))*2.2),L=e[3],warm=e[4]||L;
if(e[0]=='mosaic'){const s=7;for(let i=0;i<=W/s;i++){const x=i*s/W,b=Math.max((x-.34)*1.3,0)*rev(x);if(!b)continue;for(let j=0;j<=H/s;j++){const q=chance(i,j),near=Math.hypot(i*s+3.5-(W-40),(j*s+3.5-H/2)*1.1),calm=near<24?.28+.72*clamp((near-14)/10):1,beat=.5+.5*Math.sin(t*(.8+1.8*q)+q*40);g.fillStyle=rgba(chance(i,j,1)>.82?warm:L,Math.min(b*(.25+.75*beat),.85)*calm);g.fillRect(i*s+.5,j*s+.5,s-1,s-1)}}
const bl=t%3.4>3.24,ey=bl?['............','............','..#......#..']:Array(3).fill('..#......#..'),R=ey.concat(['......#.....','.....##.....','............','..#......#..','...######...']);const nod=Math.round(Math.sin(t*3.2)*1.4);
R.forEach((r,y)=>[...r].forEach((m,x)=>{if(m=='#'){g.fillStyle=`rgba(255,255,255,${rev(.85)})`;g.fillRect(W-40+(x-6)*3,H/2+(y-R.length/2)*3+nod,2.6,2.6)}}))}
else{const s=4.2;for(let i=0;i<=W/s;i++){const x=i*s/W,sh=rev(x);if(!sh||x<=.28)continue;for(let j=0;j<=H/s;j++){const X=(i+.5)*s,Y=(j+.5)*s;let v=sh*light(e[0],x,X-(W-48),Y-H/2,t);if(e[0]=='moon'&&v<.05&&chance(i,j)>.955)v=clamp((x-.3)/.45)*sh*(.25+.5*(.5+.5*Math.sin(t*(1+2*chance(i,j,2))+i)));const r=1.75*v;if(r<=.2)continue;g.fillStyle=rgba(L,.35+.65*v);g.beginPath();g.arc(X,Y,r,0,7);g.fill()}}}}
// The particles of Gemini, as in GeminiEffect.swift: every function gives lights, a function of the time alone.
const gemini=(()=>{
const wave=v=>.5+.5*Math.sin(v), frac=v=>v-Math.floor(v), smooth=v=>{v=clamp(v);return v*v*(3-2*v)};
const mix=(a,b,f)=>{a=hex2(a);b=hex2(b);return a.map((v,i)=>v+(b[i]-v)*f)};const hex2=h=>typeof h=='string'?hex(h):h;
const blend=(cs,f)=>{f=clamp(f)*(cs.length-1);const i=Math.min(Math.floor(f),cs.length-2);return mix(cs[i],cs[i+1],f-i)};
const WHITE=[255,255,255];
const G={
 carbon:{p:'lattice',g:['#0F1535','#231F5C'],c:['#7FB0FF','#A78BFF','#FF9C8C']},
 neon:{p:'tubes',g:['#170A34','#331050'],c:['#FF5FC8','#6FA8FF']},
 helium:{p:'bubbles',g:['#07303F','#0E5468'],c:['#A6F5E6','#8FD0FF']},
 hydrogen:{p:'orbit',g:['#0A1638','#142C6B'],c:['#8FC0FF','#FFFFFF']},
 flash:{p:'streaks',g:['#0B255C','#1746A0'],c:['#8FD0FF','#FFE08A']},
 lite:{p:'sparkler',g:['#0A2740','#124A68'],c:['#A8E6FF','#FFE3A0']},
 pro:{p:'aurora',g:['#0D1533','#1B2350'],c:['#5B93FF','#A07BFF','#F07C86','#F7C36B']},
};
function lights(e,W,H,t){
 const u=H/42,small=H<40,L=[],c=e.c,quiet=x=>smooth((x/W-(small?.38:.28))/.42),cx=W-(small?26:48)*u,cy=H/2;
 const P={
 lattice(){
  const a=8.6*u,w=a*Math.sqrt(3)/2,cols=Math.ceil(W/w)+1,rows=Math.ceil(H/(1.5*a))+1;
  const node=(i,j)=>({x:i*w,y:j*1.5*a-a*.75+((i+j)%2?a/2:0)+1.6*u*Math.sin(i/7-t*.9)});
  const lit=(i,j)=>{const q=chance(i,j),p=node(i,j),d=Math.hypot(p.x-cx,p.y-cy)/u;
   const spark=Math.pow(wave(t*(.7+1.3*q)+q*40),7),ring=Math.pow(wave(d/15-t*1.7),10);
   return clamp(.12+.75*spark+.6*ring*Math.max(1-d/170,0))};
  for(let j=0;j<rows;j++)for(let i=Math.floor(W*.26/w);i<cols;i++){
   const p=node(i,j),q=quiet(p.x);if(q<.02)continue;const v=lit(i,j),col=blend(c,(p.x/W-.35)/.65);
   for(const [i2,j2] of (i+j)%2?[[i+1,j],[i,j+1]]:[[i+1,j]]){const n=node(i2,j2);
    L.push({k:'line',x:p.x,y:p.y,x2:n.x,y2:n.y,w:.7*u,c:col,a:q*(.16+.5*Math.min(v,lit(i2,j2)))})}
   if(v>.45)L.push({k:'glow',x:p.x,y:p.y,r:7*u*v,c:col,a:q*.55*(v-.35)});
   L.push({k:'dot',x:p.x,y:p.y,r:(.8+1.1*v)*u,c:mix(col,WHITE,.75*v),a:q*(.35+.65*v)})}
 },
 tubes(){
  for(let k=0;k<2;k++){const col=c[k],sign=k?-1:1;
   const y=x=>cy+sign*(9.5*u*Math.sin(x/(23*u)+.5*Math.sin(t*.35)))+0*x;
   const hum=.93+.07*Math.sin(t*9+k*2)*Math.sin(t*3.1+k);
   const pts=[];for(let x=W*.24;x<=W+4;x+=3*u)pts.push([x,y(x)]);
   for(const [w,a] of [[14,.05],[10,.07],[7,.1],[4.6,.16],[2.8,.7]])L.push({k:'curve',pts,w:w*u,c:col,a:a*hum,from:W*(small?.36:.28),to:W*(small?.8:.66)});
   L.push({k:'curve',pts,w:1.1*u,c:mix(col,WHITE,.8),a:.9*hum,from:W*(small?.4:.3),to:W*(small?.86:.72)});
   for(let n=0;n<9;n++){const speed=.16+.12*chance(n,k),f=frac(t*speed+chance(n,k,3)),x=k?W*(1.05-.8*f):W*(.25+.8*f),q=quiet(x);if(q<.03)continue;
    L.push({k:'glow',x,y:y(x),r:9*u,c:mix(col,WHITE,.25),a:q*.7});L.push({k:'dot',x,y:y(x),r:1.9*u,c:WHITE,a:q})}}
 },
 bubbles(){
  L.push({k:'glow',x:W*.8,y:H*1.15,r:64*u,c:c[0],a:.28});
  for(let n=0;n<30;n++){const life=t/(3.4+3.6*chance(n,1))+chance(n,2),turn=Math.floor(life),f=life-turn,s=chance(n,turn,5);
   const r=(1.1+5.6*s*s)*u*(.7+.3*f),x0=W*(.36+.64*Math.sqrt(chance(n,turn,7)));
   const x=x0+(2+2.5*chance(n,4))*u*Math.sin(t*(.9+chance(n,6))+n),y=H+r-(H+2*r)*f,q=quiet(x);if(q<.03)continue;
   const col=blend(c,chance(n,9)),b=q*(.55+.45*chance(n,8));
   L.push({k:'glow',x,y,r:r*1.0,c:col,a:b*.32});
   L.push({k:'ring',x,y,r:r,w:Math.max(.55,.16*r/u)*u,c:col,a:b*.85});
   if(r>2*u)L.push({k:'dot',x:x-r*.36,y:y-r*.38,r:r*.2,c:WHITE,a:b*.95})}
 },
 orbit(){
  L.push({k:'glow',x:cx,y:cy,r:58*u,c:c[0],a:.30});
  for(let n=0;n<120;n++){const an=chance(n,1)*6.2832+t*.10*(1.4-chance(n,2)),d=(9+120*Math.pow(chance(n,2),1.5))*u,x=cx+Math.cos(an)*d*1.35,y=cy+Math.sin(an)*d*.62;
   if(y<0||y>H||x>W)continue;const q=quiet(x)*wave(t*(.8+1.6*chance(n,3))+n);L.push({k:'dot',x,y,r:(.45+.65*chance(n,4))*u,c:c[0],a:q*.75})}
  const tilt=-.32+.10*Math.sin(t*.4),at=f=>{const X=36*u*Math.cos(f),Y=11.5*u*Math.sin(f);return[cx+X*Math.cos(tilt)-Y*Math.sin(tilt),cy+X*Math.sin(tilt)+Y*Math.cos(tilt)]};
  const loop=[];for(let n=0;n<=48;n++)loop.push(at(n*6.2832/48));L.push({k:'curve',pts:loop,w:.7*u,c:c[0],a:.38,from:0,to:0});
  const f=t*2.6;
  L.push({k:'glow',x:cx,y:cy,r:15*u*(1+.06*Math.sin(t*2)),c:c[0],a:.95});L.push({k:'dot',x:cx,y:cy,r:3.6*u,c:mix(c[0],WHITE,.8),a:1});
  for(let m=26;m>0;m--){const p=at(f-m*.07),n=at(f-(m-1)*.07),v=1-m/27;L.push({k:'line',x:p[0],y:p[1],x2:n[0],y2:n[1],w:(.5+2.9*v)*u,c:mix(c[0],WHITE,v),a:.85*v*v})}
  const p=at(f);L.push({k:'glow',x:p[0],y:p[1],r:10*u,c:c[0],a:.9});L.push({k:'dot',x:p[0],y:p[1],r:2.2*u,c:WHITE,a:1});
 },
 streaks(){
  for(let n=0;n<16;n++){const life=t/(.85+1.1*chance(n,1))+chance(n,2),turn=Math.floor(life),f=life-turn,len=(22+46*chance(n,turn,3))*u;
   const x=W*.2+(W*.8+len)*f,y=H*(.08+.84*chance(n,turn,4)),q=quiet(x-len*.4),hot=chance(n,turn,5)>.7,col=hot?c[1]:c[0],s=.5+.5*chance(n,turn,6);if(q<.02)continue;
   L.push({k:'tail',x:x-len,y:y,x2:x,y2:y,w:(1+1.3*s)*u,c:col,a:q*s});
   L.push({k:'glow',x,y,r:8*u*s,c:col,a:q*.8*s});L.push({k:'dot',x,y,r:(.8+.9*s)*u,c:WHITE,a:q*s})}
  for(let n=0;n<7;n++){const life=t/(.9+.8*chance(n,11))+chance(n,12),turn=Math.floor(life),f=life-turn,v=Math.sin(Math.PI*f)**2,x=W*(.45+.52*chance(n,turn,13)),y=H*(.15+.7*chance(n,turn,14));
   L.push({k:'star',x,y,r:(2.5+4.5*chance(n,turn,15))*u*(.4+.6*v),c:mix(c[1],WHITE,.5),a:quiet(x)*v})}
 },
 sparkler(){
  L.push({k:'glow',x:cx,y:cy,r:46*u,c:c[0],a:.34});
  for(let n=0;n<64;n++){const life=t/(.55+.75*chance(n,1))+chance(n,2),turn=Math.floor(life),f=life-turn,an=6.2832*chance(n,turn,3),far=(16+78*chance(n,turn,4)**2)*u;
   const at=g=>{const d=far*(1-(1-g)*(1-g));return[cx+Math.cos(an)*d*1.25,cy+Math.sin(an)*d*.75+5*u*g*g]},p=at(f),b=at(Math.max(f-.16,0)),v=(1-f)*Math.min(f*12,1)*quiet(p[0]),col=chance(n,turn,5)>.62?c[1]:c[0];if(v<.02)continue;
   L.push({k:'tail',x:b[0],y:b[1],x2:p[0],y2:p[1],w:1.1*u,c:col,a:v*.9});L.push({k:'dot',x:p[0],y:p[1],r:(.6+.7*chance(n,6))*u,c:mix(col,WHITE,.6),a:v});
   if(chance(n,turn,7)>.8)L.push({k:'star',x:p[0],y:p[1],r:(2.5+3*chance(n,8))*u*Math.sin(Math.PI*f),c:WHITE,a:v})}
  L.push({k:'glow',x:cx,y:cy,r:(9+1.2*Math.sin(t*13)*Math.sin(t*4.7))*u,c:mix(c[1],WHITE,.4),a:.95});L.push({k:'dot',x:cx,y:cy,r:1.7*u,c:WHITE,a:1});
 },
 aurora(){
  const step=2.5*u;
  for(let i=Math.floor(W*.24/step);i<=W/step;i++){const x=(i+.5)*step,q=quiet(x);if(q<.02)continue;
   for(let k=0;k<2;k++){const s=k?-1:1,bottom=H*(.74+.10*k)+ (6*Math.sin(x/(30*u)+s*t*.55+k*2)+3*Math.sin(x/(13*u)-t*.8+k))*u;
    const tall=(20+13*Math.sin(x/(19*u)+t*.7*s+k*3))*u,v=.35+.65*wave(x/(7.5*u)+2*Math.sin(x/(37*u)+t*.3)+s*t*.9);
    L.push({k:'veil',x:x-step/2,y:bottom-tall,w:step,h:tall+3*u,c:blend(c,(x/W-.3)/.7+.12*Math.sin(t*.5+k*2)),a:q*v*(k?.75:.6)})}}
  for(let n=0;n<34;n++){const life=t/(5+5*chance(n,1))+chance(n,2),turn=Math.floor(life),f=life-turn,x=W*(.34+.64*chance(n,turn,3))+7*u*Math.sin(t*.5+n),y=H*(1.02-.98*f*(.5+.5*chance(n,4)));
   L.push({k:'dot',x,y,r:(.5+.7*chance(n,5))*u,c:mix(blend(c,x/W),WHITE,.6),a:quiet(x)*Math.sin(Math.PI*f)*wave(t*2.2+n*3)*.9})}
  for(let n=0;n<5;n++){const life=t/(3.2+1.6*chance(n,11))+chance(n,12),turn=Math.floor(life),f=life-turn,v=Math.sin(Math.PI*f)**2,x=W*(.42+.54*(n+chance(n,turn,13))/5)-4*u*f,y=H*(.16+.56*chance(n,turn,14))-3*u*f;
   L.push({k:'glow',x,y,r:9*u*v,c:WHITE,a:.35*v*quiet(x)});L.push({k:'star',x,y,r:(3.5+4.5*chance(n,turn,15))*u*(.4+.6*v),c:WHITE,a:quiet(x)*v})}
 }};
 P[e.p]();return L}
function paint(g,L,strength,rev){g.globalCompositeOperation='lighter';g.lineCap='butt';g.lineJoin='round';
 for(const l of L){const a=l.a*strength*(rev?rev(l.x??l.pts[l.pts.length>>1][0]):1);if(a<.012)continue;const col=rgba(hex2(l.c).map(Math.round),a),off=rgba(hex2(l.c).map(Math.round),0);
 const disc=r=>{g.beginPath();g.arc(l.x,l.y,Math.max(r,0),0,7)};
 if(l.k=='dot'){g.fillStyle=col;disc(l.r);g.fill()}
 else if(l.k=='ring'){g.strokeStyle=col;g.lineWidth=l.w;disc(l.r);g.stroke()}
 else if(l.k=='glow'){const s=g.createRadialGradient(l.x,l.y,0,l.x,l.y,l.r);s.addColorStop(0,col);s.addColorStop(.35,rgba(hex2(l.c).map(Math.round),a*.42));s.addColorStop(1,off);g.fillStyle=s;disc(l.r);g.fill()}
 else if(l.k=='line'||l.k=='tail'){let s=col;if(l.k=='tail'){s=g.createLinearGradient(l.x,l.y,l.x2,l.y2);s.addColorStop(0,off);s.addColorStop(1,col)}g.strokeStyle=s;g.lineWidth=l.w;g.lineCap=l.round||l.k=='tail'?'round':'butt';g.beginPath();g.moveTo(l.x,l.y);g.lineTo(l.x2,l.y2);g.stroke()}
 else if(l.k=='veil'){const s=g.createLinearGradient(0,l.y,0,l.y+l.h);s.addColorStop(0,off);s.addColorStop(.78,col);s.addColorStop(1,off);g.fillStyle=s;g.filter=`blur(${1.8*g.getTransform().a}px)`;g.fillRect(l.x,l.y,l.w,l.h);g.filter='none'}
 else if(l.k=='curve'){let s=col;if(l.to>l.from){s=g.createLinearGradient(l.from,0,l.to,0);s.addColorStop(0,off);s.addColorStop(1,col)}g.strokeStyle=s;g.lineWidth=l.w;g.beginPath();l.pts.forEach((p,i)=>i?g.lineTo(...p):g.moveTo(...p));g.stroke()}
 else if(l.k=='star'){g.fillStyle=col;const T=[[0,-1],[1,0],[0,1],[-1,0]],{x,y,r}=l;g.beginPath();g.moveTo(x,y-r);for(let n=1;n<5;n++){const a=T[n-1],b=T[n%4];g.quadraticCurveTo(x+(a[0]+b[0])*r*.14,y+(a[1]+b[1])*r*.14,x+b[0]*r,y+b[1]*r)}g.fill()}}
 g.globalCompositeOperation='source-over'}
return(g,W,H,name,t)=>{const e=G[name],bg=g.createLinearGradient(0,0,W,0);bg.addColorStop(0,e.g[0]);bg.addColorStop(1,e.g[1]);g.fillStyle=bg;g.fillRect(0,0,W,H);
paint(g,lights(e,W,H,t),1,x=>clamp((t/.55-(1-x/W))*2.2))}})();
window.at=t=>document.querySelectorAll('canvas[data-fx]').forEach(c=>draw(c,c.dataset.fx,t));
