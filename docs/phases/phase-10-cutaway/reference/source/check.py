"""Checks every board, or those named: python3 check.py [A-CPU,A-CPU-Dark]
Contrast, small and cut-off text on the real pixels, then every button clicked. `python3 check.py shot out.png A-CPU,A-Disk [scale]` takes a picture.
Needs Google Chrome, numpy and Pillow. Accepted findings: text dimmed behind the app card, and the 10 px speeds in the sample menu bar."""
import subprocess,json,re,sys,os,html,shutil,tempfile,threading
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image
import serve
CH='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';TMP=tempfile.mkdtemp()
META=json.load(open(serve.HERE+'/boards.json'))
def size(b): return (1000,740) if 'Settings' in b else (420,788)
MEASURE='''<script>addEventListener('load',()=>setTimeout(()=>{const o=[];const w=document.createTreeWalker(document.body,4);while(w.nextNode()){const n=w.currentNode;if(!n.data.trim()||/SCRIPT|STYLE|OPTION|TITLE/i.test(n.parentElement.tagName))continue;const e=n.parentElement;const r=document.createRange();r.selectNodeContents(n);for(const b of r.getClientRects()){if(b.width<2||b.right>innerWidth+1||b.left<-1||b.bottom>innerHeight||b.top<0){continue}const c=getComputedStyle(e);let op=1;for(let q=e;q&&q.nodeType===1;q=q.parentElement)op*=+getComputedStyle(q).opacity;if(op<.5||c.visibility==='hidden')continue;const m=document.elementFromPoint(b.left+b.width/2,b.top+b.height/2);let sc=false;for(let q=e;q;q=q.parentElement){const k=q.getBoundingClientRect(),cs=getComputedStyle(q);if(/hidden|auto|scroll/.test(cs.overflowY)&&(b.top<k.top-1||b.bottom>k.bottom+1)){sc=true}}if(sc){continue}o.push([n.data.trim().slice(0,40),b.left,b.top,b.width,b.height,e.namespaceURI.includes('svg')?c.fill:c.color,parseFloat(c.fontSize),+c.fontWeight])}}
const ov=[...document.querySelectorAll('span,button,strong,p,div')].filter(e=>e.children.length===0&&e.scrollWidth>e.clientWidth+1&&e.clientWidth>0&&getComputedStyle(e).overflowX==='hidden').map(e=>e.textContent.slice(0,40));
const p=document.createElement('pre');p.id='OUT';p.textContent=JSON.stringify({o,ov});document.body.appendChild(p)},300))</script>'''
CLICK='''<script>window.E=[];addEventListener('error',e=>E.push(String(e.message)));const ce=console.error;console.error=(...a)=>{E.push(a.join(' '));ce(...a)};addEventListener('load',()=>setTimeout(()=>{let n=0;const N=document.querySelectorAll('button').length;const seen=new Set();for(let i=0;i<400;i++){const b=[...document.querySelectorAll('button')].find(q=>{const k=(q.getAttribute('aria-label')||'')+q.textContent.trim()+q.getAttribute('title');return !seen.has(k)});if(!b)break;seen.add((b.getAttribute('aria-label')||'')+b.textContent.trim()+b.getAttribute('title'));try{b.click();n++}catch(e){E.push('click '+e)};if(/NaN|undefined|\\{\\{/.test(document.querySelector('x-dc').innerHTML.replaceAll('selected="{{ true }}"','').replace(/data:image\\/png;base64,[A-Za-z0-9+\\/=]+/g,''))){E.push('bad value after '+[...seen].pop());break}}
const p=document.createElement('pre');p.id='OUT';p.textContent=n+'|'+[...new Set(E)].join(' ; ');document.body.appendChild(p)},200))</script>'''
HIDE='<style>*{color:transparent!important;animation:none!important}svg text{fill:transparent!important}input::placeholder{color:transparent!important}</style>'
serve.INJECT.update(r=lambda b:b+MEASURE,n=lambda b:b+HIDE,c=lambda b:CLICK+b)
SRV=serve.server(0);PORT=SRV.server_port  # a free port, so that several checks can run side by side
threading.Thread(target=SRV.serve_forever,daemon=True).start()
def lum(a):
    a=a/255.;a=np.where(a<=.03928,a/12.92,((a+.055)/1.055)**2.4);return a@np.array([.2126,.7152,.0722])
def contrast(b,again=True):
    w,h=size(b);d=f'{TMP}/cc_{b}'
    base=[CH,'--headless=new','--hide-scrollbars',f'--window-size={max(w,500)},{h}','--virtual-time-budget=3000']
    dom=subprocess.run(base+[f'--user-data-dir={d}a','--dump-dom',f'http://127.0.0.1:{PORT}/r/{b}.dc.html'],capture_output=True,text=True).stdout
    subprocess.run(base+[f'--user-data-dir={d}b',f'--screenshot={d}.png',f'http://127.0.0.1:{PORT}/n/{b}.dc.html'],capture_output=True)
    m=re.search(r'<pre id="OUT">(.*?)</pre>',dom,re.S)
    if not m: return contrast(b,False) if again else (b,['no output'],0)  # Chrome sometimes gives nothing
    J=json.loads(html.unescape(m.group(1)));im=np.array(Image.open(d+'.png').convert('RGB')).astype(float);bad=[]
    for t,x,y,ww,hh,c,fs,fw in J['o']:
        k=[float(v) for v in re.findall(r'[\d.]+',c)]
        if len(k)<3: continue
        px=im[max(0,int(y)):int(y+hh),max(0,int(x)):int(x+ww)].reshape(-1,3)
        if not len(px): continue
        a=k[3] if len(k)>3 else 1;fg=np.array(k[:3])*a+px*(1-a);A,B=lum(fg),lum(px);r=(np.maximum(A,B)+.05)/(np.minimum(A,B)+.05);v=np.percentile(r,8)
        need=3 if fs>=24 or (fs>=18.6 and fw>=700) else 4.5
        if v<need: bad.append(f'{v:.2f}<{need} {fs}px "{t}"')
        if fs<11: bad.append(f'small {fs}px "{t}"')
    for t in J['ov']: bad.append('cut off: '+t)
    for q in ('a','b'): shutil.rmtree(d+q,ignore_errors=True)
    os.remove(d+'.png');return b,bad,len(J['o'])
def click(b):
    d=f'{TMP}/tb_{b}';o=subprocess.run([CH,'--headless=new','--window-size=1000,800','--virtual-time-budget=4000',f'--user-data-dir={d}','--dump-dom',f'http://127.0.0.1:{PORT}/c/{b}.dc.html'],capture_output=True,text=True).stdout
    m=re.search(r'<pre id="OUT">(.*?)</pre>',o,re.S);return b,html.unescape(m.group(1)) if m else 'NO OUTPUT'
def shot(out,names,sc):
    def go(b):
        w,h=size(b);subprocess.run([CH,'--headless=new',f'--user-data-dir={TMP}/s_{b}','--hide-scrollbars',f'--force-device-scale-factor={sc}',f'--window-size={max(w,500)},{h}','--virtual-time-budget=2500',f'--screenshot={TMP}/{b}.png',f'http://127.0.0.1:{PORT}/{b}.dc.html'],capture_output=True)
        return Image.open(f'{TMP}/{b}.png').convert('RGB').crop((0,0,int(w*sc),int(h*sc)))
    with ThreadPoolExecutor(4) as ex: ims=list(ex.map(go,names))
    g=int(12*sc);o=Image.new('RGB',(sum(i.width+g for i in ims)+g,max(i.height for i in ims)+2*g),'#7a7a7a');x=g
    for i in ims: o.paste(i,(x,g));x+=i.width+g
    o.save(out)
try:
    a=sys.argv[1:]
    if a[:1]==['shot']: shot(a[1],a[2].split(','),float(a[3]) if len(a)>3 else 1.5)
    else:
        B=a[0].split(',') if a else sorted(META)
        with ThreadPoolExecutor(6) as ex:
            for b,bad,n in ex.map(lambda b:contrast(b),B): print(('OK  ' if not bad else 'BAD ')+b,n,*(['\n     '+x for x in bad]))
            for b,o in ex.map(click,B): print('CLICKS',b,o[:300])
finally: shutil.rmtree(TMP,ignore_errors=True)
