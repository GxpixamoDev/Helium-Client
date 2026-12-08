// Optional paid catalogue. A signed completion grants the server's order, never a browser receipt.
import { createHmac, timingSafeEqual, randomBytes } from "node:crypto";
import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve, dirname } from "node:path";

const reject=(code,message)=>Object.assign(Error(message),{status:code});
const txid=/^txn_[a-zA-Z0-9]{6,64}$/;
const hex=n=>randomBytes(n).toString("hex");
function read(path,fallback) {
  try{return JSON.parse(readFileSync(path,"utf8"));}
  catch(e){if(e.code==="ENOENT")return fallback;throw e;}
}
function save(path,data){
  const tmp=path+"."+hex(12);
  try{writeFileSync(tmp,JSON.stringify(data),{flag:"wx",mode:0o600});renameSync(tmp,path);}
  finally{rmSync(tmp,{force:true});}
}
export class Merchant {
  constructor(root){
    this.dir=join(root,"purchases");mkdirSync(this.dir,{recursive:true,mode:0o700});
    this.offers=new Map();this.currencies=[];this.available=false;
    const path=process.env.HELIUM_STORE_OFFERS;
    if(!path)return;
    this.token=process.env.PADDLE_API_KEY;
    this.secret=process.env.PADDLE_WEBHOOK_SECRET;
    this.client=process.env.PADDLE_CLIENT_TOKEN;
    this.sandbox=process.env.PADDLE_ENVIRONMENT==="sandbox";
    if(!this.token || !this.secret || !/^(live|test)_[A-Za-z0-9_]+$/.test(this.client||"") || this.client.startsWith("test_")!==this.sandbox)
      throw Error("Configure matching Paddle API, webhook and client credentials.");
    const conf=JSON.parse(readFileSync(path,"utf8"));
    // Price lists come from the operator. A transaction preview from the merchant
    // must match the advertised currency and unit price before checkout opens.
    for(const p of conf.items){
      if(!/^[a-z0-9_]{1,64}$/.test(p.id) || !p.name || !p.file || this.offers.has(p.id) ||
          !["USD","EUR","GBP","CAD","AUD","CHF","NZD"].includes(conf.currency) || !Number.isSafeInteger(p.amount) || p.amount<=0 ||
          !/^pri_[a-z0-9]+$/.test(p.price_id))throw Error("Invalid Helium paid item");
      if([...this.offers.values()].some(i=>i.price_id===p.price_id))throw Error("Each cosmetic needs a distinct Paddle price");
      this.offers.set(p.id,{...p,file:resolve(dirname(path),p.file)});
    }
    this.currencies=[conf.currency];this.available=this.offers.size>0;
  }
  prices(id){const p=this.offers.get(id);return p?{[this.currencies[0]]:p.amount}:{};}
  history(uuid){return read(join(this.dir,uuid+".json"),[]);}
  owned(uuid){return this.history(uuid).filter(o=>o.status==="paid" || o.status==="partly_refunded").map(o=>o.item);}
  purchases(uuid){return this.history(uuid).sort((a,b)=>b.at-a.at);}
  async checkout(b,user,owned){
    if (b.currency!==this.currencies[0] || !Array.isArray(b.items) || !b.items.length || b.items.length>24 ||
        new Set(b.items).size !== b.items.length || !b.items.every(id=>this.offers.has(id)) || b.amount!=null) throw reject(400,"Invalid offer");
    const items=b.items.map(id=>this.offers.get(id)).filter(p=>!owned.has(p.id));
    if(!items.length)throw reject(409,"owned");
    const order=hex(20),file=join(this.dir,"order-"+order+".json");
    const record={uuid:user.uuid,items:items.map(p=>({item:p.id,price:p.price_id,amount:p.amount})),currency:b.currency,created:Date.now()};
    const endpoint=this.sandbox?"https://sandbox-api.paddle.com":"https://api.paddle.com";
    const answer=await fetch(endpoint+"/transactions",{method:"POST",headers:{Authorization:"Bearer "+this.token,"Content-Type":"application/json"},
      redirect:"error",signal:AbortSignal.timeout(12000),body:JSON.stringify({items:items.map(p=>({price_id:p.price_id,quantity:1})),currency_code:b.currency,custom_data:{helium_order:order}})});
    if(!answer.ok)throw reject(502,"Could not create transaction");
    const {data}=await answer.json();
    if(!txid.test(data.id) || !this.matches(record,data)) throw reject(409,"The catalogue price changed");
    save(file,{...record,txn:data.id});
    return {uuid:user.uuid,transaction_id:data.id};
  }
  matches(record,txn) {
    if(txn.currency_code!==record.currency || !Array.isArray(txn.items) || txn.items.length!==record.items.length)return false;
    return record.items.every(row=>txn.items.some(line=>line.quantity===1 && line.price?.id===row.price &&
      line.price.unit_price.currency_code===record.currency && Number(line.price.unit_price.amount)===row.amount));
  }
  applyAdjustments(rows,txn,adjustments) {
    for(const row of rows.filter(r=>r.transaction_id===txn)) {
      const applied=Object.values(adjustments).flat().filter(a=>a.line===row.line);
      const refunded=applied.reduce((n,a)=>n+a.amount,0);
      row.status=applied.some(a=>a.chargeback)?"charged_back":applied.some(a=>a.full)||refunded>=row.amount?"refunded":refunded>0?"partly_refunded":"paid";
    }
  }
  pay(url,res){
    if(!this.available || !txid.test(url.searchParams.get("_ptxn")||""))throw reject(404,"Unknown checkout");
    const txn=url.searchParams.get("_ptxn"), nonce=hex(16);
    res.writeHead(200,{"Content-Type":"text/html; charset=utf-8","Cache-Control":"no-store","Referrer-Policy":"no-referrer",
      "Content-Security-Policy":"default-src 'none'; script-src 'nonce-"+nonce+"' https://cdn.paddle.com; style-src 'unsafe-inline'; frame-src https://*.paddle.com; connect-src https://*.paddle.com https://*.paddleapi.com; img-src data: https://*.paddle.com; base-uri 'none'; frame-ancestors 'none'"});
    res.end('<!doctype html><title>Helium checkout</title><meta name="viewport" content="width=device-width"><h1>Helium checkout</h1><p>Paddle handles your payment. Return to the launcher after checkout.</p><button id="pay">Open checkout</button><script src="https://cdn.paddle.com/paddle/v2/paddle.js"></script><script nonce="'+nonce+'">'+(this.sandbox?'Paddle.Environment.set("sandbox");':'')+'Paddle.Initialize({token:'+JSON.stringify(this.client)+'});const pay=()=>Paddle.Checkout.open({transactionId:'+JSON.stringify(txn)+'});document.getElementById("pay").onclick=pay;pay()</script>');
  }
  async webhook(header,bytes){
    if(!this.available || typeof header!=="string")throw reject(403,"Invalid signature");
    const fields=header.split(";").map(v=>v.trim().split("="));
    const ts=fields.find(([k])=>k==="ts")?.[1];
    if(!/^\d{10}$/.test(ts||"")||Math.abs(Date.now()/1000-Number(ts))>5)throw reject(403,"Expired signature");
    const hash=createHmac("sha256",this.secret).update(ts+":").update(bytes).digest();
    if(!fields.some(([k,v])=>k==="h1" && /^[a-f0-9]{64}$/.test(v) && timingSafeEqual(hash,Buffer.from(v,"hex"))))throw reject(403,"Invalid signature");
    const e=JSON.parse(bytes),d=e.data;
    if(e.event_type==="transaction.completed"){
      const key=d.custom_data?.helium_order;
      if(typeof key!=="string"||!/^[a-f0-9]{40}$/.test(key))return;
      const order=read(join(this.dir,"order-"+key+".json"));
      if(!order || !txid.test(d.id) || order.txn!==d.id || d.status!=="completed" || !this.matches(order,d))
        throw reject(409,"Order mismatch");
      const file=join(this.dir,order.uuid+".json"),history=read(file,[]);
      if(history.some(o=>o.transaction_id===d.id))return;
      const at=Math.floor(Date.parse(e.occurred_at)/1000);
      for(const row of order.items) {
        const line=d.details?.line_items?.find(l=>l.price_id===row.price);
        const amount=Number(line?.totals?.total);
        if(!line || !/^txnitm_[a-z0-9]+$/.test(line.id) || !Number.isSafeInteger(amount) || amount<=0 || !Number.isSafeInteger(at))
          throw reject(409,"Payment incomplete");
        history.push({transaction_id:d.id,item:row.item,line:line.id,amount,currency:order.currency,status:"paid",at});
      }
      this.applyAdjustments(history,d.id,read(join(this.dir,d.id+".adjustments"),{}));
      save(join(this.dir,d.id+".owner"),order.uuid);
      save(file,history);
    }else if(["adjustment.created","adjustment.updated"].includes(e.event_type) && d.status==="approved" && ["refund","chargeback"].includes(d.action)){
      const id=d.transaction_id;
      if(!txid.test(id) || !/^adj_[a-z0-9]+$/.test(d.id))return;
      const file=join(this.dir,id+".adjustments"), changes=read(file,{});
      changes[d.id]=d.items.map(i=>{
        const amount=Number(i.totals?.total);
        if(!Number.isSafeInteger(amount)||amount<0||!/^txnitm_[a-z0-9]+$/.test(i.item_id))throw reject(400,"Invalid adjustment");
        return {line:i.item_id,amount,full:i.type==="full",chargeback:d.action==="chargeback"};
      });
      save(file,changes);
      const uuid=read(join(this.dir,id+".owner"),null);
      if(uuid){const path=join(this.dir,uuid+".json"),history=read(path,[]);this.applyAdjustments(history,id,changes);save(path,history);}
    }
  }
}
