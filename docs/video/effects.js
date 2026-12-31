// The same drawing as EffortEffect.swift, on a canvas.
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16));const rgba=(h,a)=>`rgba(${(typeof h=='string'?hex(h):h).join(',')},${a})`;
const chance=(x,y,s=0)=>{const v=Math.sin(x*127.1+y*311.7+s*74.7)*43758.5453;return v-Math.floor(v)};
const clamp=(v,a=0,b=1)=>Math.min(Math.max(v,a),b);
const FX={opus:['mosaic','#231A4D','#40318A','#A99BFF','#F0A88C'],fable:['mosaic','#2B1230','#5A2456','#F2A6C8','#F6C98A'],sonnet:['mosaic','#101F45','#22407E','#8FB7FF','#F0A88C'],haiku:['mosaic','#0C2A2A','#17504A','#7FE0C2','#F0C48C'],
astra:['ripple','#0D0D0F','#17171B','#FFFFFF'],sol:['rays','#1B1206','#2A1C08','#FFD48A'],terra:['hills','#0A1710','#10261A','#9BE8B4'],luna:['moon','#0C1220','#141D33','#C6D8FF'],
carbon:['glow','#2A55D8','#6B5BFF','#F0806E'],neon:['glow','#1E1F8F','#7A2BE2','#FF5FC8'],helium:['glow','#0E4F6E','#1C8FB8','#9FF0E0'],flash:['glow','#123A7A','#2F7BE8','#8FD0FF']};
function light(p,x,px,py,t){const d=Math.hypot(px,py),f=clamp((x-.3)/.45);let v=0;
if(p=='ripple')v=(.5+.5*Math.sin(d/9-t*2.4))*Math.max(1-d/190,.12);
if(p=='rays')v=d<9?1:(.5+.5*Math.sin(Math.atan2(py,px)*10+t*1.1))*Math.max(1-(d-9)/110,.06);
if(p=='hills'){const h=7*Math.sin(px/26+t*.9)+4*Math.sin(px/11-t*1.3);v=py>h?Math.min(.35+(py-h)/22,1):Math.max(.1-(h-py)/200,0)}
if(p=='moon'){v=d>16?.0:(Math.hypot(px-7-5*Math.sin(t*.6),py+3)<14?.16:1)}
return v*f}
function draw(c,name,t){const g=c.getContext('2d'),k=c._k||(c._k=c.width/c.clientWidth),W=c.clientWidth,H=c.clientHeight,e=FX[name];g.setTransform(k,0,0,k,0,0);
const bg=g.createLinearGradient(0,0,W,0);bg.addColorStop(0,e[1]);bg.addColorStop(1,e[2]);g.fillStyle=bg;g.fillRect(0,0,W,H);
const rev=x=>clamp((t/.55-(1-x))*2.2),L=e[3],warm=e[4]||L;
if(e[0]=='mosaic'){const s=7;for(let i=0;i<=W/s;i++){const x=i*s/W,b=Math.max((x-.34)*1.3,0)*rev(x);if(!b)continue;for(let j=0;j<=H/s;j++){const q=chance(i,j),near=Math.hypot(i*s+3.5-(W-40),(j*s+3.5-H/2)*1.1),calm=near<24?.28+.72*clamp((near-14)/10):1,beat=.5+.5*Math.sin(t*(.8+1.8*q)+q*40);g.fillStyle=rgba(chance(i,j,1)>.82?warm:L,Math.min(b*(.25+.75*beat),.85)*calm);g.fillRect(i*s+.5,j*s+.5,s-1,s-1)}}
const bl=t%3.4>3.24,ey=bl?['............','............','..#......#..']:Array(3).fill('..#......#..'),R=ey.concat(['......#.....','.....##.....','............','..#......#..','...######...']);const nod=Math.round(Math.sin(t*3.2)*1.4);
R.forEach((r,y)=>[...r].forEach((m,x)=>{if(m=='#'){g.fillStyle=`rgba(255,255,255,${rev(.85)})`;g.fillRect(W-40+(x-6)*3,H/2+(y-R.length/2)*3+nod,2.6,2.6)}}))}
else if(e[0]=='glow'){g.save();g.filter=`blur(${16*k}px)`;for(let i=0;i<3;i++){const p=t*(.35+.12*i)+i*2.1,c2=i==1?hex(e[2]).map(v=>Math.round(v+(255-v)*.2)):L;g.fillStyle=rgba(c2,.75*rev(.7));g.beginPath();g.ellipse(W*(.62+.17*i+.1*Math.sin(p)),H*(.5+.45*Math.cos(p*1.3)),44,24,0,0,7);g.fill()}g.restore();
for(let i=0;i<6;i++){const pu=Math.max(Math.sin(t*(.9+.2*i)+i*1.7),0)**2,x=W*(.52+.45*chance(i,3)),y=H*(.2+.6*chance(i,8)),r=(3+5*chance(i,5))*(.35+.65*pu);g.fillStyle=`rgba(255,255,255,${pu*rev(x/W)})`;g.beginPath();const T=[[0,-1],[1,0],[0,1],[-1,0]];g.moveTo(x,y-r);for(let n=1;n<5;n++){const a=T[n-1],b=T[n%4];g.quadraticCurveTo(x+(a[0]+b[0])*r*.14,y+(a[1]+b[1])*r*.14,x+b[0]*r,y+b[1]*r)}g.fill()}}
else{const s=4.2;for(let i=0;i<=W/s;i++){const x=i*s/W,sh=rev(x);if(!sh||x<=.28)continue;for(let j=0;j<=H/s;j++){const X=(i+.5)*s,Y=(j+.5)*s;let v=sh*light(e[0],x,X-(W-48),Y-H/2,t);if(e[0]=='moon'&&v<.05&&chance(i,j)>.955)v=clamp((x-.3)/.45)*sh*(.25+.5*(.5+.5*Math.sin(t*(1+2*chance(i,j,2))+i)));const r=1.75*v;if(r<=.2)continue;g.fillStyle=rgba(L,.35+.65*v);g.beginPath();g.arc(X,Y,r,0,7);g.fill()}}}}
window.at=t=>document.querySelectorAll('canvas[data-fx]').forEach(c=>draw(c,c.dataset.fx,t));
