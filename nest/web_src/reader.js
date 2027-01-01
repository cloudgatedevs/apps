async function readSchedule(file){
  if(file.size>10_000_000)throw Error('Choose a file up to 10 MB.');
  if(!/\.pdf$/i.test(file.name))return new TextDecoder('utf-8',{fatal:true}).decode(await file.arrayBuffer());
  const url=new URL('vendor/pdf.min.mjs',document.baseURI);
  const pdf=await import(url.href);
  pdf.GlobalWorkerOptions.workerSrc=new URL('pdf.worker.min.mjs',url).href;
  const task=pdf.getDocument({data:await file.arrayBuffer(),isEvalSupported:false});
  try{
    const doc=await task.promise;
    if(doc.numPages>40)throw Error('Choose a file of up to 40 pages.');
    const lines=[];
    for(let i=1;i<=doc.numPages;i++){
      let row='';
      for(const part of (await (await doc.getPage(i)).getTextContent()).items){
        if(!('str' in part))continue;
        row+=part.str+' ';
        if(part.hasEOL){lines.push(row);row='';}
      }
      lines.push(row);
    }
    return lines.join('\n');
  }finally{await task.destroy();}
}
globalThis.nestPick=async(kind='schedule')=>{
  const types={schedule:'.txt,.csv,.pdf',study:'.txt,.pdf',answers:'.json,.txt'};
  if(!Object.hasOwn(types,kind))return '{}';
  const picker=document.createElement('input');
  picker.type='file';
  picker.accept=types[kind];
  const file=await new Promise(resolve=>{
    picker.oncancel=()=>resolve(null);
    picker.onchange=()=>resolve(picker.files?.[0]);
    picker.click();
  });
  if(!file)return '{}';
  try{
    if(!types[kind].split(',').includes(file.name.slice(file.name.lastIndexOf('.')).toLowerCase()))
      throw Error('Choose a file ending in '+types[kind].split(',').join(' or ')+'.');
    const text=(await readSchedule(file)).trim();
    if(!text||text.includes('\0'))return JSON.stringify({error:'No readable text. Use a text file or paste the contents.'});
    const limit={schedule:500000,answers:400000,study:30000}[kind];
    if(text.length>limit)return JSON.stringify({error:'Choose a shorter file of up to '+limit+' characters.'});
    return JSON.stringify({text});
  }catch(e){
    return JSON.stringify({error:e.message?.startsWith('Choose a file')?e.message:'Could not read that file. Try UTF-8 text or paste the contents.'});
  }
};
