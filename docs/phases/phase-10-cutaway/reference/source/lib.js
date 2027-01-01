const fs=require('fs'),path=require('path');
const ROOT=process.env.OUT||path.join(__dirname,'out');fs.mkdirSync(ROOT,{recursive:true});
const I={
grid:'<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>',
cpu:'<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="10" y="10" width="4" height="4" rx=".6"/><path d="M9 3v3M15 3v3M9 18v3M15 18v3M3 9h3M3 15h3M18 9h3M18 15h3"/>',
memory:'<path d="M3 8a1.5 1.5 0 0 1 1.5-1.5h15A1.5 1.5 0 0 1 21 8v8H3z"/><path d="M7 10v3M12 10v3M17 10v3M6 16v2.5M10 16v2.5M14 16v2.5M18 16v2.5"/>',
gpu:'<path d="M12 3l8 4.5v9L12 21l-8-4.5v-9z"/><path d="M12 12l8-4.5M12 12v9M12 12L4 7.5"/>',
thermal:'<path d="M14 14.2V5a2 2 0 1 0-4 0v9.2a4 4 0 1 0 4 0z"/><path d="M12 9v8"/>',
fan:'<circle cx="12" cy="12" r="1.8"/><path d="M12 10.2C11 7 12.5 3.5 15.5 3.8c2.6.3 2.300 4.600-2 6.900M13.700 12.600c3.200-.9 6.500.8 6.100 3.800-.4 2.600-4.700 2-6.800-2.300M11.400 13.700c.8 3.200-1 6.500-4 6-2.600-.5-1.900-4.800 2.500-6.700M10.300 11.400C7.100 12.200 3.900 10.300 4.400 7.300c.5-2.500 4.800-1.700 6.600 2.700"/>',
network:'<path d="M3.500 9.500a12 12 0 0 1 17 0M6.500 12.800a7.800 7.800 0 0 1 11 0M9.500 16a3.600 3.600 0 0 1 5 0"/><circle cx="12" cy="19" r=".8" fill="currentColor"/>',
disk:'<rect x="3.500" y="13" width="17" height="7" rx="2"/><path d="M4 14l2.600-8.200A2 2 0 0 1 8.500 4.500h7a2 2 0 0 1 1.900 1.300L20 14"/><path d="M16.500 16.500h.01M13.500 16.500h.01" stroke-width="2.200"/>',
power:'<rect x="2.500" y="7.500" width="16.500" height="9" rx="2.500"/><path d="M21.500 10.500v3"/><rect x="5" y="10" width="8.500" height="4" rx="1" fill="currentColor" stroke="none"/>',
pin:'<path d="M9 4h6l-.8 6 2.800 3H7l2.800-3zM12 13v7"/>',more:'<path d="M6 12h.01M12 12h.01M18 12h.01" stroke-width="2.600"/>',
pause:'<path d="M9 6v12M15 6v12" stroke-width="2.400"/>',play:'<path d="M8 5.500l10 6.500-10 6.500z" fill="currentColor"/>',
gear:'<circle cx="12" cy="12" r="3"/><path d="M12 3.500v2.300M12 18.200v2.300M3.500 12h2.300M18.200 12h2.300M6 6l1.600 1.600M16.400 16.400L18 18M6 18l1.600-1.600M16.400 7.600L18 6"/>',
info:'<circle cx="12" cy="12" r="8.500"/><path d="M12 11v5M12 8h.01"/>',chev:'<path d="M9 6l6 6-6 6"/>',down:'<path d="M6 9l6 6 6-6"/>',
search:'<circle cx="11" cy="11" r="6"/><path d="M15.500 15.500L20 20"/>',bell:'<path d="M6 16.500h12l-1.500-2.500v-3.500a4.500 4.500 0 0 0-9 0V14zM10.300 19.500a2 2 0 0 0 3.400 0"/>',
copy:'<rect x="8.500" y="8.500" width="11" height="11" rx="2"/><path d="M15 5.500H6.500A2 2 0 0 0 4.500 7.500V15"/>',eject:'<path d="M12 5.500l6.500 7.500h-13zM5.500 17.500h13"/>',
open:'<path d="M8 16L17 7M9.500 7H17v7.500"/>',check:'<path d="M5 12.500l4.500 4.500L19 7.500"/>',plus:'<path d="M12 5v14M5 12h14"/>',minus:'<path d="M5 12h14"/>',x:'<path d="M6.500 6.500l11 11M17.500 6.500l-11 11"/>',
drag:'<path d="M5 9h14M5 15h14"/>',plug:'<path d="M9 3.500V8M15 3.500V8M6.500 8h11v3a5.500 5.500 0 0 1-11 0zM12 16.500V21"/>',
menubar:'<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 9h18M14 7h.01M17 7h.01"/>',mac:'<rect x="5" y="5" width="14" height="10" rx="1.500"/><path d="M2.500 18.500h19"/>',
globe:'<circle cx="12" cy="12" r="8.500"/><path d="M3.500 12h17M12 3.500c5 5 5 12 0 17M12 3.500c-5 5-5 12 0 17"/>',router:'<rect x="4" y="13" width="16" height="6" rx="1.500"/><path d="M8 13V6M16 13V6M7.500 16h.01M11 16h.01"/>',
folder:'<path d="M3.500 7a1.500 1.500 0 0 1 1.500-1.500h4l2 2.500h8a1.500 1.500 0 0 1 1.500 1.500V17a1.500 1.500 0 0 1-1.500 1.500H5A1.500 1.500 0 0 1 3.500 17z"/>',warn:'<path d="M12 4.500l8.500 15h-17zM12 10v4.500M12 17h.01"/>',
up:'<path d="M12 19V5M6 11l6-6 6 6"/>',dn:'<path d="M12 5v14M6 13l6 6 6-6"/>',help:'<circle cx="12" cy="12" r="8.500"/><path d="M9.700 9.500a2.400 2.400 0 1 1 3.300 2.200c-.7.300-1 .8-1 1.600M12 16.300h.01"/>',
bolt:'<path d="M13 3L5.500 13.500H12L11 21l7.500-10.500H12z" fill="currentColor"/>',sleep:'<path d="M19.500 14.500A8 8 0 1 1 9.500 4.500a6.500 6.500 0 0 0 10 10z"/>'};
const ic=(n,s=16,w=1.7,st='')=>`<svg aria-hidden="true" width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round" style="display: block; flex: none; ${st}">${I[n]}</svg>`;
const CATS=[['cpu','CPU','CPU'],['memory','Memory','Memory'],['gpu','GPU','GPU'],['thermal','Temperature','Temperature'],['fan','Fans','Fans'],['network','Network','Network'],['disk','Disk','Disk'],['power','Battery','Battery']];
const APPC={Xcode:'#2F7BEA',WindowServer:'#6B7684',Safari:'#1F9BD7',Slack:'#7A3E9D',Spotlight:'#5A6472',Figma:'#E0533D',Music:'#E0355B',Photos:'#C9872B',Zoom:'#2D6CDF'};
const app=(n,s=18,r=5)=>`<span aria-hidden="true" style="width: ${s}px; height: ${s}px; border-radius: ${r}px; background: ${APPC[n]}; color: #fff; font-size: ${Math.round(s*.58)}px; font-weight: 700; display: inline-flex; align-items: center; justify-content: center; flex: none">${n[0]}</span>`;
function rng(seed){let a=seed;return()=>{a|=0;a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}}
function series(seed,n,base,amp,end){const r=rng(seed);let v=base,o=[];for(let i=0;i<n;i++){v+=(r()-.5)*amp;v+=(base-v)*.18;if(r()>.93)v+=amp*(.6+r());o.push(Math.max(base*.12,v))}if(end!=null){o[n-1]=end}return gs(o)}
const gs=(a,q=1.7)=>{const n=a.length,k=[...Array(9)].map((_,i)=>Math.exp(-((i-4)**2)/(2*q*q)));return a.map((v,i)=>{let s=0,w=0;for(let j=-4;j<=4;j++){const p=i+j;if(p<0||p>=n)continue;s+=a[p]*k[j+4];w+=k[j+4]}const g=s/w,u=Math.max(0,1-(n-1-i)/9),e=u*u*(3-2*u);return g*(1-e)+a[n-1]*e})};
// monotone cubic through every point: smooth, never overshoots
const mono=P=>{const n=P.length,f=x=>+x.toFixed(2);if(n<3)return 'M'+P.map(p=>p.map(f).join(' ')).join(' L');const d=[],m=[];for(let i=0;i<n-1;i++)d.push((P[i+1][1]-P[i][1])/((P[i+1][0]-P[i][0])||1e-6));m[0]=d[0];m[n-1]=d[n-2];for(let i=1;i<n-1;i++)m[i]=d[i-1]*d[i]<=0?0:2*d[i-1]*d[i]/(d[i-1]+d[i]);let o=`M${f(P[0][0])} ${f(P[0][1])}`;for(let i=0;i<n-1;i++){const h=(P[i+1][0]-P[i][0])/3;o+=`C${f(P[i][0]+h)} ${f(P[i][1]+m[i]*h)} ${f(P[i+1][0]-h)} ${f(P[i+1][1]-m[i+1]*h)} ${f(P[i+1][0])} ${f(P[i+1][1])}`}return o};
const pts=(a,w,h,max,y0=0)=>a.map((v,i)=>[+(i*w/(a.length-1)).toFixed(1),+(y0+h-Math.min(1,v/max)*h).toFixed(1)]);
const line=(a,w,h,max,y0=0)=>mono(pts(a,w,h,max,y0));
const area=(a,w,h,max,y0=0)=>line(a,w,h,max,y0)+` L${w} ${y0+h} L0 ${y0+h} Z`;
const spark=(seed,base,amp,w,h,col,max,sw=1.5)=>{const a=series(seed,24,base,amp);return `<svg aria-hidden="true" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="display: block; flex: none"><path d="${line(a,w,h-2,max||Math.max(...a)*1.1,1)}" fill="none" stroke="${col}" stroke-width="${sw}" stroke-linejoin="round"/></svg>`};
const GLOSS={
cpu_usage:['CPU usage','How much of the processor is busy running apps (User) and macOS itself (System).','5–25% at rest or browsing.'],
load_average:['Load average','How many tasks were running or waiting over the last 1, 5 and 15 minutes.','Healthy while it stays below your core count.'],
pe_cores:['Performance and efficiency cores','Fast cores handle demanding work. Efficiency cores handle background work and save power.','Efficiency cores busy, performance cores mostly quiet.'],
pressure:['Memory pressure','How hard macOS is working to keep enough memory free.','Normal. Full memory with normal pressure is healthy.'],
swap:['Swap','Space on your SSD that macOS borrows when memory runs out.','A few hundred MB is ordinary.'],
wired:['Wired memory','Memory macOS and drivers hold in place. It cannot be compressed or moved.','1.5–4 GB.'],
compressed:['Compressed memory','Idle memory squeezed in place so more fits.','0.5–4 GB when many apps are open.'],
engines:['GPU engines','Tiler sorts the geometry, renderer draws the pixels. Device is the whole chip.','Below 25% on the desktop.'],
vram:['Graphics memory','Memory your apps have handed to the GPU, against the most macOS recommends.','Below 75% of the maximum.'],
thermal:['Thermal pressure','macOS’s own judgment of how hot the whole Mac is running.','Nominal every day, Fair during long bursts.'],
fan:['Fan speed','Each fan runs between its slowest and fastest speed. macOS decides.','Near the minimum when the Mac is quiet.'],
latency:['Latency','Time for a small request to reach the internet and come back.','Under 50 ms feels instant.'],
rssi:['Signal strength (RSSI)','How loud your Wi-Fi is. Closer to 0 is stronger.','−30 to −60 dBm is strong.'],
snr:['Signal to noise (SNR)','How far your Wi-Fi stands out from interference.','25 dB or more is reliable.'],
iops:['IOPS','Separate reads or writes finished each second.','Tens when idle, thousands during a build.'],
wear:['SSD wear','How much of its rated writing life the drive has used.','A few percent a year.'],
cycles:['Cycle count','One cycle is 100% of charge used, even across several days.','Rated for about 1,000.'],
capacity:['Battery health','How much a full charge holds now, compared with new.','80–100% is normal.'],
energy:['App energy','Processor power each app draws, estimated by macOS.','Well under 1 W for a quiet app.'],
awake:['Keeping your Mac awake','Apps that asked macOS not to sleep.','Empty most of the time.'],
disk:['Purgeable space','Files macOS can delete by itself when it needs room.','Counts as free when an app asks.']};
class C{ // component builder
constructor(){this.T={};this.G={};this.R={};this.extra='';this.init={}}
tog(id,def=false,on={},off={}){this.T[id]={def,on,off};return id}
grp(id,keys,def,on={},off={}){this.G[id]={keys,def:def||keys[0],on,off};return id}
range(id,def,fmt){this.R[id]={def,fmt};return id}
script(w,h,props={}){
const st={...this.init};for(const k in this.T)st['t_'+k]=this.T[k].def;for(const k in this.G)st['g_'+k]=this.G[k].def;for(const k in this.R)st['r_'+k]=this.R[k].def;
const T=Object.fromEntries(Object.entries(this.T).map(([k,v])=>[k,[v.on,v.off]])),G=Object.fromEntries(Object.entries(this.G).map(([k,v])=>[k,[v.keys,v.on,v.off]]));
const dp=JSON.stringify({...props,$preview:{width:w,height:h}}).replace(/&/g,'&amp;').replace(/'/g,'&#39;');
return `<script type="text/x-dc" data-dc-script data-props='${dp}'>
class Component extends DCLogic {
  constructor(props) { super(props); this.state = ${JSON.stringify(st)}; }
  renderVals() {
    const s = this.state, v = {}, set = (o) => () => this.setState(o);
    const T = ${JSON.stringify(T)};
    const G = ${JSON.stringify(G)};
    v.t = {}; for (const k in T) { const on = !!s['t_' + k]; v.t[k] = { on, off: !on, flip: set({ ['t_' + k]: !on }), show: set({ ['t_' + k]: true }), hide: set({ ['t_' + k]: false }), ...(on ? T[k][0] : T[k][1]) }; }
    for (const g in G) { v[g] = { val: s['g_' + g] }; for (const k of G[g][0]) { const on = s['g_' + g] === k; v[g][k] = { on, off: !on, go: set({ ['g_' + g]: k }), ...(on ? G[g][1] : G[g][2]) }; } }
    v.r = {};
${Object.entries(this.R).map(([k,r])=>`    v.r.${k} = { v: s.r_${k}, text: ((x) => ${r.fmt})(s.r_${k}), set: (e) => this.setState({ r_${k}: Number(e.target.value) }) };`).join('\n')}
${this.extra}
    return v;
  }
}
</script>`}}
const FONTS={A:'https://fonts.googleapis.com/css2?family=Archivo:wdth,wght@75..125,400..800&display=swap',B:'https://fonts.googleapis.com/css2?family=Sofia+Sans+Semi+Condensed:wght@400..800&display=swap',C:'https://fonts.googleapis.com/css2?family=Funnel+Display:wght@400..800&family=Funnel+Sans:wght@400..700&display=swap'};
const board={};
function emit(dir,file,title,w,h,c,body,css='',link='#333',radius=0){
const html=`<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>${title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
body{margin:0}
a{color:${link};text-decoration:none}a:hover{opacity:.8}
body{-webkit-font-smoothing:antialiased}strong{font-weight:600}button{font:inherit;color:inherit;letter-spacing:inherit}button:hover{filter:brightness(1.06)}
:focus-visible{outline:2px solid #2F7BEA;outline-offset:1px}
input::placeholder{color:inherit;opacity:.8}
${css}
@media (prefers-reduced-motion: reduce){*{animation:none!important;transition:none!important}}
</style>
</helmet>
${body}
</x-dc>
${c.script(w,h)}
</body>
</html>
`;
fs.writeFileSync(path.join(ROOT,file+'.dc.html'),html);board[file]={title,w,h,radius};
const m=JSON.parse(fs.existsSync('boards.json')?fs.readFileSync('boards.json'):'{}');m[file]={title,w,h,radius};fs.writeFileSync('boards.json',JSON.stringify(m,null,1));
}
module.exports={gs,mono,ic,I,CATS,APPC,app,rng,series,pts,line,area,spark,GLOSS,C,emit,ROOT};
// history data: five ranges, crosshair pinned to a stat or the pointer
function hist(c,o){const {seed,base,amp,end,max,w,h,b,fmt,fmtb}=o;const R={m1:['1 min',60],m5:['5 min',300],m15:['15 min',900],h1:['1 hour',3600],d1:['24 hours',86400]};
c.grp('rng',Object.keys(R),o.rng||'m15',o.on||{},o.off||{});c.grp('pin',['min','avg','max','now'],'now',o.pon||{},o.poff||{});
const H={};Object.keys(R).forEach((k,i)=>{const a=series(seed+i*7,60,base*(1-i*.03),amp*(1+i*.12),end).map(v=>Math.min(max*.97,v));const bb=b?series(seed+50+i*5,60,b.base,b.amp,b.end).map(v=>Math.min((b.max||max)*.97,v)):null;
const mn=Math.min(...a),mx=Math.max(...a),av=a.reduce((x,y)=>x+y)/60;let ai=0;a.forEach((v,j)=>{if(Math.abs(v-av)<Math.abs(a[ai]-av))ai=j});
const r1=x=>+x.toFixed(2);const H0=o.mirror?h/2:h;
H[k]={l:line(a,w,H0,max),f:area(a,w,H0,max),a:a.map(r1),mn:r1(mn),mx:r1(mx),av:r1(av),i:{min:a.indexOf(mn),avg:ai,max:a.indexOf(mx),now:59},sec:R[k][1]};
if(bb){const bm=b.max||max;if(o.mirror){H[k].bl=mono(bb.map((v,j)=>[j*w/59,h/2+v/bm*h/2]));H[k].bf=H[k].bl+` L${w} ${h/2} L0 ${h/2} Z`}else{H[k].bl=line(bb,w,h,bm);H[k].bf=area(bb,w,h,bm)}H[k].b=bb.map(r1)}});
c.init.hx=null;
c.extra+=`
    const H = ${JSON.stringify(H)}, hr = H[s.g_rng], fm = (x) => ${fmt}, fb = (x) => ${fmtb||fmt};
    const hi = s.hx == null ? hr.i[s.g_pin] : s.hx, ago = Math.round((59 - hi) * hr.sec / 59);
    const agoT = ago === 0 ? 'now' : ago < 60 ? ago + ' s ago' : ago < 3600 ? Math.round(ago / 60) + ' min ago' : (Math.floor(ago / 3600) + ' h ' + Math.round(ago % 3600 / 60) + ' m ago');
    v.hist = { l: hr.l, f: hr.f, bl: hr.bl || '', bf: hr.bf || '', min: fm(hr.mn), avg: fm(hr.av), max: fm(hr.mx), now: fm(hr.a[59]), x: hi * ${w} / 59, pct: (hi / 59 * 100) + '%', y: ${o.mirror?h/2:h} * (1 - Math.min(1, hr.a[hi] / ${max})), at: fm(hr.a[hi]), bt: hr.b ? fb(hr.b[hi]) : '', ago: agoT, start: hr.sec < 3600 ? '−' + hr.sec / 60 + ' min' : '−' + hr.sec / 3600 + ' h',
      move: (e) => { const r = e.currentTarget.getBoundingClientRect(); this.setState({ hx: Math.max(0, Math.min(59, Math.round((e.clientX - r.left) / r.width * 59))) }); }, leave: () => this.setState({ hx: null }) };`;
return Object.entries(R).map(([k,x])=>[k,x[0]])}
module.exports.hist=hist;

// ---- settings data shared by the three directions
const WID={cpu:[['text','CPU %','Total CPU use.'],['ring','Load ring','Apps and macOS as two arcs.'],['bar','Cluster bars','Efficiency and performance cores.'],['cells','Core columns','One column for every core.'],['graph','Usage history','CPU use over time.']],
memory:[['text','Used %','Share of memory in use.'],['ring','Pressure ring','Share of memory in use.'],['bar','Allocation','App, wired and compressed.'],['cells','Memory cells','A grid that fills up.'],['graph','Used % history','Memory use over time.']],
gpu:[['text','GPU %','Total GPU use.'],['ring','Load ring','GPU use as a ring.'],['bar','Load bar','GPU use as a bar.'],['graph','Load history','GPU use over time.']],
thermal:[['text','Temperature','The sensor you choose.'],['glyph','Thermometer','Thermometer and number.'],['graph','Peak history','Hottest sensor over time.']],
fan:[['text','Fan RPM','Fastest fan.'],['glyph','Fan symbol','Fan symbol and speed.'],['bar','Fan bars','How hard each fan works.'],['graph','RPM history','Fan speed over time.']],
network:[['dual','Up and down','Upload and download speed.'],['graph','Two-way history','Download above, upload below.'],['glyph','Activity arrows','Arrows light up with traffic.']],
disk:[['dual','Read and write','Read and write speed.'],['graph','Activity history','Reads above, writes below.'],['glyph','Activity lights','Light up with activity.'],['ring','Storage ring','Used space on your disk.'],['text','Free space','Free space on your disk.']],
power:[['glyph','Battery','Charge inside the battery.'],['text','Charge and time','Charge and time left.'],['graph','Power history','Power use over time.']]};
const VAL={cpu:['34%',34],memory:['65%',65],gpu:['22%',22],thermal:['58°',45],fan:['2,490',25],network:['12.4',50],disk:['334 GB',62],power:['78%',78]};
const SEEDS={cpu:11,memory:23,gpu:31,thermal:41,fan:51,network:61,disk:71,power:81};
function wid(cat,st,{fg='#fff',ac='#fff',ft='inherit'}={}){const [t,p]=VAL[cat];const T=(x,s=13)=>`<span style="font-size: ${s}px; line-height: 1; font-weight: 600; font-variant-numeric: tabular-nums; white-space: nowrap; color: ${fg}">${x}</span>`;
const wrap=x=>`<span style="display: inline-flex; align-items: center; gap: 4px; height: 22px; color: ${fg}">${x}</span>`;const svg=(w,h,x)=>`<svg aria-hidden="true" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="display: block; flex: none">${x}</svg>`;
if(st==='text')return wrap(T(cat==='power'?'78%  4:58':t));
if(st==='ring'){const a=2*Math.PI*7;return wrap(svg(18,18,`<circle cx="9" cy="9" r="7" fill="none" stroke="${fg}" stroke-opacity=".28" stroke-width="3"/><circle cx="9" cy="9" r="7" fill="none" stroke="${ac}" stroke-width="3" stroke-dasharray="${(a*p/100).toFixed(1)} ${a.toFixed(1)}" transform="rotate(-90 9 9)"/>`))}
if(st==='bar'){const b=cat==='cpu'?[52,16]:cat==='fan'?[21,25]:[p];if(cat==='memory')return wrap(`<span style="display: flex; width: 34px; height: 9px; border-radius: 3px; overflow: hidden; background: rgba(127,127,127,.35); gap: 1px"><span style="width: 44%; background: ${ac}"></span><span style="width: 11%; background: ${ac}; opacity: .7"></span><span style="width: 10%; background: ${ac}; opacity: .45"></span></span>`);return wrap(b.map(v=>`<span style="width: 6px; height: 17px; border-radius: 2px; background: rgba(127,127,127,.35); display: flex; align-items: flex-end; overflow: hidden"><span style="width: 6px; height: ${Math.max(v,14)}%; background: ${ac}"></span></span>`).join(''))}
if(st==='cells'){if(cat==='cpu')return wrap(`<span style="display: flex; align-items: flex-end; gap: 1px; height: 16px">${[61,58,52,49,47,45,38,24,14,10,7,3].map(v=>`<span style="width: 2.500px; height: ${Math.max(2,v/70*16).toFixed(0)}px; background: ${ac}"></span>`).join('')}</span>`);return wrap(`<span style="display: grid; grid-template-columns: repeat(6, 4px); gap: 1px">${Array.from({length:18},(_,i)=>`<span style="height: 4px; border-radius: 1px; background: ${i<12?ac:'rgba(127,127,127,.4)'}"></span>`).join('')}</span>`)}
if(st==='graph'){const two=cat==='network'||cat==='disk';const a=series(SEEDS[cat],22,p,34,p).map(x=>Math.min(96,x));return wrap(svg(40,18,two?`<path d="${area(a,40,10,100)}" fill="${ac}"/><path d="M0 11${series(5,22,30,30).map((v,i)=>`L${(i*40/21).toFixed(1)} ${(11+v/100*7).toFixed(1)}`).join('')}L40 11Z" fill="${ac}" opacity=".55"/>`:`<path d="${area(a,40,17,100,1)}" fill="${ac}" opacity=".35"/><path d="${line(a,40,17,100,1)}" fill="none" stroke="${ac}" stroke-width="1.400"/>`))}
if(st==='dual'){const [u,d]=cat==='network'?['↑ 1.8 MB/s','↓ 12.4 MB/s']:['R 84 MB/s','W 22 MB/s'];return `<span style="display: inline-flex; flex-direction: column; justify-content: center; gap: 1px; height: 22px; color: ${fg}">${T(u,10)}${T(d,10)}</span>`}
if(cat==='thermal')return wrap(ic('thermal',15,1.900)+T('58°'));if(cat==='fan')return wrap(ic('fan',16,1.700)+T('2,490'));if(cat==='network')return wrap(`<span style="display: flex; color: ${ac}">${ic('up',13,2.600,'opacity: .5; margin-right: -3px')}${ic('dn',13,2.600)}</span>`);
if(cat==='disk')return wrap(`<span style="display: flex; gap: 3px"><span style="width: 8px; height: 8px; border-radius: 4px; background: ${ac}"></span><span style="width: 8px; height: 8px; border-radius: 4px; background: ${ac}; opacity: .4"></span></span>`);
return wrap(`<span style="position: relative; width: 26px; height: 13px; border-radius: 4px; border: 1.500px solid ${fg}; box-sizing: border-box; padding: 1.500px; display: block"><span style="display: block; width: 78%; height: 100%; border-radius: 1.500px; background: ${ac}"></span><span style="position: absolute; right: -4px; top: 3px; width: 2px; height: 4px; border-radius: 1px; background: ${fg}"></span></span>`)}
const ON=['cpu_graph','memory_cells','thermal_text','network_dual','power_glyph'];
const ALERT=[['cpu','High CPU usage','cpu',90,50,100,'%','34% now',34,'above',true,'30 seconds'],['memory','Memory pressure','memory',85,50,100,'%','65% now',65,'above',true,'30 seconds'],['temp','High temperature','thermal',90,60,105,'°','58° now',58,'above',true,'15 seconds'],['disk','Low disk space','disk',90,70,98,'%','91% used now',91,'above',true,''],['low','Low battery','power',20,5,50,'%','78% now',78,'below',true,''],['full','Battery fully charged','power',100,100,100,'%','78% now',78,'full',false,'']];
const LAST=['Any length','5 seconds','10 seconds','15 seconds','30 seconds','1 minute'],REPEAT=['30 seconds','1 minute','5 minutes','15 minutes','30 minutes','1 hour'],RANGES=['Minute','5 minutes','15 minutes','Hour','24 hours'],REFRESH=['0.5 seconds','1 second','2 seconds','5 seconds','10 seconds','30 seconds','60 seconds'];
const SENSORS=['Hottest sensor','CPU','GPU','Memory','Storage','Battery'],VOLS=['Startup disk','Samsung T7'],IFACES=['Automatic','en0 (Wi-Fi)','en5 (Thunderbolt)','utun3 (VPN)'],RECENT=[['disk','Low disk space','Samsung T7 is more than 90% full','Still going on','14:07'],['cpu','High CPU usage','CPU above 90%','Lasted 5 min','13:58'],['temp','High temperature','CPU above 90°','Lasted 4 min','Yesterday'],['low','Low battery','Battery at 20% or less','Lasted 38 min','Yesterday']];
const PRIV=['Readings stay in memory while iStats runs. They are never saved or sent anywhere. Only your settings are saved.','iStats goes online for two things: asking GitHub for updates, and opening an empty connection to 1.1.1.1 or 8.8.8.8 to check that you are online.'];
Object.assign(module.exports,{WID,VAL,wid,ON,ALERT,LAST,REPEAT,RANGES,REFRESH,SENSORS,VOLS,IFACES,RECENT,PRIV});
// form controls: th = {ac, ink, sub, line, field, fieldInk, trk, r, font}
module.exports.atoms=(c,th)=>({
sw(id,def,label,col){c.tog(id,def,{bg:col||th.ac,x:'16px'},{bg:th.trk,x:'0px'});return `<button role="switch" aria-checked="{{t.${id}.on}}" aria-label="${label}" onClick="{{t.${id}.flip}}" style="width: 40px; height: 24px; padding: 2px; border: 0; border-radius: 12px; background: {{t.${id}.bg}}; flex: none; cursor: pointer; display: block"><span style="display: block; width: 20px; height: 20px; border-radius: 10px; background: #fff; box-shadow: 0 1px 3px rgba(0,0,0,.35); transform: translateX({{t.${id}.x}})"></span></button>`},
sel(label,opts,def,x=''){return `<span style="position: relative; display: inline-flex; align-items: center; ${x}"><select aria-label="${label}" style="width: 100%; height: 30px; padding: 0 28px 0 10px; border: 1px solid ${th.line}; border-radius: ${th.r}px; background: ${th.field}; color: ${th.fieldInk}; font-family: ${th.font}; font-size: 13px; font-weight: 550; appearance: none; -webkit-appearance: none; cursor: pointer">${[...new Set([def,...opts])].sort((a,b)=>opts.indexOf(a)-opts.indexOf(b)).map(o=>`<option${o===def?' selected="{{ true }}"':''}>${o}</option>`).join('')}</select><span aria-hidden="true" style="position: absolute; right: 9px; pointer-events: none; color: ${th.fieldInk}">${ic('down',12,2.200)}</span></span>`},
seg(id,opts,def,h=30){c.grp(id,opts.map((_,i)=>'o'+i),'o'+def,{bg:th.segOn,fg:th.segInk},{bg:'transparent',fg:th.ink});return `<span role="group" style="display: inline-flex; gap: 2px; padding: 2px; border-radius: ${th.r}px; background: ${th.trk2}">${opts.map((o,i)=>`<button onClick="{{${id}.o${i}.go}}" aria-pressed="{{${id}.o${i}.on}}" style="height: ${h-4}px; padding: 0 12px; border: 0; border-radius: ${th.r-2}px; background: {{${id}.o${i}.bg}}; color: {{${id}.o${i}.fg}}; font-size: 13px; font-weight: 600; cursor: pointer; white-space: nowrap">${o}</button>`).join('')}</span>`},
sld(id,min,max,def,unit,label,col,w='100%'){c.range(id,def,`x + '${unit}'`);return `<input type="range" min="${min}" max="${max}" value="{{r.${id}.v}}" onChange="{{r.${id}.set}}" aria-label="${label}" style="width: ${w}; accent-color: ${col||th.ac}; margin: 0; height: 24px">`},
btn(t,x=''){return `<button style="height: 30px; padding: 0 13px; border: 1px solid ${th.line}; border-radius: ${th.r}px; background: ${th.field}; color: ${th.fieldInk}; font-size: 13px; font-weight: 600; cursor: pointer; white-space: nowrap; ${x}">${t}</button>`}
});
