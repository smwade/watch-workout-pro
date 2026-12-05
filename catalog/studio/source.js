import {newWorkout,step,id} from './ui.js';
export async function sourceText(f,progress){
 if(f.size>20000000)throw Error('Choose a file smaller than 20 MB.');
 const vendor='/studio/vendor/';
 if(f.type.startsWith('image/')||/\.(png|jpg|jpeg|webp|bmp)$/i.test(f.name)){
 progress('Reading the photo on this device…');const {default:T}=await import(vendor+'tesseract.esm.min.js');
 const worker=await T.createWorker('eng',1,{workerPath:vendor+'worker.min.js',corePath:vendor+'tesseract-core-lstm.wasm.js',langPath:vendor,workerBlobURL:false});try{return (await worker.recognize(f)).data.text}finally{await worker.terminate()}}
 if(f.type==='application/pdf'||/\.pdf$/i.test(f.name)){progress('Reading the PDF on this device…');const pdf=await import(vendor+'pdf.min.mjs');pdf.GlobalWorkerOptions.workerSrc=vendor+'pdf.worker.min.mjs';const doc=await pdf.getDocument({data:new Uint8Array(await f.arrayBuffer()),isEvalSupported:false}).promise;try{if(doc.numPages>10)throw Error('Choose a PDF with up to 10 pages.');let s='';for(let i=1;i<=doc.numPages;i++){const p=await doc.getPage(i);for(const item of (await p.getTextContent()).items)s+=(item.str||'')+(item.hasEOL?'\n':' ');s+='\n'}return s}finally{await doc.destroy()}}
 return f.text()
}
export function fromNotes(text){
 const lines=text.trim().split(/\r?\n/).map(s=>s.trim()).filter(Boolean);if(!lines.length)throw Error('Enter some workout notes first.');if(text.length>6000)throw Error('Use notes under 6,000 characters.');const w=newWorkout();w.notes=text.slice(0,4000);w.name=lines[0].slice(0,100);w.blocks=[];let used=0;
 for(const line of lines){const m=line.match(/^(?:(\d+)\s*[x×]\s*)?(\d+(?:\.\d+)?)\s*(minutes?|mins?|seconds?|secs?|km|mi|meters?|yards?|kcal)\b\s*(.*)$/i);if(!m)continue;const unit=m[3].toLowerCase(),amount=Number(m[2]),s=step();s.name=m[4].slice(0,100);s.role=/rest|recover/i.test(line)?'recovery':'work';
 if(/^(min|sec)/.test(unit)){s.goal='time';s.value=amount*(unit.startsWith('min')?60:1)}else if(unit==='kcal'){s.goal='energy';s.value=amount}else{s.goal='distance';s.value=amount*({km:1000,mi:1609.344}[unit]||(/^yard/.test(unit)?0.9144:1))}
 w.blocks.push({id:id(),repeats:Number(m[1]||1),steps:[s]});used++}
 if(!used){const s=step();s.goal='open';s.name='Follow workout notes';w.blocks=[{id:id(),repeats:1,steps:[s]}]}return w
}
