class DCLogic{constructor(p){this.props=p||{};this.state={}}setState(o){Object.assign(this.state,typeof o==='function'?o(this.state):o);this.__r()}forceUpdate(){this.__r()}}
window.__miss=[];
document.addEventListener('DOMContentLoaded',()=>{const x=document.querySelector('x-dc');const h=x.querySelector('helmet');[...h.children].forEach(n=>document.head.appendChild(n));h.remove();
const tpl=x.cloneNode(true);const src=document.querySelector('script[data-dc-script]').textContent;const K=(0,eval)('('+src.trim()+')');const inst=new K({});
const look=(p,sc)=>{p=p.trim();if(p==='true')return true;if(p==='false')return false;let v=sc;for(const k of p.split('.')){if(v==null){break}v=v[k]}if(v===undefined)window.__miss.push(p);return v};
const walk=(n,sc,out)=>{if(n.nodeType===3){out.appendChild(document.createTextNode(n.data.replace(/\{\{([^}]+)\}\}/g,(_,p)=>look(p,sc)??'')));return}if(n.nodeType!==1)return;
const t=n.localName;if(t==='sc-if'){const m=n.getAttribute('value').match(/\{\{(.+)\}\}/);if(look(m[1],sc))n.childNodes.forEach(c=>walk(c,sc,out));return}
if(t==='sc-for'){const l=look(n.getAttribute('list').match(/\{\{(.+)\}\}/)[1],sc)||[];const as=n.getAttribute('as');l.forEach((it,i)=>n.childNodes.forEach(c=>walk(c,{...sc,[as]:it,$index:i},out)));return}
const e=n.cloneNode(false);for(const a of [...n.attributes]){const w=a.value.match(/^\{\{([^}]+)\}\}$/);if(/^on[a-z]/.test(a.name)&&w){e.removeAttribute(a.name);const f=look(w[1],sc);const ev=a.name.slice(2).toLowerCase();if(f)e.addEventListener(ev==='change'?'input':ev,f)}else if(/^(checked|selected|disabled)$/.test(a.name)&&w){if(!look(w[1],sc))e.removeAttribute(a.name)}else if(a.value.includes('{{')){const val=a.value.replace(/\{\{([^}]+)\}\}/g,(_,p)=>look(p,sc)??'');e.setAttribute(a.name,val)}}
n.childNodes.forEach(c=>walk(c,sc,e));out.appendChild(e)};
inst.__r=()=>{window.__miss=[];const f=document.createDocumentFragment();const v=inst.renderVals();tpl.childNodes.forEach(n=>walk(n,v,f));x.replaceChildren(f);if(window.__miss.length)console.error('MISSING',document.title,[...new Set(window.__miss)].join(','))};inst.__r();window.__inst=inst;});
