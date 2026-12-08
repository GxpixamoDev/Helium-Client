// Horizon Wardrobe HTTP contract. Only Mojang authenticates Minecraft profiles.
import { randomBytes, createHash } from "node:crypto";
import { readFileSync, writeFileSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Merchant } from "./merchant.mjs";

const included = fileURLToPath(new URL("./cosmetics/", import.meta.url));
const labels = { helium_visor: "Orbit visor", helium_pack: "Orbit backpack", helium_mark: "Helium badge", helium_wave: "Helium wave" };
const profile = /^[0-9a-f]{32}$/;
const username = /^\w{1,16}$/;
const fail = (status, message) => Object.assign(Error(message), {status});
const now = () => Math.floor(Date.now()/1000);
function json(response, value, status=200) {
  response.writeHead(status, {"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"});
  response.end(JSON.stringify(value));
}
async function body(req, limit=8192) {
  const chunks=[]; let size=0;
  for await (const chunk of req) {
    size+=chunk.length;
    if(size>limit) throw fail(413,"Request too large");
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}
async function official(url) {
  const response=await fetch(url,{signal:AbortSignal.timeout(6500),redirect:"error"});
  if(response.status===204 || response.status===404) throw fail(404,"Account not found");
  if(!response.ok) throw fail(503,"Minecraft account lookup unavailable");
  const value=await response.json();
  if(!profile.test(value.id) || !username.test(value.name)) throw fail(401,"Invalid account");
  return {uuid:value.id,name:value.name};
}
const plainName=name=>{if(typeof name!=="string" || !username.test(name))throw fail(400,"Invalid Minecraft name");return name;};
function loadFile(file, missing) {
  try { return JSON.parse(readFileSync(file,"utf8")); }
  catch(e){if(e.code==="ENOENT")return missing;throw e;}
}
export async function joinedProfile(player,serverId) {
  const name=plainName(player);
  const q=new URLSearchParams({username:name,serverId});
  const user=await official("https://sessionserver.mojang.com/session/minecraft/hasJoined?"+q);
  if(user.name.toLowerCase()!==name.toLowerCase())throw fail(401,"Profile mismatch");
  return user;
}
export function openStore(folder) {
  const shopAssets=new Map();
  for(const [path,file,type] of [["/shop","./shop/index.html","text/html; charset=utf-8"],["/shop/store.css","./shop/store.css","text/css"],["/shop/store.js","./shop/store.js","text/javascript"],["/shop/mark.png","../brand/mark-256.png","image/png"]]){
    shopAssets.set(path,{type,bytes:readFileSync(new URL(file,import.meta.url))});
  }
  shopAssets.set("/",shopAssets.get("/shop"));
  const accounts=join(folder,"wardrobe"); mkdirSync(accounts,{recursive:true,mode:0o700});
  const items=new Map(), sessions=new Map(), challenges=new Map(), emotes=new Map(), presence=new Map();
  const merchant=new Merchant(folder);
  for(const [id,title] of Object.entries(labels)) add(id,title,join(included,id+".json"));
  for(const offer of merchant.offers.values()) {
    if(items.has(offer.id)) throw Error("A paid item cannot also be a free starter item");
    add(offer.id,offer.name,offer.file);
  }
  function add(id,title,file) {
    const bytes=readFileSync(file); const item=JSON.parse(bytes);
    if(bytes.length>1048576 || item.id!==id || !/^[a-z0-9_]{1,64}$/.test(id))throw Error("Invalid store item "+id);
    const hash=createHash("sha256").update(bytes).digest("hex");
    const entry={id,hash,slot:item.slot,names:{en_us:title},prices:merchant.prices(id),collection:"helium"};
    items.set(id,{bytes,entry});
  }
  const claim={state:"open",open:true,one_click:true,items:Object.keys(labels),starts_at:null,ends_at:null};
  function read(uuid) {return loadFile(join(accounts,uuid+".json"),{claimed:false,equipped:{},visible:true});}
  function save(uuid,account) {
    const file=join(accounts,uuid+".json"), tmp=file+"."+randomBytes(8).toString("hex");
    try {writeFileSync(tmp,JSON.stringify(account),{flag:"wx",mode:0o600});renameSync(tmp,file);}
    finally {rmSync(tmp,{force:true});}
  }
  function owned(id,a){return new Set([...(a.claimed?claim.items:[]),...merchant.owned(id)]);}
  function me({uuid,name},a) {
    const have=owned(uuid,a);
    return {uuid,name,visible:a.visible,owned:[...have],equipped:Object.fromEntries(Object.entries(a.equipped).filter(([,id])=>have.has(id))),
      claim:{...claim,claimed:a.claimed},purchases:merchant.purchases(uuid),emotes:[...have].map(id=>items.get(id)?.entry).filter(e=>e?.slot==="emote")};
  }
  async function lookup(name) {return official("https://api.minecraftservices.com/minecraft/profile/lookup/name/"+encodeURIComponent(plainName(name)));}
  function signed(req) {
    const token=req.headers.authorization?.match(/^Bearer ([a-f0-9]{64})$/)?.[1];
    const value=sessions.get(token);
    if(!value || value.until<=now())throw fail(401,"Sign in to the Wardrobe");
    return value;
  }
  function live(map,key,seconds,value,limit=4096){
    const time=now();
    if(map.size>=limit) for(const [k,v] of map)if(v.until<=time)map.delete(k);
    if(map.size>=limit && !map.has(key))throw fail(429,"Try again later");
    map.set(key,{...value,until:time+seconds});
  }
  return async (req,res)=>{
    try {
      const url=new URL(req.url,"http://localhost"),path=url.pathname;
      const route=req.method+" "+path;
      if(route==="GET /health")return json(res,{service:"helium-network",version:1});
      const asset=shopAssets.get(path);
      if(req.method==="GET" && asset){
        res.writeHead(200,{"Content-Type":asset.type,"X-Content-Type-Options":"nosniff",
          "Content-Security-Policy":"default-src 'self'; img-src 'self' data:; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"});
        return res.end(asset.bytes);
      }
      if(route==="POST /v1/web/webhook") {await merchant.webhook(req.headers["paddle-signature"],await body(req,1<<20));return json(res,{ok:true});}
      if(route==="GET /shop/pay") return merchant.pay(url,res);
      const browserCheckout=route==="POST /shop/checkout";
      if(browserCheckout) {
        const origin=req.headers.origin;
        let allowed;
        try {allowed=new URL(origin);}catch{throw fail(403,"Use the Helium shop");}
        if (allowed.host!==req.headers.host || !["http:","https:"].includes(allowed.protocol) || req.headers["sec-fetch-site"]==="cross-site")throw fail(403,"Use the Helium shop");
      }else if(req.headers.origin && req.method!=="GET")throw fail(403,"Use the launcher");
      if(route==="GET /v1/shop")return json(res,claim);
      if(route==="GET /v1/catalogue")return json(res,{items:[...items.values()].map(i=>i.entry),claim,currencies:merchant.currencies,
        sets:[],collections:[{id:"helium",names:{en_us:"Helium originals"}}]});
      if(req.method==="GET" && path.startsWith("/v1/items/")){
        const item=items.get(path.slice(10));if(!item || item.entry.hash!==url.searchParams.get("hash"))throw fail(404,"Unknown item revision");
        res.writeHead(200,{"Content-Type":"application/json","Cache-Control":"public,max-age=31536000,immutable"});return res.end(item.bytes);
      }
      const b=req.method==="GET"?{}:JSON.parse((await body(req)).toString()||"{}");
      if(route==="POST /v1/auth/start"){
        const server_id=randomBytes(16).toString("hex");live(challenges,server_id,90,{});return json(res,{server_id});
      }
      if(route==="POST /v1/auth/finish"){
        const key=b.server_id, challenge=challenges.get(key);challenges.delete(key);
        if(!challenge || challenge.until<=now()) throw fail(401,"Expired challenge");
        const user=await joinedProfile(b.name,key);
        const session=randomBytes(32).toString("hex");live(sessions,session,3600,user);
        return json(res,{...user,session,expires_in:3600});
      }
      if(route==="POST /v1/worn" || route==="POST /v1/emotes"){
        if(!Array.isArray(b.players)||b.players.length>64 || b.players.some(id=>typeof id!=="string"||!profile.test(id)))throw fail(400,"Invalid players");
        const players={},horizon=[],playing={};
        for(const id of new Set(b.players)){
          const a=read(id);
          if((presence.get(id)?.until||0)>now())horizon.push(id);
          if(!a.visible)continue;
          const have=owned(id,a);
          if(route==="POST /v1/worn"){
            const refs=Object.values(a.equipped).filter(key=>have.has(key)).map(key=>items.get(key)?.entry).filter(Boolean).map(({id,hash})=>({id,hash}));
            if(refs.length)players[id]=refs;
          }else{
            const e=emotes.get(id);
            if(e && e.until>now() && have.has(e.id))playing[id]={id:e.id,hash:items.get(e.id).entry.hash,ms:Date.now()-e.start};
          }
        }
        return json(res, route.endsWith("worn")?{ttl:60,players,horizon}:{playing});
      }
      if(req.method==="GET" && path.startsWith("/v1/players/")){
        const u=await lookup(path.slice(12));return json(res,{...u,owned:[...owned(u.uuid,read(u.uuid))]});
      }
      if(route==="POST /v1/web/checkout" || browserCheckout) {
        if(!merchant.available)throw fail(503,"Paid catalogue unavailable");
        const u=await lookup(b.name);return json(res,await merchant.checkout(b,u,owned(u.uuid,read(u.uuid))));
      }
      const u=signed(req),a=read(u.uuid);
      switch(route){
        case "GET /v1/me": return json(res,me(u,a));
        case "POST /v1/claim": a.claimed=true;break;
        case "PUT /v1/visible": if(typeof b.visible!=="boolean")throw fail(400,"Invalid visibility");a.visible=b.visible;break;
        case "PUT /v1/equipped": {
          if(![...items.values()].some(i=>i.entry.slot===b.slot && b.slot!=="emote"))throw fail(400,"Unknown slot");
          if(b.item===null)delete a.equipped[b.slot];
          else if(items.get(b.item)?.entry.slot===b.slot && owned(u.uuid,a).has(b.item))a.equipped[b.slot]=b.item;
          else throw fail(403,"Item unavailable");
          break;
        }
        case "POST /v1/presence":
          if(b.listed===true) live(presence,u.uuid,10800,{},20000);else presence.delete(u.uuid);
          return json(res,{listed:b.listed===true});
        case "POST /v1/emote":
          if(b.emote===null)emotes.delete(u.uuid);
          else if((presence.get(u.uuid)?.until||0)<=now() || !a.visible)throw fail(409,"Enable visibility and presence to play an emote");
          else if(owned(u.uuid,a).has(b.emote) && items.get(b.emote)?.entry.slot==="emote")live(emotes,u.uuid,120,{id:b.emote,start:Date.now()});
          else throw fail(403,"Emote unavailable");
          return json(res,{ok:true});
        default: throw fail(404,"Unknown route");
      }
      save(u.uuid,a);json(res,me(u,a));
    }catch(e){json(res,{error:e.status && e.status<500?e.message:"Request failed"},e.status||(e instanceof SyntaxError?400:500));}
  };
}
