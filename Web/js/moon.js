'use strict';
// Generate one shaded, cratered sphere. The orbit and the timer are drawn separately.
const night=$('#moonrise');
let sphere,nightFrame,nightStart,skyGeometry,nightDemo;
function lunarSurface(){
 const img=document.createElement('canvas'),n=650;
 img.width=img.height=n;
 const ctx=img.getContext('2d'),pixels=ctx.createImageData(n,n),values=pixels.data;
 let seed=91;
 const random=()=>((seed=Math.imul(seed,1664525)+1013904223|0)>>>0)/4294967296;
 const noise=new Float32Array(256*256);
 for(let i=0;i<noise.length;i++)noise[i]=random();
 function terrain(a,b){
   const j=a|0,k=b|0,fx=a-j,fy=b-k;
   const u=fx*fx*(3-2*fx),v=fy*fy*(3-2*fy),f=(j&255),r=(j+1)&255,t=(k&255)*256,m=((k+1)&255)*256;
   return (noise[t+f]*(1-u)+noise[t+r]*u)*(1-v)+(noise[m+f]*(1-u)+noise[m+r]*u)*v;
 }
 const craters=new Float32Array(n*n);
 for(let c=0;c<660;c++){
   const cx=random()*n,cy=random()*n,radius=(1+random()**5*25);
   const dx=cx/n*2-1,dy=cy/n*2-1,depth=Math.sqrt(Math.max(.01,1-dx*dx-dy*dy));
   const bound=Math.ceil(radius*1.34);
   for(let j=-bound;j<=bound;j++)for(let k=-bound;k<=bound;k++){
     const x=Math.floor(cx+k),y=Math.floor(cy+j);
     if(x<0||x>=n||y<0||y>=n)continue;
     const d=Math.sqrt(j*j+k*k+((dx*k+dy*j)/depth)**2)/radius;
     if(d>1.23)continue;
     const slope=(k*.84+j*.54)/radius;
     craters[y*n+x]+=d<.83?-.12+.24*slope:(1-Math.abs(d-1)*4)*(.07-.25*slope);
   }
 }
 for(let y=0;y<n;y++)for(let x=0;x<n;x++){
   const px=(x+.5)*2/n-1,py=(y+.5)*2/n-1,d2=px*px+py*py;
   if(d2>=1)continue;
   const z=Math.sqrt(1-d2),i=y*n+x;
   const sx=1.08+px+.24*z,sy=1.1+py-.08*z;
   const rock=terrain(5*sx,5*sy)*.32+terrain(12*sx,12*sy)*.23+terrain(24*sx,24*sy)*.17+
     terrain(50*sx,50*sy)*.12+terrain(119*sx,119*sy)*.1+random()*.06;
   const sea=smoothstep(rock,.39,.56);
   const relief=rock-.48+craters[i];
   const dot=-px*.589-py*.432-z*.68;
   const light=Math.pow(Math.max(0,dot+relief*.065),.48);
   const reflected=.82+.62*rock+.1*sea+craters[i]*.7;
   const l=light*reflected*(.77+sea*.18+relief*.26);
   const rim=(1-z)**3,shine=Math.exp(-Math.max(-dot,0)*9);
   const shade=(1-z)*(.56+px*.48)+(.65*rock+.13*sea+craters[i]*.58);
   const dim=1-.51*light;
   const r=(8+27*shade)*dim+314*l+rim*88+shine*39;
   const g=(16+38*shade)*dim+269*l+rim*127+shine*23;
   const b=(47+73*shade)*dim+165*l+rim*173+shine*10;
   values.set([r,g,b,Math.min(255,(1-d2)*n*68)],4*i);
 }
 ctx.putImageData(pixels,0,0);
 return img;
}
function buildSky(){
 const w=innerWidth,h=innerHeight,dpr=Math.min(devicePixelRatio,1.5,2060/w);
 const back=night.querySelector('.stars'),g=back.getContext('2d');
 back.width=w*dpr;back.height=h*dpr;
 g.setTransform(dpr,0,0,dpr,0,0);
 const t=nodeFor('clock')||nodeFor('inbox'),r=t.getBoundingClientRect();
 const base=dock.getBoundingClientRect();
 const x=r.width?r.left+r.width/2:anchor().x;
 const y=base.top+base.height*.45;
 const radius=Math.max(60,Math.min(w*.315,base.top*.325,306));
 const cx=w*.5,cy=base.top*.513;
 skyGeometry={w,h,base,x,y,radius,cx,cy};
 const twilight=g.createLinearGradient(0,0,0,h);
 for(const [a,c] of [[0,'#030828ed'],[.4,'#0d123a9e'],[.7,'#261f52a6'],[1,'#223978e8']])twilight.addColorStop(a,c);
 g.fillStyle=twilight;g.fillRect(0,0,w,h);
 g.globalCompositeOperation='lighter';
 emitLight(g,cx,cy+radius*.42,radius*2.55,.8,[[0,'#57a7fff0'],[.39,'#4b92f978'],[.61,'#7959e736'],[1,'#6745d700']]);
 emitLight(g,cx,base.top,radius*2.35,.31,[[0,'#f3b9ffa0'],[.39,'#ef99bd49'],[1,'#d079c000']]);
 let seed=270;
 const rnd=()=>((seed=Math.imul(seed,1664525)+1013904223|0)>>>0)/4294967296;
 for(let i=0;i<Math.min(1800,w*h*.0014);i++){
   const a=rnd()*w,b=rnd()*h,sz=rnd()**5;
   g.globalAlpha=rnd()*.86;
   g.beginPath();g.arc(a,b,.23+sz,0,2*Math.PI);
   g.fillStyle=sz>.91?'#ffe5cc':'#c7e1ff';g.fill();
   if(sz>.86)emitLight(g,a,b,sz*6,1,[[0,'#c5edffe1'],[1,'#3875ff00']]);
 }
 // Distant ribbons, akin to an auroral curtain over a horizon.
 for(let k=0;k<155;k++){
   const z=k/154;
   g.globalAlpha=.008+.019*(1-z);
   g.beginPath();g.lineWidth=2.4;
   g.strokeStyle=z<.32?'#58b6ff':'#aa92ff';
   for(let i=0;i<=100;i++){
     const f=i/100,a=f*w,b=cy+radius*(.8+.54*Math.sin(f*6+z*.81)-z*.64+.17*Math.cos(f*13-z));
     i?g.lineTo(a,b):g.moveTo(a,b);
   }
   g.stroke();
 }
 const planet=night.querySelector('.planet');
 planet.style.width=planet.style.height=2*radius+'px';
 planet.style.left=(cx-radius)+'px';planet.style.top=(cy-radius)+'px';
 planet.style.setProperty('--radius',radius+'px');
 night.querySelector('.luna').getContext('2d').drawImage(sphere,0,0);
}
function frameNight(t){
 const {w,h,x,y,radius,cx,cy}=skyGeometry;
 const enter=smoothstep(t,.035,.425),exit=smoothstep(t,.708,.969);
 const rise=1-Math.pow(1-enter,1.38),fall=exit**1.3;
 const amount=rise*(1-fall);
 const fade=smoothstep(t,0,.27)*(1-smoothstep(t,.74,1));
 const size=.066+amount*(.938+.055*Math.sin((t-.19)*5));
 const lift=radius*(.068*Math.sin(enter*2*Math.PI)+.027*Math.cos(t*10));
 const px=(x-cx)*(1-amount),py=(y-cy)*(1-amount)+lift*amount;
 const planet=night.querySelector('.planet');
 planet.style.transform=`translate3d(${px}px,${py}px,0) scale(${size})`;
 planet.style.opacity=smoothstep(t,.036,.14)*(1-smoothstep(t,.92,.978));
 night.style.setProperty('--dusk',fade);
 night.querySelector('.luna').style.transform='rotate('+(-11+18*t)+'deg)';
 night.querySelector('.orbit').style.transform='rotate('+(-19+10*t)+'deg) scaleY(.242)';
 night.querySelector('.reading').style.opacity=smoothstep(t,.29,.43)*(1-smoothstep(t,.66,.76));
 night.querySelector('.reading strong').textContent=nightDemo?'25:00':new Date(Math.max(0,state.focusUntil-Date.now()+999)).toISOString().slice(14,19);
 night.querySelector('.orbit i').style.setProperty('--path',(.08+1.08*t)*360+'deg');
}
function stopNight(){
 if(night.hidden)return;
 cancelAnimationFrame(nightFrame);night.hidden=true;
 const back=night.querySelector('.stars');back.width=back.height=1;
 if(!state.review)post('immersive',{enabled:false});
 syncPeek();
}
function moonrise(demo=false){
 if(reduce()){if(demo)toast('已减少动态效果，可在外观设置中开启');return}
 stopSky();stopNight();closePanel();nightDemo=demo;
 if(state.review)foldReview(true);
 night.hidden=false;syncPeek();
 post('immersive',{enabled:true,passive:true});
 if(!sphere)sphere=lunarSurface();
 buildSky();
 nightStart=performance.now();
 function tick(now){
   const t=clamped((now-nightStart)/4000,0,1);
   frameNight(t);
   if(t<1)nightFrame=requestAnimationFrame(tick);else stopNight();
 }
 tick(nightStart);
}
window.addEventListener('resize',()=>{if(!night.hidden)requestAnimationFrame(buildSky)});
document.addEventListener('pointerdown',stopNight,true);
document.addEventListener('keydown',e=>{
 if(night.hidden)return;
 if(e.key==='Escape')e.preventDefault();
 stopNight()
},true);
