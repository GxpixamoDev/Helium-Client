const catalogue=document.querySelector("#catalogue"), status=document.querySelector("#status"), checkout=document.querySelector("#checkout");
const selected=new Set();
const kind={head:"Headwear",back:"Back accessory",name_tag:"Name badge",emote:"Emote"};
let currency;
function drawModel(canvas, cubes) {
  const project=([x,y,z])=>[x*.85-z*.62,y+x*.22+z*.29];
  const faces=[];
  for(const cube of cubes){
    const [x,y,z]=cube.origin,[w,h,d]=cube.size;
    const pts=[[x,y,z],[x+w,y,z],[x+w,y+h,z],[x,y+h,z],[x,y,z+d],[x+w,y,z+d],[x+w,y+h,z+d],[x,y+h,z+d]];
    for(const [indices,fill] of [[[1,5,6,2],"#9f86db"],[[4,5,6,7],"#bca5f2"],[[0,1,5,4],"#ece3ff"]]){
      const vs=indices.map(i=>pts[i]);
      faces.push({pts:vs.map(project),depth:vs.reduce((v,[x,y,z])=>v+x-y+z,0),fill});
    }
  }
  if(!faces.length)return;
  const all=faces.flatMap(f=>f.pts), xs=all.map(p=>p[0]), ys=all.map(p=>p[1]);
  const left=Math.min(...xs),top=Math.min(...ys),w=Math.max(...xs)-left,h=Math.max(...ys)-top;
  const ctx=canvas.getContext("2d"),scale=Math.min(150/(w||1),88/(h||1));
  ctx.translate(100-w*scale/2,60-h*scale/2);ctx.scale(scale,scale);ctx.translate(-left,-top);
  for(const face of faces.sort((a,b)=>a.depth-b.depth)){
    ctx.beginPath();face.pts.forEach(([x,y],i)=>i?ctx.lineTo(x,y):ctx.moveTo(x,y));ctx.closePath();
    ctx.fillStyle=face.fill;ctx.fill();ctx.lineWidth=.1;ctx.strokeStyle="#776398";ctx.stroke();
  }
}
async function preview(entry,box){
  const res=await fetch("/v1/items/"+encodeURIComponent(entry.id)+"?hash="+encodeURIComponent(entry.hash));
  if(!res.ok)return;
  const model=await res.json();
  if(model.slot==="name_tag" && model.texture){
    const img=new Image();img.alt="";img.src="data:image/png;base64,"+model.texture.png;box.append(img);return;
  }
  const canvas=document.createElement("canvas");canvas.width=200;canvas.height=120;canvas.setAttribute("aria-hidden","true");box.append(canvas);
  const cubes=model.parts.flatMap(p=>p.cubes||[]);
  if(cubes.length)drawModel(canvas,cubes);
  else if(model.slot==="emote"){
    // Use the wave track on a simple front-view mannequin.
    const ctx=canvas.getContext("2d"), bone=model.emote?.tracks.find(t=>t.part==="right_arm");
    const angle=bone?.keys.find(k=>k.rotation)?.rotation?.[2] || 0;
    ctx.fillStyle="#e5d7ff";ctx.fillRect(88,14,24,24);ctx.fillStyle="#bba0ef";ctx.fillRect(87,40,26,33);
    ctx.fillRect(114,40,9,32);ctx.save();ctx.translate(85,43);ctx.rotate(angle*Math.PI/180);ctx.fillRect(-4,0,9,32);ctx.restore();
    ctx.fillStyle="#8d78b2";ctx.fillRect(88,74,11,30);ctx.fillRect(101,74,11,30);
  }
}
async function load(){
  const res=await fetch("/v1/catalogue");if(!res.ok)throw Error("Catalogue unavailable.");
  const data=await res.json();currency=data.currencies[0];
  for(const item of data.items){
    const card=document.createElement("article"),box=document.createElement("div"),name=document.createElement("h2"),detail=document.createElement("small");
    box.className="preview";name.textContent=item.names.en_us;detail.textContent=kind[item.slot]||item.slot;
    card.append(box,name,detail);catalogue.append(card);void preview(item,box).catch(()=>{});
    if(data.claim.items.includes(item.id))detail.textContent+=" · Free starter set";
    else if(currency && item.prices[currency]){
      const label=document.createElement("label"),input=document.createElement("input");input.type="checkbox";
      input.onchange=()=>{if(input.checked)selected.add(item.id);else selected.delete(item.id);checkout.hidden=!selected.size;};
      label.append(input,document.createTextNode(new Intl.NumberFormat(undefined,{style:"currency",currency}).format(item.prices[currency]/100)));card.append(label);
    }
  }
  status.textContent="";
}
checkout.onsubmit=async(e)=>{
  e.preventDefault();const button=document.querySelector("#buy");button.disabled=true;status.textContent="Opening checkout…";
  try{
    const res=await fetch("/shop/checkout",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({items:[...selected],name:document.querySelector("#recipient").value,currency})});
    const data=await res.json();if(!res.ok)throw Error(data.error||"Checkout unavailable.");
    location.assign("/shop/pay?_ptxn="+encodeURIComponent(data.transaction_id));
  }catch(error){button.disabled=false;status.textContent=error.message;}
};
load().catch(error=>{status.textContent=error.message;});
