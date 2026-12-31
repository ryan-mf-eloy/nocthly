// Paints the wallpaper of the Macs of the film and of the pictures of the README. data-alt picks the colours.
function wall(c){const g=c.getContext('2d'),W=c.width,H=c.height,alt=+(c.dataset.alt||0),shift=+(c.dataset.shift||0);
const pal=[['#171634','#2a2560','#5B4BC4','#B25CA6','#F08C7A','#F7C08A'],['#0e2a3a','#12515c','#2A9D8F','#7CCFA8','#F2D08A','#F6A06B'],['#2a1235','#5a1f56','#A83A72','#F0705F','#F7A85F','#FBD98A']][alt];
let l=g.createLinearGradient(0,0,W*.4,H);l.addColorStop(0,pal[0]);l.addColorStop(1,pal[1]);g.fillStyle=l;g.fillRect(0,0,W,H);
const sx=W/1512,N=7;for(let i=0;i<N;i++){const f=i/(N-1),y0=H*(.16+.72*f)-H*.02*shift;g.save();g.beginPath();g.moveTo(-20,H+20);for(let x=-20;x<=W+20;x+=6){const u=x/W;g.lineTo(x,y0+H*(.15*Math.sin(u*3.1+i*.75+alt*2+shift*.12)+.055*Math.sin(u*7.3-i*1.3+alt)-.16*u))}g.lineTo(W+20,H+20);g.closePath();
g.shadowColor='#05051899';g.shadowBlur=70*sx;g.shadowOffsetY=-14*sx;const a=pal[1+Math.floor(f*3.99)]||pal[5],b=pal[2+Math.floor(f*3)]||pal[5];l=g.createLinearGradient(0,y0-H*.2,W,y0+H*.35);l.addColorStop(0,a);l.addColorStop(.55,b);l.addColorStop(1,pal[Math.max(1,Math.round(f*2))]);g.fillStyle=l;g.globalAlpha=.93;g.fill();g.restore();
g.save();g.globalAlpha=.16;g.strokeStyle='#fff';g.lineWidth=1.2*sx;g.beginPath();for(let x=-20;x<=W+20;x+=6){const u=x/W;g.lineTo(x,y0+H*(.15*Math.sin(u*3.1+i*.75+alt*2+shift*.12)+.055*Math.sin(u*7.3-i*1.3+alt)-.16*u))}g.stroke();g.restore()}
l=g.createLinearGradient(0,0,0,H*.34);l.addColorStop(0,'#0a0a1ecc');l.addColorStop(1,'#0a0a1e00');g.fillStyle=l;g.fillRect(0,0,W,H)}
