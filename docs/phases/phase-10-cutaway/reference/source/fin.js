// The finish: one light from the upper left, bevelled parts, fine internal structure. Vectors only.
const {DK,t}=require('./theme');const {rng}=require('./lib');
const hx=c=>{c=c.replace('#','');if(c.length===3)c=[...c].map(x=>x+x).join('');return [0,2,4].map(i=>parseInt(c.slice(i,i+2),16))};
const mix=(a,b,p)=>{const x=hx(a),y=hx(b);return '#'+x.map((v,i)=>Math.round(v+(y[i]-v)*p).toString(16).padStart(2,'0')).join('')};
const up=(c,p=.14)=>mix(c,'#ffffff',p),dn=(c,p=.14)=>mix(c,'#000000',p);
const lit=(c,a=.12,b=.12,d=180)=>`linear-gradient(${d}deg, ${up(c,a*.7)}, ${c} 50%, ${dn(c,b*.75)})`;
// raised part, sunken part, sheet card
const RAISE='inset 0 .5px 0 rgba(255,255,255,.34), inset 0 0 0 .5px rgba(255,255,255,.12), 0 1px 2px rgba(0,0,0,.18), 0 14px 26px -14px rgba(0,0,0,.55)';
const SINK='inset 0 1px 4px rgba(0,0,0,.35), inset 0 0 0 .5px rgba(255,255,255,.07)';
const SOFTUP=t('0 0 0 .5px rgba(20,24,28,.05), 0 1px 1px rgba(20,24,28,.03), 0 10px 24px -16px rgba(20,24,28,.18)','inset 0 .5px 0 rgba(255,255,255,.09), 0 0 0 .5px rgba(255,255,255,.05)');
const FILL='inset 0 .5px 0 rgba(255,255,255,.24)';
// a line with its own light
const glow=(d,c,o={})=>{const g=(o.g||7)*.9,q=(o.go||.2)*.8,v=o.v?'vector-effect="non-scaling-stroke"':'';return Array.from({length:9},(_,k)=>{const u=(k+1)/9;return [(o.w||2)+g*2.3*(1-u)+.6,q*.2*u]}).map(([w,a])=>`<path d="${d}" fill="none" stroke="${c}" stroke-width="${w.toFixed(1)}" stroke-linejoin="round" stroke-linecap="round" opacity="${a.toFixed(4)}" ${v}/>`).join('')+`<path d="${d}" fill="none" stroke="${o.top||c}" stroke-width="${o.w||2}" stroke-linejoin="round" stroke-linecap="round" ${v}/>`};
const vg=(id,c,a,b,c2)=>`<linearGradient id="${id}" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="${c}" stop-opacity="${a}"/><stop offset="1" stop-color="${c2||c}" stop-opacity="${b}"/></linearGradient>`;
// fan rotor with filled blades
const rotor=(R,n=13,id='frt')=>{const h=R*.36;return `<g fill="url(#${id})" stroke="rgba(0,0,0,.45)" stroke-width=".6">${Array.from({length:n},(_,i)=>`<path d="M${(-h*.18).toFixed(2)} ${(-h).toFixed(2)}C${(h*.35).toFixed(2)} ${(-R*.55).toFixed(2)} ${(h*.15).toFixed(2)} ${(-R*.8).toFixed(2)} ${(-h*.35).toFixed(2)} ${(-R*.985).toFixed(2)}A${R} ${R} 0 0 1 ${(R*.2).toFixed(2)} ${(-R*.98).toFixed(2)}C${(h*.95).toFixed(2)} ${(-R*.75).toFixed(2)} ${(h*.95).toFixed(2)} ${(-R*.55).toFixed(2)} ${(h*.42).toFixed(2)} ${(-h*.92).toFixed(2)}Z" transform="rotate(${(i*360/n).toFixed(1)})"/>`).join('')}</g>`};
const rotd=(id='frt')=>`<linearGradient id="${id}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#A9B5BF"/><stop offset=".5" stop-color="#5F6C77"/><stop offset="1" stop-color="#2D363D"/></linearGradient>`;
const hubd=`<radialGradient id="fhub" cx=".36" cy=".3" r=".8"><stop offset="0" stop-color="#6E7B86"/><stop offset=".45" stop-color="#2A3238"/><stop offset="1" stop-color="#0D1113"/></radialGradient><linearGradient id="fhou" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#4C5861"/><stop offset=".5" stop-color="#1B2126"/><stop offset="1" stop-color="#0E1214"/></linearGradient>`;
const defs=x=>`<svg aria-hidden="true" width="0" height="0" style="position: absolute"><defs>${x}</defs></svg>`;
const lum=c=>{const [r,g,b]=hx(c);return (r*.3+g*.59+b*.11)/255};
// light a picture throws on the stage behind it
const pool=(c,o={})=>`<span aria-hidden="true" style="position: absolute; inset: 0; pointer-events: none; background: radial-gradient(${o.w||78}% ${o.h||62}% at ${o.x||50}% ${o.y||62}%, ${c}${o.a||'5C'}, ${c}${o.b||'22'} 48%, ${c}00 100%)"></span>`;
const hexa=(c,a)=>c+Math.round(a*255).toString(16).padStart(2,'0');
// a tinted frosted tile: the part's own colour, lit from the upper left
const glass=(c,o={})=>t(`background: linear-gradient(162deg, ${mix(c,'#ffffff',o.a??.74)}, ${mix(c,'#ffffff',o.b??.5)}); box-shadow: inset 0 0 0 1px rgba(255,255,255,.6), 0 12px 24px -16px ${hexa(mix(c,'#000000',.45),.5)}`,`background: linear-gradient(162deg, ${hexa(mix(c,'#101018',.3),o.p??.52)}, ${hexa(mix(c,'#101018',.3),o.q??.3)}); box-shadow: inset 0 1px 0 rgba(255,255,255,.22), inset 0 0 0 1px rgba(255,255,255,.07)`);
// the more readable of black and white on a colour
const rl=c=>{const [r,g,b]=hx(c).map(v=>{v/=255;return v<=.03928?v/12.92:Math.pow((v+.055)/1.055,2.4)});return .2126*r+.7152*g+.0722*b};
const ink=c=>1.05/(rl(c)+.05)>(rl(c)+.05)/.05?'#FFFFFF':'#000000';
module.exports={ink,hexa,glass,pool,lum,mix,up,dn,lit,RAISE,SINK,SOFTUP,FILL,glow,vg,rotor,rotd,hubd,defs};
