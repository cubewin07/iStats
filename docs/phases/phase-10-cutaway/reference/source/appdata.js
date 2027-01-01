// one set of apps, shown differently in every panel
const {series,line}=require('./lib');
const G={hammer:'M13.500 4.500l6 6-2.500 2.500-1.800-1.800L7 19.500 4.500 17l8.300-8.300L11 7z',win:'M4 6h16v12H4zM4 10h16M7 8h.01',compass:'M12 4a8 8 0 1 0 0 16a8 8 0 0 0 0-16M15.500 8.500l-2.200 4.800-4.800 2.200 2.200-4.800z',bubble:'M5 5.500h14v9.500h-8l-4 4v-4H5z',search:'M10.500 5a5.500 5.500 0 1 0 0 11a5.500 5.500 0 0 0 0-11M15 15l4.500 4.500',pen:'M5 19l1.500-5L16 4.500l3.500 3.500L10 17.500zM14 6.500l3.500 3.500',note:'M9 17.500V6l9-2v11M9 17.500a2.200 2.200 0 1 1-2.200-2.200H9M18 15a2.200 2.200 0 1 1-2.200-2.200H18',photo:'M12 8.500a3.500 3.500 0 1 0 0 7a3.500 3.500 0 0 0 0-7M12 4v1.800M12 18.200V20M4 12h1.800M18.200 12H20M6.500 6.500l1.200 1.200M16.300 16.300l1.200 1.200M17.500 6.500l-1.200 1.200M7.700 16.300l-1.200 1.200'};
const ICO={macOS:['#56626E','#8895A1','M6 6h12v9H6zM4 18h16'],rest:['#56626E','#8895A1','M5 5h5v5H5zM14 5h5v5h-5zM5 14h5v5H5zM14 14h5v5h-5z'],Xcode:['#1E6FE0','#5AA5F7',G.hammer],WindowServer:['#56626E','#8895A1',G.win],Safari:['#1788C9','#54BCEB',G.compass],Slack:['#6B2F8E','#A25BC4',G.bubble],Spotlight:['#4A5560','#76838F',G.search],Figma:['#D2432C','#F47B5A',G.pen],Music:['#D3264B','#F56A85',G.note],Photos:['#B87418','#E9A948',G.photo]};
// name, subtitle, cpu %, memory GB, gpu %, disk read, disk write, watts, [parts], sentence, can quit
const A=[
['Xcode','14 processes, open for 3 h 12 m',182,6.2,0,52,9,4.1,[['swift-frontend, 9 of them','148%'],['Xcode','22%'],['SourceKitService','12%']],'Busier than usual for the last 8 minutes.',1],
['WindowServer','Part of macOS, running for 6 days',46,.9,7,0,0,.2,[['WindowServer','46%']],'Draws everything on your two screens.',0],
['Safari','23 processes, open for 2 days',38,3.1,3,1.2,.4,1.2,[['Web pages, 19 of them','27%'],['Safari','7%'],['Networking','4%']],'Memory is up 0.8 GB in the last hour.',1],
['Slack','6 processes, open for 2 days',21,1.3,0,.2,.1,.62,[['Slack Helper, 5 of them','17%'],['Slack','4%']],'About the same as the last hour.',1],
['Spotlight','Part of macOS, running for 6 days',12,.3,0,16,2,.05,[['mds_stores','9%'],['mdworker, 4 of them','3%']],'Indexing files. This passes by itself.',0],
['Figma','8 processes, open for 5 h 40 m',9,2.4,12,0,0,.08,[['Figma Helper, 6 of them','7%'],['Figma','2%']],'Uses the graphics chip more than any other app.',1],
['Photos','3 processes, open for 26 m',6,.6,0,8,1.1,.02,[['photoanalysisd','4%'],['Photos','2%']],'Reading its library from the disk.',1],
['Music','2 processes, open for 1 h 5 m',4,.5,0,0,0,.03,[['Music','4%']],'Keeps your Mac awake while it plays.',1]];
const K=['cpu','mem','gpu','disk','watt'];
const val=a=>({cpu:a[2],mem:a[3],gpu:a[4],disk:a[5]+a[6],watt:a[7]});
const LOUD=[[964,6.4,0,58,21,31.200],[52,.9,7,0,0,.3],[21,3.1,3,1.2,.4,.7],[14,1.3,0,.2,.1,.4],[6,.3,0,2,1,.03],[7,2.4,9,0,0,.07],[3,.6,0,0,0,.01],[4,.5,0,0,0,.03]];
function data(loud){return A.map((a,i)=>{const b=loud?[a[0],a[1],...LOUD[i],...a.slice(8)]:a,v=val(b);const amp={cpu:.5,mem:.06,gpu:.6,disk:.9,watt:.5};
const sp=K.map((k,j)=>{const m=v[k];if(m===0)return 'M0 19H150';const s=series(700+i*11+j*3,28,m*.85,m*amp[k],m);return line(s,150,18,Math.max(...s)*1.150,2)});
return {n:b[0],sub:b[1],v,sp,parts:loud&&i===0?[['swift-frontend, 12 of them','921%'],['Xcode','28%'],['SourceKitService','15%']]:b[8],say:b[9],q:!!b[10],c1:ICO[b[0]][0],c2:ICO[b[0]][1],g:ICO[b[0]][2]}})}
const icon=(n,s=20)=>{const [a,b,g]=ICO[n];return `<span aria-hidden="true" style="width: ${s}px; height: ${s}px; border-radius: ${(s*.24).toFixed(1)}px; background: linear-gradient(180deg, ${b}, ${a}); display: inline-flex; align-items: center; justify-content: center; flex: none"><svg width="${Math.round(s*.72)}" height="${Math.round(s*.72)}" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="display: block"><path d="${g}"/></svg></span>`};
module.exports={A,ICO,data,icon,K,val,LOUD};
