// Called only from the user's photo button. Keep the original on the device.
export async function cropPhoto(file, decode = createImageBitmap, canvasFactory = () => document.createElement('canvas')) {
  if(!file || !['image/jpeg','image/png','image/webp'].includes(file.type) || file.size>12000000) {
    throw new Error('Choose a JPEG, PNG or WebP photo up to 12 MB.');
  }
  const image=await decode(file,{imageOrientation:'from-image'});
  try {
    const {width:w,height:h}=image;
    const side=Math.min(w,h);
    if(!side || w*h>50000000) throw new Error('Choose a smaller picture.');
    const canvas=canvasFactory();
    canvas.width=canvas.height=192;
    const ctx=canvas.getContext('2d',{alpha:false});
    ctx.fillStyle='#ffffff';
    ctx.fillRect(0,0,192,192);
    ctx.drawImage(image,(w-side)/2,(h-side)/2,side,side,0,0,192,192);
    for (const quality of [.84,.70,.52,.36]) {
      const value=canvas.toDataURL('image/jpeg',quality);
      if(value.startsWith('data:image/jpeg;base64,') && value.length<=32768+23)return value;
    }
    throw new Error('Choose a smaller picture.');
  } finally {image.close();}
}

export async function takeProfilePhoto(){
  try{
    const picker=document.createElement('input');
    picker.type='file';
    picker.accept='image/jpeg,image/png,image/webp';
    picker.setAttribute('capture','user');
    const file=await new Promise(resolve=>{
      picker.oncancel=()=>resolve(null);
      picker.onchange=()=>resolve(picker.files?.[0]);
      picker.click();
    });
    return JSON.stringify(file?{photo:await cropPhoto(file)}:{});
  } catch {
    return JSON.stringify({error:'Could not load this picture. Try a smaller JPEG, PNG or WebP photo.'});
  }
}
