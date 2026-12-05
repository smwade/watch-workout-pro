export function el(tag,attrs={},...children){
 const e=document.createElement(tag);for(const [k,v] of Object.entries(attrs)){if(v==null)continue;if(k==='class')e.className=v;else if(k.startsWith('on'))e.addEventListener(k.slice(2),v);else if(k==='disabled')e.disabled=v;else e.setAttribute(k,v)}e.append(...children.flat().filter(x=>x!=null));return e
}
export const btn=(t,f,c)=>el('button',{type:'button',class:c,onclick:f},t), row=(...x)=>el('div',{class:'row'},...x), actions=(...x)=>el('div',{class:'actions'},...x), title=x=>el('h2',{},x), help=x=>el('p',{},x);
export const id=()=>crypto.randomUUID().toUpperCase(),copy=x=>structuredClone(x), human=s=>String(s||'').replace(/([a-z])([A-Z])/g,'$1 $2').replace(/^./,c=>c.toUpperCase());
export function field(label,obj,key,options={},changed=()=>{}){let n;const {choices,num,long,max,min,placeholder}=options;
 if(choices){n=el('select');for(const opt of choices){let [v,t]=Array.isArray(opt)?opt:[opt,human(opt)];n.add(new Option(t,v))}n.value=obj[key]??''}
 else{n=el(long?'textarea':'input',long?{}:{type:num?'number':'text'});n.value=obj[key]??'';if(num){n.step=options.step||'any';if(min!=null)n.min=min;if(max!=null)n.max=max}else if(max)n.maxLength=max;if(placeholder)n.placeholder=placeholder}
 n.setAttribute('aria-label',label); n.addEventListener(choices?'change':'input',()=>{if(n.value==='')delete obj[key];else obj[key]=num?Number(n.value):n.value;changed(n.value)});return el('label',{},label,n)}
export function tools(list,i,draw,{duplicate,del=true}={}){const op=(t,f)=>btn(t,()=>{f();draw()});return el('div',{class:'tools'},i>0?op('Move up',()=>list.splice(i-1,0,list.splice(i,1)[0])):null,i<list.length-1?op('Move down',()=>list.splice(i+1,0,list.splice(i,1)[0])):null,duplicate?op('Duplicate',()=>list.splice(i+1,0,duplicate(list[i]))):null,del?op('Remove',()=>list.splice(i,1)):null)}
export const sports='swimming running cycling strength functionalStrength hiit core mixedCardio walking hiking rowing elliptical stairClimbing jumpRope yoga pilates boxing kickboxing dance flexibility cooldown other'.split(' ');
export const kinds=[['custom','Custom intervals'],['singleGoal','Single goal'],['pacer','Pacer'],['swimBikeRun','Multisport']];
export const days=['Any day','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
export const step=()=>({id:id(),name:'',role:'work',goal:'time',value:60}),block=()=>({id:id(),repeats:1,steps:[step()]});
export const newWorkout=()=>({id:id(),kind:'custom',name:'',sport:'running',unit:'meters',location:'outdoor',indoor:false,poolLength:25,blocks:[block()]});
export function formatGoal(s,u){return s.goal==='open'?'Open':s.goal==='time'?duration(s.value):s.goal==='energy'?s.value+' kcal':s.value+' '+u+(s.goal==='sendOff'?' every '+duration(s.seconds):'')}
export function duration(s){return Number(s)%60===0?s/60+' min':Math.floor(s/60)+':'+String(Math.round(s%60)).padStart(2,'0')}
export const describe=w=>w.kind==='pacer'?w.pacerDistance+' '+w.unit+' in '+duration(w.pacerTime):w.kind==='singleGoal'?formatGoal(w.goal,w.unit):w.kind==='swimBikeRun'?w.activities.map(a=>human(a.sport)).join(' → '):(w.blocks||[]).map(b=>(b.repeats||1)+' × '+b.steps.map(s=>formatGoal(s,w.unit)).join(' / ')).join(' · ');
