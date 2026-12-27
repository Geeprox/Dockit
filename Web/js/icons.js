'use strict';
const glyphs = {
  back:'M9 5 3.5 10.5 9 16M4 10.5h10.25A6.25 6.25 0 0 1 20.5 16.75V19',
  open:'M6 18 18 6M6 6h12v12', arrow:'M4 12h16m-6-6 6 6-6 6',
  left:'m15 5-7 7 7 7', right:'m9 5 7 7-7 7',down:'m6 9 6 6 6-6',
  x:'m6 6 12 12M18 6 6 18', check:'m4 12 5 5L20 6', plus:'M5 12h14M12 5v14',
  sun:'M12 1v2m0 18v2M1 12h2m18 0h2M4 4l1.6 1.6M18.4 18.4 20 20M4 20l1.6-1.6M18.4 5.6 20 4M18 12a6 6 0 1 1-12 0 6 6 0 1 1 12 0',
  moon:'M21 14A9.4 9.4 0 0 1 10 3a9.35 9.35 0 1 0 11 11Z',
  lock:'M6 10h12q2 0 2 2v8q0 1-2 1H6q-2 0-2-2v-7q0-2 2-2Zm1 0V7a5 5 0 0 1 10 0v3M12 14v3',
  clock:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M12 6v6l4 2',
  gear:'M12 2h1.6l.8 2.3 2.2.9 2.2-1.1L21 6.5 20 8.7l.7 2.1 2 .6v2l-2.1.8-.9 2.2 1 2.2-2.2 2.1-2.2-1-2.1.7-.8 2h-2.8l-.8-2-2.1-.8-2.2 1-2.2-2.2 1-2.2-.9-2.1-2-.8v-2.6l2.1-.8.8-2.2-1-2 2.2-2.1 2.1 1 2.2-.9.8-1.7ZM15.7 12a3.7 3.7 0 1 1-7.4 0 3.7 3.7 0 0 1 7.4 0',
  search:'M16.8 10A6.8 6.8 0 1 1 3.2 10a6.8 6.8 0 1 1 13.6 0Zm-2 5L21 21',
  bell:'M4 17q-1 0 0-2l1.4-2V9a6.6 6.6 0 0 1 13.2 0v4l1.4 2q1 2 0 2H4Zm6 3a2.6 2.6 0 0 0 4 0',
  code:'m7 6-6 6 6 6m10-12 6 6-6 6m-3-15-4 18',
  design:'m3 19 1-5L16 2l5 5L9 19l-6 1Zm10-14 5 5',
  widgets:'M4 3h5q1 0 1 1v5q0 1-1 1H4q-1 0-1-1V4q0-1 1-1Zm11 0h5q1 0 1 1v5q0 1-1 1h-5q-1 0-1-1V4q0-1 1-1ZM4 14h5q1 0 1 1v5q0 1-1 1H4q-1 0-1-1v-5q0-1 1-1Zm13-1v8m-4-4h8',
  pulse:'M1 12h5l3-9 5 18 3-9h6', refresh:'M20 9A8.6 8.6 0 1 0 20 16M20 3v6h-6',
  spark:'M11 3q1 9 9 10-8 1-9 9-1-8-9-9 8-1 9-10ZM19 1v6m-3-3h6',
  pause:'M8 5v14m8-14v14', play:'M6 4v16l13-8Z', eye:'M2 12Q12-4 22 12 12 28 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0',
  pin:'m16 2 6 6-2 1-4 4v4l-2 2-9-9 2-2h4l4-4ZM9 15l-7 7',more:'M5 12h.1M12 12h.1M19 12h.1',
  info:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M12 11v6m0-10v.2'
};
function icon(k,size=17) {
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${k==='more'?4:2}" stroke-linecap="round" stroke-linejoin="round"><path d="${glyphs[k]||glyphs.widgets}"/></svg>`;
}
function ticks(n,r,length,width,color,maj=5){
  return Array.from({length:n},(_,i)=>`<path transform="rotate(${i*360/n} 50 50)" d="M50 ${50-r}v${length*(i%maj===0?1.75:1)}" stroke="${color}" stroke-width="${width*(i%maj===0?2:1)}"/>`).join('');
}
const linear=(id,c,d,x=0)=>`<linearGradient id="${id}" x2="${x}" y2="1"><stop stop-color="${c}"/><stop offset="1" stop-color="${d}"/></linearGradient>`;
const tile=(paint)=>`<rect width="100" height="100" rx="23" fill="${paint}"/>`;
const svg=(body,cls='art')=>`<svg class="${cls}" aria-hidden="true" viewBox="0 0 100 100">${body}</svg>`;
const symbols={
 finder:linear('fb','#43cbff','#0382fe')+linear('fw','#fff','#e5effd')+tile('url(#fb)')+
   '<path d="M56 0H79Q100 0 100 24V76Q100 100 77 100H66Q54 81 57 53H40Q41 25 56 0" fill="url(#fw)"/><g stroke="#072247" stroke-width="4.8" stroke-linecap="round" fill="none"><path d="M26 26v10m47-10v10M16 61Q47 88 84 61"/></g>',
 safari:linear('sf','#fefefe','#e5e8ed')+tile('url(#sf)')+linear('oc','#4cd9ff','#0055e8')+
   '<circle cx="50" cy="50" r="44" fill="url(#oc)" stroke="#d0e7ff" stroke-width="2"/>'+ticks(60,41,4.8,.93,'#fff')+
   '<g class="needle"><path d="M16 84 44 44 56 56" fill="#fff"/><path d="M84 16 44 44 56 56" fill="#ff3429"/><path d="M16 84 84 16 56 56" fill="#061456" opacity=".22"/></g>',
 messages:linear('ms','#6cff88','#05bb3e')+tile('url(#ms)')+
   '<path fill="#fff" d="M14 46a36 31 0 1 1 27 30q-8 6-19 7 7-7 8-12Q14 62 14 46"/>',
 chrome:linear('chr','#fff','#ececec')+tile('url(#chr)')+linear('rr','#ff5b46','#db2821')+linear('gr','#06ae53','#008547',1)+linear('yl','#f7b508','#ffda48')+
   '<g class="rotor"><path fill="url(#rr)" d="M12.76 28.5A43 43 0 0 1 87.24 28.5H50L31.4 61Z"/><path fill="url(#gr)" d="M12.76 28.5A43 43 0 0 0 50 93L69 60.5H31Z"/><path fill="url(#yl)" d="M87.24 28.5A43 43 0 0 1 50 93L69 60.5 50 28.5Z"/></g><circle cx="50" cy="50" r="20" fill="#1785fd" stroke="white" stroke-width="4"/>',
 figma:linear('fg','#37373c','#111114')+tile('url(#fg)')+
   '<path d="M50 14H38a12 12 0 0 0 0 24h12" fill="#ff5935"/><path d="M50 14H62a12 12 0 0 1 0 24H50" fill="#ff887b"/><path d="M50 38H38a12 12 0 0 0 0 24h12" fill="#a265ff"/><circle cx="62" cy="50" r="12" fill="#20c6ff"/><path d="M50 62H38a12 12 0 1 0 12 12" fill="#05e296"/>',
 codex:linear('cd','#69dbff','#0850e9',.3)+linear('cb','#fff','#eeeef2')+tile('url(#cb)')+
   '<path fill="url(#cd)" d="M31 79C2 79 1 43 19 36C26 13 60 10 73 31C99 35 96 77 74 79Q60 82 31 79Z"/><path d="m32 42 10 9-10 9M51 60h13" stroke="white" stroke-linecap="round" stroke-linejoin="round" stroke-width="6.7" fill="none"/>',
 folder:linear('fo','#36c5ff','#1471de')+linear('fr','#92e3ff','#39acfe')+
  '<path d="M2 77V18Q2 10 11 10H32L44 20H89Q98 20 98 28V77" fill="url(#fo)"/><rect x="6" y="27" width="88" height="60" rx="7" fill="#f2f9ff"/><path d="M2 42Q2 33 10 33H90Q98 33 98 42V80Q98 90 88 90H12Q2 90 2 80Z" fill="url(#fr)" stroke="#c8f4ff" stroke-width="1.6"/><path d="M50 45v23m-10-9 10 10 10-10M35 70v6h30v-6" stroke="#1675ba" fill="none" opacity=".66" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>',
 trash:'<linearGradient id="bin"><stop stop-color="#fff"/><stop offset=".32" stop-color="#d8e1eb"/><stop offset=".68" stop-color="#f2f6ff"/><stop offset=".94" stop-color="#adbbc8"/><stop offset="1" stop-color="#fff"/></linearGradient><path d="M12 14 20 88C24 101 76 101 80 88L88 14Z" fill="url(#bin)" stroke="#ecf3ff" stroke-width="2"/><ellipse cx="50" cy="14" rx="38" ry="10" fill="#87919e" stroke="#f8fbff" stroke-width="4"/><ellipse cx="50" cy="16" rx="34" ry="6" fill="#c1c9d5"/><g fill="none" stroke="#8893a3" stroke-width="3" stroke-linecap="round" opacity=".44"><path d="M23 30 28 82M34 32 37 85M45 33 46 86M56 33 55 86M67 32 64 85M78 30 73 82"/></g>',
 clock:linear('dial','#fff','#e6e7ef')+'<circle cx="50" cy="50" r="49" fill="url(#dial)" stroke="#fff" stroke-width="1.5"/>'+ticks(60,45,4,.82,'#24252e')+
   '<g stroke="#161622" stroke-linecap="round"><path class="hour" d="M50 50V29" stroke-width="5.8"/><path class="minute" d="M50 50V17" stroke-width="4.6"/></g><circle cx="50" cy="50" r="4.8" fill="#101018"/><g class="second" fill="#ff6924"><path d="M50 59V10" stroke="#ff6924" stroke-width="1.7"/><circle cx="50" cy="50" r="2.7"/></g>'
};
// Components can display the same icon in the Dock and a dialog simultaneously.
// Hidden SVG definitions must never shadow gradients in a visible icon.
let artSequence=0;
function art(id) {
  const source = state.art[id] || (id==='codex'?'assets/codex-app.png':id==='idea'?'assets/idea.png':id==='warp'?'assets/warp-app.png':null);
  if (source) return `<img class="art${state.art[id]?' system-art':''}" draggable="false" alt="" src="${source}">`;
  if (id==='dockit') return '<img class="art" alt="" src="assets/dockit.svg">';
  if(!symbols[id])return icon(id,24);
  const suffix='-'+(++artSequence);
  return svg(symbols[id].replace(/(id="|url\(#)([a-z]+)/g,(_,prefix,ref)=>prefix+ref+suffix));
}
function sky(code) {
  return `<span class="sky ${code>3?'rain':code>1?'cloudy':code===0?'clear':''}"><i></i><b></b><em></em></span>`;
}
