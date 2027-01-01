"""Checks every board, or those named: python3 check.py [A-CPU,A-CPU-Dark]
Contrast, small and cut-off text on the real pixels, on every tab of the panel, then every button clicked. `python3 check.py paused [names]` does the same after a click on pause. `python3 check.py shot out.png A-CPU,A-Disk [scale]` takes a picture, `python3 check.py export [names]` one of each board at 2x into ../boards/, as JPEG. Both with fans and power dots standing still.
Needs Google Chrome, numpy and Pillow. Accepted findings: text dimmed behind the app card, and the 10 px speeds in the sample menu bar."""
import subprocess,json,re,sys,os,html,shutil,signal,tempfile,threading
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image
import serve
CH='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';TMP=tempfile.mkdtemp()
META=json.load(open(serve.HERE+'/boards.json'))
def size(b): return (1000,740) if 'Settings' in b else (420,788)
MEASURE='''<script>const measure=()=>{const o=[];const w=document.createTreeWalker(document.body,4);while(w.nextNode()){const n=w.currentNode;if(!n.data.trim()||/SCRIPT|STYLE|OPTION|TITLE/i.test(n.parentElement.tagName))continue;const e=n.parentElement;const r=document.createRange();r.selectNodeContents(n);for(const b of r.getClientRects()){if(b.width<2||b.right>innerWidth+1||b.left<-1||b.bottom>innerHeight||b.top<0){continue}const c=getComputedStyle(e);let op=1;for(let q=e;q&&q.nodeType===1;q=q.parentElement)op*=+getComputedStyle(q).opacity;if(op<.5||c.visibility==='hidden')continue;const m=document.elementFromPoint(b.left+b.width/2,b.top+b.height/2);let sc=false;for(let q=e;q;q=q.parentElement){const k=q.getBoundingClientRect(),cs=getComputedStyle(q);if(/hidden|auto|scroll/.test(cs.overflowY)&&(b.top<k.top-1||b.bottom>k.bottom+1)){sc=true}}if(sc){continue}o.push([n.data.trim().slice(0,40),b.left,b.top,b.width,b.height,e.namespaceURI.includes('svg')?c.fill:c.color,parseFloat(c.fontSize),+c.fontWeight])}}
const ov=[...document.querySelectorAll('span,button,strong,p,div')].filter(e=>e.children.length===0&&e.scrollWidth>e.clientWidth+1&&e.clientWidth>0&&getComputedStyle(e).overflowX==='hidden').map(e=>e.textContent.slice(0,40));
return {o,ov}};
addEventListener('load',()=>setTimeout(async()=>{const T=tabs(),s=Math.max(0,T.findIndex(b=>b.getAttribute('aria-pressed')==='true')),out=[['-1.-1.0',T[s]?.textContent.trim()||'',measure()]];
for(let i=0;i<T.length;i++)if(i!==s){tabs()[i].click();await new Promise(f=>setTimeout(f,250));out.push([i+'.-1.0',tabs()[i].textContent.trim(),measure()])}
for(const [v,name] of extra()){setState(v);await new Promise(f=>setTimeout(f,250));out.push([v,name,measure()])}
const p=document.createElement('pre');p.id='OUT';p.textContent=JSON.stringify(out);document.body.appendChild(p)},300))</script>'''
# A state is tab.range.gap, each -1 or 0 when left as drawn. The gap is the 50 px an alert strip takes: it moves the tabs, Apps and History onto brighter light.
# The picture shrinks on the other tabs, so the text sits on another part of the light: /r/ lists the text of every tab, /n/<state>/ is the picture of one, without text.
TABS='''<script>const tabs=()=>[...document.querySelectorAll('nav[aria-label=Pages] button')]
const ranges=()=>[...document.querySelectorAll('button')].filter(b=>/^(1 min|5 min|15 min|1 hour|24 hours)$/.test(b.textContent.trim())&&b.hasAttribute('aria-pressed'));
const setState=v=>{const [i,r,g]=v.split('.').map(Number);if(i>=0)tabs()[i].click();if(r>=0)ranges()[r].click();const n=document.querySelector('nav[aria-label=Pages]');if(n)n.style.marginTop=g?'58px':'8px'};
const extra=()=>tabs().flatMap((b,i)=>{const n=b.textContent.trim();return n==='Apps'?[[i+'.-1.1',n+', gap']]:n==='History'?[0,1].flatMap(g=>['1 min','5 min','15 min','1 hour','24 hours'].map((r,k)=>[i+'.'+k+'.'+g,n+', '+r+(g?', gap':'')])):[]})</script><style>*{transition:none!important}</style>'''
OPEN='''<script>addEventListener('load',()=>setTimeout(()=>setState(location.pathname.split('/')[2]),100))</script>'''
CLICK='''<script>window.E=[];addEventListener('error',e=>E.push(String(e.message)));const ce=console.error;console.error=(...a)=>{E.push(a.join(' '));ce(...a)};addEventListener('load',()=>setTimeout(()=>{let n=0;const N=document.querySelectorAll('button').length;const seen=new Set();for(let i=0;i<400;i++){const b=[...document.querySelectorAll('button')].find(q=>{const k=(q.getAttribute('aria-label')||'')+q.textContent.trim()+q.getAttribute('title');return !seen.has(k)});if(!b)break;seen.add((b.getAttribute('aria-label')||'')+b.textContent.trim()+b.getAttribute('title'));try{b.click();n++}catch(e){E.push('click '+e)};if(/NaN|undefined|\\{\\{/.test(document.querySelector('x-dc').innerHTML.replaceAll('selected="{{ true }}"','').replace(/data:image\\/png;base64,[A-Za-z0-9+\\/=]+/g,''))){E.push('bad value after '+[...seen].pop());break}}
const p=document.createElement('pre');p.id='OUT';p.textContent=n+'|'+[...new Set(E)].join(' ; ');document.body.appendChild(p)},200))</script>'''
HIDE='<style>*{color:transparent!important;animation:none!important}svg text{fill:transparent!important}input::placeholder{color:transparent!important}</style>'
PAUSE='''<script>addEventListener('load',()=>setTimeout(()=>{if(![...document.querySelectorAll('button')].some(b=>b.textContent==='Resume'))document.querySelector('[aria-label="Pause monitoring"]')?.click()},50))</script>'''
PAUSED=sys.argv[1:2]==['paused']
if PAUSED: sys.argv.pop(1);TABS=TABS.replace('[0,1].flatMap','[0].flatMap').replace("n==='Apps'?","n==='-'?")+PAUSE  # the bar is the gap
serve.INJECT.update(r=lambda b:b+TABS+MEASURE,n=lambda b:b+TABS+OPEN+HIDE,c=lambda b:CLICK+b)
SRV=serve.server(0);PORT=SRV.server_port  # a free port, so that several checks can run side by side
threading.Thread(target=SRV.serve_forever,daemon=True).start()
def lum(a):
    a=a/255.;a=np.where(a<=.03928,a/12.92,((a+.055)/1.055)**2.4);return a@np.array([.2126,.7152,.0722])
def chrome(profile,args,limit=60):
    """Chrome's output. It sometimes gives nothing or hangs, so: a new profile, a time limit, and the whole process group stopped."""
    d=f'{TMP}/{profile}';p=subprocess.Popen([CH,'--headless=new',f'--user-data-dir={d}']+args,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True,start_new_session=True)
    try: return p.communicate(timeout=limit)[0]
    except subprocess.TimeoutExpired: os.killpg(p.pid,signal.SIGKILL);p.communicate();return ''
    finally: shutil.rmtree(d,ignore_errors=True)
def output(profile,args):
    for n in range(3):
        m=re.search(r'<pre id="OUT">(.*?)</pre>',chrome(f'{profile}_{n}',args),re.S)
        if m: return html.unescape(m.group(1))
def picture(name,args,url):
    f=f'{TMP}/{name}.png'
    for n in range(3):
        chrome(f'{name}_{n}',args+[f'--screenshot={f}',url])
        if os.path.exists(f): return f
def contrast(b):
    w,h=size(b);base=['--hide-scrollbars',f'--window-size={max(w,500)},{h}','--virtual-time-budget=4000'];url=f'http://127.0.0.1:{PORT}'
    out=output('r_'+b,base[:2]+['--virtual-time-budget=9000','--dump-dom',f'{url}/r/{b}.dc.html'])
    if not out: return b,['no output'],0
    bad=[];n=0
    states=json.loads(out)[:1 if 'Detail' in b else None]  # the app card dims the tabs under it; A-CPU has the same ones
    for i,tab,J in states:
        f=picture(f'n_{b}_{i}',base,f'{url}/n/{i}/{b}.dc.html');at=f'[{tab}] ' if tab else '';n+=len(J['o'])
        if not f: bad.append(at+'no picture');continue
        bad+=[at+q for q in judge(J,np.array(Image.open(f).convert('RGB')).astype(float))];os.remove(f)
        LOW.append(min(((v-need,f'{v:.2f}, needs {need}: {b} {at}"{t}"') for v,need,t in J['low']),default=(9,'')))
    return b,bad,n
LOW=[]  # the weakest text of every state
def judge(J,im):
    bad=[];J['low']=[]
    for t,x,y,ww,hh,c,fs,fw in J['o']:
        k=[float(v) for v in re.findall(r'[\d.]+',c)]
        if len(k)<3: continue
        px=im[max(0,int(y)):int(y+hh),max(0,int(x)):int(x+ww)].reshape(-1,3)
        if not len(px): continue
        a=k[3] if len(k)>3 else 1;fg=np.array(k[:3])*a+px*(1-a);A,B=lum(fg),lum(px);r=(np.maximum(A,B)+.05)/(np.minimum(A,B)+.05);v=np.percentile(r,8)
        need=3 if fs>=24 or (fs>=18.6 and fw>=700) else 4.5
        J['low'].append((v,need,t))
        if v<need: bad.append(f'{v:.2f}<{need} {fs}px "{t}"')
        if fs<11: bad.append(f'small {fs}px "{t}"')
    return bad+['cut off: '+t for t in J['ov']]
def click(b): return b,output('c_'+b,['--window-size=1000,800','--virtual-time-budget=4000','--dump-dom',f'http://127.0.0.1:{PORT}/c/{b}.dc.html']) or 'NO OUTPUT'
serve.INJECT['e']=lambda b:b+'<style>*{animation:none!important}</style>'  # fans and power dots stand still, so every picture is the same
def shot(out,names,sc):
    def go(b):
        w,h=size(b);f=picture('s_'+b,['--hide-scrollbars',f'--force-device-scale-factor={sc}',f'--window-size={max(w,500)},{h}','--virtual-time-budget=2500'],f'http://127.0.0.1:{PORT}/e/{b}.dc.html')
        return Image.open(f).convert('RGB').crop((0,0,int(w*sc),int(h*sc)))
    with ThreadPoolExecutor(4) as ex: ims=list(ex.map(go,names))
    if len(ims)==1: return ims[0].save(out)  # exactly the board, for comparing
    g=int(12*sc);o=Image.new('RGB',(sum(i.width+g for i in ims)+g,max(i.height for i in ims)+2*g),'#7a7a7a');x=g
    for i in ims: o.paste(i,(x,g));x+=i.width+g
    o.save(out)
def export(names):
    out=os.environ.get('BOARDS') or os.path.join(serve.HERE,'..','boards');os.makedirs(out,exist_ok=True)
    def go(b):
        w,h=size(b);f=picture('e_'+b,['--hide-scrollbars','--force-device-scale-factor=2',f'--window-size={max(w,500)},{h}','--virtual-time-budget=2500'],f'http://127.0.0.1:{PORT}/e/{b}.dc.html')
        if not f: return b
        Image.open(f).convert('RGB').crop((0,0,w*2,h*2)).save(f'{out}/{b}.jpg',quality=90,subsampling=0,optimize=True,progressive=True);os.remove(f)
    with ThreadPoolExecutor(6) as ex: print('exported',len(names),'failed',[b for b in ex.map(go,names) if b])
try:
    a=sys.argv[1:]
    if a[:1]==['shot']: shot(a[1],a[2].split(','),float(a[3]) if len(a)>3 else 1.5)
    elif a[:1]==['export']: export(a[1].split(',') if len(a)>1 else sorted(META))
    else:
        B=a[0].split(',') if a else sorted(META)
        with ThreadPoolExecutor(8) as ex:
            for b,bad,n in ex.map(lambda b:contrast(b),B): print(('OK  ' if not bad else 'BAD ')+b,n,*(['\n     '+x for x in bad]),flush=True)
            print('LOWEST',*(x for _,x in sorted(LOW)[:5]),sep='\n     ')
            for b,o in ex.map(click,B): print('CLICKS',b,o[:300])
finally: shutil.rmtree(TMP,ignore_errors=True)
