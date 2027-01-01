// The Mac you own, seen from above with its lid off: real proportions and part positions, drawn as light and glass over the heat.
const {DK,t}=require('./theme');const X=require('./fin'),{mix}=X;const AR=require('./art');
const INKM=t('#2B1408','#FFF3EA'),W=v=>`rgba(255,255,255,${v})`;
const rr=(x,y,w,h,r)=>`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}"`;
// a frosted part; a softer one for things without a sensor
const part=(x,y,w,h,r,a=t(.46,.17))=>`${rr(x,y,w,h,r)} fill="#fff" fill-opacity="${a}"/>${rr(x+.4,y+.4,w-.8,h-.8,r-.4)} fill="none" stroke="#fff" stroke-opacity="${t(.85,.3)}" stroke-width=".8"/>`;
const quiet=(x,y,w,h,r)=>part(x,y,w,h,r,t(.2,.07));
const line=(d,w=1,o=t(.7,.26))=>`<path d="${d}" fill="none" stroke="#fff" stroke-opacity="${o}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;
// a fan: soft well, swept light blades, a clear hub
const fan=(cx,cy,R,n,dur)=>{const h=R*.3,b=[],e=[];for(let i=0;i<=14;i++){const u=i/14,r=h+(R-3-h)*u,a=1.05*Math.pow(u,1.15)-Math.PI/2,w=2*Math.PI/n*.8*(1-.25*u);b.push([r*Math.cos(a),r*Math.sin(a)]);e.push([r*Math.cos(a+w),r*Math.sin(a+w)])}const f=p=>p.map(v=>v.toFixed(2)).join(' ');const d='M'+b.map(f).join('L')+'L'+e.reverse().map(f).join('L')+'Z';
return `<g transform="translate(${cx} ${cy})"><circle r="${R}" fill="#fff" fill-opacity="${t(.3,.1)}"/><g style="animation: spin ${dur}s linear infinite"><g fill="url(#mbl)">${Array.from({length:n},(_,i)=>`<path d="${d}" transform="rotate(${(i*360/n).toFixed(2)})"/>`).join('')}</g></g><circle r="${R-.5}" fill="none" stroke="#fff" stroke-opacity="${t(.9,.36)}"/><circle r="${h}" fill="${t('#fff','#5A3524')}" fill-opacity="${t(.92,.9)}"/><circle r="${h-.4}" fill="none" stroke="#fff" stroke-opacity="${t(1,.4)}" stroke-width=".8"/></g>`};
const grille=(x,y,w,h)=>{let d='';for(let j=0;j*5+2.5<h;j++)for(let i=0;i*5+2.5<w;i++)d+=`M${(x+2.5+i*5).toFixed(1)} ${(y+2.5+j*5).toFixed(1)}h.01`;return line(d,1.7,t(.8,.3))};
const pipe=(d,w)=>`<path d="${d}" fill="none" stroke="#fff" stroke-opacity="${t(.42,.14)}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/><path d="${d}" fill="none" stroke="#fff" stroke-opacity="${t(.6,.2)}" stroke-width="1" stroke-linecap="round" transform="translate(0 ${-w*.24})"/>`;
const port=(x,y,w,h)=>`${rr(x,y,w,h,Math.min(w,h)/2)} fill="${t('#5B3A28','#0E0604')}" fill-opacity="${t(.55,.8)}"/>`;
const M={
// 14-inch MacBook Pro: hinge at the top, fans in the upper corners, chip between them, six battery cells and the trackpad below, speakers down both sides
macbook:{w:392,h:277,x:14,y:46,r:25,ey:0,
 at:{cpu:[138,26,64,68],gpu:[206,26,48,68],memory:[98,101,95,25],ssd:[199,101,95,25],battery:[40,138,312,126]},
 P:[[60,64,38],[332,64,37],[10,110,31],[382,110,31],[20,220,29],[372,220,29],[196,268,29],[120,60,47],[272,60,46],[90,200,31],[300,200,31],[196,4,36]],
 draw(){const cw=48.6;return `${line('M70 1.500H322',3,t(.8,.3))}
${pipe('M60 21C84 14 108 17 138 34M332 21C308 14 284 17 254 34',9)}${quiet(24,14,72,11,5)}${quiet(296,14,72,11,5)}${line(Array.from({length:13},(_,i)=>`M${30+i*5} 17.500v4M${302+i*5} 17.500v4`).join(''),1)}
<path d="M10 34a7 7 0 0 1 7 -7h2v75a24 24 0 0 0 24 24h306a24 24 0 0 0 24 -24V27h2a7 7 0 0 1 7 7v82a14 14 0 0 1 -14 14H24a14 14 0 0 1 -14 -14Z" fill="#fff" fill-opacity="${t(.16,.05)}" stroke="#fff" stroke-opacity="${t(.5,.16)}" stroke-width=".8"/>
${fan(60,66,37,17,3.4)}${fan(332,66,37,17,3.2)}
${quiet(100,20,192,78,15)}${part(106,26,28,68,8)}${part(258,26,28,68,8)}${line('M106 60h28M258 60h28',.8)}
${[0,1,2,3,4,5].map(i=>`${part(+(40+i*52.7).toFixed(1),138,cw,126,12,t(.3,.1))}${line(`M${(40+i*52.7+17).toFixed(1)} 145h${cw-34}`,2,t(.9,.34))}`).join('')}
${rr(125,186,142,78,11)} fill="none" stroke="#fff" stroke-opacity="${t(.95,.4)}" stroke-width="1" stroke-dasharray="1 4" stroke-linecap="round"/>
${grille(13,140,20,122)}${grille(359,140,20,122)}`},
 edge(){return `${port(-1,20,4,24)}${port(-1,54,4,14)}${port(-1,74,4,14)}${port(-1,96,4,8)}${port(389,22,4,22)}${port(389,56,4,14)}${port(389,80,4,28)}`},
 mem:[[106,26,28,68,8],[258,26,28,68,8]]},
// 13-inch MacBook Air: no fans. The logic board is a strip under the hinge, two wide battery cells below it, two more beside the trackpad; speakers sit at the hinge
air:{w:392,h:277,x:14,y:46,r:27,sg:60,name:'MacBook Air',
 at:{memory:[30,30,78,66],cpu:[114,30,88,66],gpu:[206,30,72,66],ssd:[284,30,78,66],battery:[20,118,352,60]},
 P:[[60,110,34],[332,110,32],[196,108,42],[196,6,35],[20,200,28],[372,200,28],[196,240,28],[110,160,31],[282,160,31],[8,60,30],[384,60,29]],
 draw(){return `${line('M70 1.500H322',3,t(.8,.3))}${grille(34,8,112,7)}${grille(246,8,112,7)}${quiet(22,22,348,84,18)}
${part(20,118,174,60,13,t(.3,.1))}${part(198,118,174,60,13,t(.3,.1))}${part(20,184,94,78,13,t(.3,.1))}${part(278,184,94,78,13,t(.3,.1))}
${rr(122,186,148,76,11)} fill="none" stroke="#fff" stroke-opacity="${t(.95,.4)}" stroke-width="1" stroke-dasharray="1 4" stroke-linecap="round"/>`},
 edge(){return `${port(-1,20,4,24)}${port(-1,54,4,14)}${port(-1,74,4,14)}${port(389,24,4,8)}`}},
// 24-inch iMac from the front, without its screen: speaker chambers above, the small logic board in the chin with a fan at each end
imac:{w:372,h:252,x:24,y:46,r:18,sg:50,name:'iMac',view:'seen from the front without its screen',
 at:{cpu:[88,144,98,60],gpu:[190,144,94,60],memory:[88,208,96,25],ssd:[188,208,96,25]},
 P:[[45,190,35],[327,190,35],[76,66,28],[296,66,28],[186,50,28.5],[186,118,36],[110,120,31],[262,120,31],[186,246,33]],
 draw(){return `${quiet(16,16,122,108,16)}${quiet(234,16,122,108,16)}${quiet(152,28,68,62,14)}${quiet(80,136,212,105,18)}
${fan(45,190,28,15,3.6)}${fan(327,190,28,15,3.4)}${grille(18,232,55,8)}${grille(300,232,55,8)}<circle cx="186" cy="10" r="2.400" fill="#fff" fill-opacity="${t(.9,.45)}"/>`},
 edge(){return `<path d="M142 246H230L236 268a4 4 0 0 1 -4 5H140a4 4 0 0 1 -4 -5Z" fill="#fff" fill-opacity="${t(.5,.12)}" stroke="#fff" stroke-opacity="${t(.9,.3)}" stroke-width=".8"/>`},
 labels:[['Left speaker',77,70],['Right speaker',295,70]]},
// Mac mini: a small square. The power supply is a bare board that spans the case, the fan lies in its own layer over it, the chip in front, storage on the right
mini:{w:276,h:276,x:72,y:46,r:58,
 at:{cpu:[84,152,58,66],gpu:[146,152,50,66],memory:[84,226,112,25],ssd:[210,66,54,92]},
 P:[[138,80,33],[36,110,34],[36,210,28],[240,220,29],[138,10,28],[138,262,29],[20,30,27],[256,30,27],[72,186,35],[214,190,33]],
 draw(){return `${part(20,17,236,41,19,t(.3,.1))}${line(Array.from({length:8},(_,i)=>`M${205+i*5} 30v15`).join(''),1.2)}${pipe('M112 140C112 128 118 122 138 122S164 128 164 140',10)}
<circle cx="138" cy="81" r="60" fill="${t('#B0521A','#000')}" opacity="${t(.2,.4)}" filter="url(#hbl)"/>${fan(138,78,56,21,5)}${quiet(56,144,148,82,18)}${part(62,152,18,66,7)}`},
 edge(){return `${port(64,-1,22,4)}${port(96,-1,18,4)}${port(122,-1,20,4)}${port(152,-1,13,4)}${port(171,-1,13,4)}${port(190,-1,13,4)}${port(92,273,13,4)}${port(112,273,13,4)}${port(170,273,7,4)}`},
 mem:[[62,152,18,66,7]],labels:[['Power supply',54,40]]},
// Mac Studio: two large fans across the back, one wide chip ringed by memory, storage modules in the front corners
studio:{w:276,h:276,x:72,y:46,r:42,
 at:{cpu:[70,140,54,72],gpu:[128,140,78,72],memory:[90,227,96,25],ssd:[14,226,68,40]},
 P:[[72,70,34],[204,70,34],[138,14,29],[16,16,27],[260,16,27],[16,150,31],[260,150,32],[240,240,30],[138,266,31],[138,110,44]],
 draw(){return `${pipe('M72 116V132M104 116V132M138 116V132M172 116V132M204 116V132',9)}${fan(72,68,54,23,4.4)}${fan(204,68,54,23,4.2)}
${quiet(34,132,208,88,18)}${[0,1].map(i=>`${part(41,140+i*38,24,34,7)}${part(211,140+i*38,24,34,7)}`).join('')}${quiet(194,226,68,40,14)}`},
 edge(){return `${[52,70,88,106].map(x=>port(x,-1,12,4)).join('')}${port(126,-1,16,4)}${port(150,-1,20,4)}${port(178,-1,11,4)}${port(195,-1,11,4)}${port(212,-1,16,4)}${port(84,273,13,4)}${port(104,273,13,4)}${port(160,273,30,4)}`},
 mem:[[41,140,24,34,7],[41,178,24,34,7],[211,140,24,34,7],[211,178,24,34,7]]}};
function picture(kind,S){const m=M[kind],{w,h,r}=m,c=k=>{const [x,y,a,b]=m.at[k];return [x+a/2,y+b/2]};
 const P=[...S.map(s=>[...c(s[0]),s[2]]),...m.P,...[[0,0],[w,0],[0,h],[w,h]].map(q=>[...q,27])];
 const f=AR.field(P,[0,0,w,h],m.sg||(kind==='macbook'?60:50));const mx=Math.max(...S.map(s=>s[2]));let o='',iso='';for(let v=28;v<=mx+1;v+=1.25)o+=`<path d="${AR.contour(f,[0,0,w,h],7,v)}" fill="${AR.heat(v+.6)}"/>`;for(let v=33;v<=mx-2;v+=5)iso+=AR.contour(f,[0,0,w,h],7,v);
 return `<svg role="img" aria-label="Heat map of your ${m.name||({macbook:'MacBook Pro',mini:'Mac mini',studio:'Mac Studio'})[kind]}, ${m.view||'seen from above with the lid off'}" width="${w+8}" height="${h+8}" viewBox="-4 -4 ${w+8} ${h+8}" style="position: absolute; left: ${m.x-4}px; top: ${m.y-4}px; overflow: visible"><defs><clipPath id="mcl">${rr(0,0,w,h,r)}/></clipPath><filter id="hbl" x="-5%" y="-5%" width="110%" height="110%"><feGaussianBlur stdDeviation="6"/></filter><filter id="msh" x="-20%" y="-20%" width="140%" height="150%"><feGaussianBlur stdDeviation="14"/></filter><linearGradient id="mbl" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="${t(.95,.6)}"/><stop offset="1" stop-color="#fff" stop-opacity="${t(.3,.14)}"/></linearGradient><linearGradient id="mrm" x1="0" y1="0" x2=".7" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="${t(1,.62)}"/><stop offset=".5" stop-color="#fff" stop-opacity="${t(.6,.2)}"/><stop offset="1" stop-color="#fff" stop-opacity="${t(.9,.38)}"/></linearGradient></defs>
${rr(12,26,w-24,h-14,r)} fill="${t('#B0521A','#000')}" opacity="${t(.34,.6)}" filter="url(#msh)"/>${m.edge()}<g clip-path="url(#mcl)">${rr(0,0,w,h,r)} fill="${AR.heat(28)}"/><g filter="url(#hbl)">${o}</g><path d="${iso}" fill="none" stroke="#fff" stroke-opacity="${t(.4,.16)}" stroke-width=".6"/>${m.draw()}</g>${rr(1,1,w-2,h-2,r-1)} fill="none" stroke="url(#mrm)" stroke-width="2.500"/>${(m.labels||[]).map(([q,x,y])=>`<g font-size="11" letter-spacing="-.2" fill="${INKM}" text-anchor="middle">${q.split(' ').map((z,i)=>`<text x="${x}" y="${y+i*12-6}">${z}</text>`).join('')}</g>`).join('')}</svg>`}
module.exports={M,picture,INKM};
