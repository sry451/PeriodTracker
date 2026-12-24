const headers={'Cache-Control':'no-store','Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff'}
const json=(value,status=200)=>Response.json(value,{status,headers})
const fail=status=>json({error:status},status)
const enc=new TextEncoder()
const b64=bytes=>btoa(String.fromCharCode(...new Uint8Array(bytes)))
const url64=bytes=>b64(bytes).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'')
const digest=async s=>url64(await crypto.subtle.digest('SHA-256',enc.encode(s)))
const stamp=t=>new Date(t).toISOString().replace(/[-:]|\.\d{3}/g,'')
const day=86400000
async function vapid(db){
  const old=await db.prepare('SELECT publicKey FROM config WHERE id=1').first()
  if(old)return old
  const pair=await crypto.subtle.generateKey({name:'ECDSA',namedCurve:'P-256'},true,['sign','verify'])
  const pub=b64(await crypto.subtle.exportKey('raw',pair.publicKey))
  const priv=JSON.stringify(await crypto.subtle.exportKey('jwk',pair.privateKey))
  await db.prepare('INSERT OR IGNORE INTO config VALUES (1,?,?)').bind(pub,priv).run()
  return db.prepare('SELECT publicKey FROM config WHERE id=1').first()
}
function calendar(data,updated,id){
  const lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Jingji//Private//ZH','X-WR-CALNAME:私人提醒','REFRESH-INTERVAL;VALUE=DURATION:PT6H']
  for(const t of data.times){
    if(t<=Date.now())continue
    lines.push('BEGIN:VEVENT','UID:'+id.slice(0,16)+'-'+t+'@jingji.local','DTSTAMP:'+stamp(updated),
      'DTSTART:'+stamp(t),'DTEND:'+stamp(t+900000),'CLASS:PRIVATE','TRANSP:TRANSPARENT',
      'SUMMARY:预计来潮首日','BEGIN:VALARM','ACTION:DISPLAY','DESCRIPTION:日程提醒','TRIGGER:PT0M',
      'END:VALARM','END:VEVENT')
  }
  return new Response(lines.concat('END:VCALENDAR','').join('\r\n'),{headers:{...headers,'Content-Type':'text/calendar; charset=utf-8'}})
}
function validEndpoint(s){
  if(typeof s!=='string'||s.length>3000)return false
  try{
    const u=new URL(s)
    return !u.username&&!u.password&&['https://web.push.apple.com','https://fcm.googleapis.com',
      'https://updates.push.services.mozilla.com'].includes(u.origin)&&u.pathname.length>5
  }catch{return false}
}
export async function handle(req,db){
  if(!db)return fail(503)
  const {origin,pathname}=new URL(req.url)
  const path=pathname.slice(5),method=req.method
  const feed=path.match(/^calendar\/([\w-]{43})\.ics$/)
  if(feed&&method==='GET'){
    const id=await digest(feed[1])
    const item=await db.prepare("SELECT data,updated FROM items WHERE id=? AND kind='feed' AND expires>?").bind(id,Date.now()).first()
    return item?calendar(JSON.parse(item.data),item.updated,id):fail(404)
  }
  if(req.headers.get('Origin')&&req.headers.get('Origin')!==origin)return fail(403)
  if(path==='key'&&method==='GET')return json(await vapid(db))
  if(!['feed','push','cloud'].includes(path))return fail(404)
  const token=req.headers.get('Authorization')?.match(/^Bearer ([\w-]{43})$/)?.[1]
  if(!token)return fail(401)
  const read=await digest(path+':'+token),id=await digest(read)
  if(method==='DELETE'){
    await db.prepare('DELETE FROM items WHERE id=?').bind(id).run()
    return json({ok:true})
  }
  const old=await db.prepare('SELECT data,expires FROM items WHERE id=?').bind(id).first()
  if(path==='cloud'&&method==='GET')return old&&old.expires>Date.now()?json(JSON.parse(old.data)):fail(404)
  if(method!=='PUT')return fail(405)
  const size=Number(req.headers.get('content-length'))
  if(!size||size>(path==='cloud'?500000:12000))return fail(413)
  const body=await req.json().catch(()=>null)
  if(!body)return fail(400)
  const now=Date.now()
  let data,due=null
  if(path==='cloud'){
    let box
    try{box=JSON.parse(body.raw)}catch{return fail(400)}
    const base64=s=>typeof s==='string'&&/^[A-Za-z0-9+/]+={0,2}$/.test(s)
    if(box?.version!==1||!base64(box.salt)||box.salt.length!==24||!base64(box.box)||box.box.length<40)return fail(400)
    data={raw:JSON.stringify({version:1,salt:box.salt,box:box.box})}
  }else{
    if(body.update&&!old)return fail(404)
    const times=body.times
    if(!Array.isArray(times)||times.length>190||times.some(t=>!Number.isSafeInteger(t)||t<now-60000||t>now+187*day))return fail(400)
    data={times:[...new Set(times)].sort((a,b)=>a-b)}
    if(path==='push'){
      data.endpoint=body.update?JSON.parse(old.data).endpoint:body.endpoint
      if(!validEndpoint(data.endpoint))return fail(400)
      due=data.times[0]??null
    }
  }
  const sql=body.update&&path!=='cloud'?'UPDATE items SET kind=?,data=?,due=?,updated=?,expires=? WHERE id=?':
    'INSERT OR REPLACE INTO items(kind,data,due,updated,expires,id) VALUES(?,?,?,?,?,?)'
  await db.prepare(sql).bind(path,JSON.stringify(data),due,now,now+(path==='cloud'?365:210)*day,id).run()
  return json({id:read})
}
// Empty Web Push messages carry no journal data. The service worker supplies a generic notification.
async function send(endpoint,config,subject){
  if(!validEndpoint(endpoint))return 410
  const key=await crypto.subtle.importKey('jwk',JSON.parse(config.privateKey),{name:'ECDSA',namedCurve:'P-256'},false,['sign'])
  const jwt=obj=>url64(enc.encode(JSON.stringify(obj)))
  const unsigned=jwt({typ:'JWT',alg:'ES256'})+'.'+jwt({aud:new URL(endpoint).origin,exp:Math.floor(Date.now()/1000)+3600,sub:subject})
  const sig=await crypto.subtle.sign({name:'ECDSA',hash:'SHA-256'},key,enc.encode(unsigned))
  const auth='vapid t='+unsigned+'.'+url64(sig)+', k='+url64(Uint8Array.from(atob(config.publicKey),c=>c.charCodeAt(0)))
  const response=await fetch(endpoint,{method:'POST',headers:{TTL:'3600',Authorization:auth},redirect:'error',signal:AbortSignal.timeout(10000)})
  return response.status
}
export async function tick(db,subject,deliver=send){
  const now=Date.now()
  await db.prepare('DELETE FROM items WHERE expires<=?').bind(now).run()
  const {results}=await db.prepare('SELECT * FROM items WHERE due<=? ORDER BY due LIMIT 8').bind(now).all()
  if(!results.length)return
  const config=await db.prepare('SELECT * FROM config WHERE id=1').first()
  if(!config)return
  for(const item of results){
    const data=JSON.parse(item.data)
    const status=now-item.due>3600000?204:await deliver(data.endpoint,config,subject).catch(()=>503)
    if(status===410||status===404){
      await db.prepare('DELETE FROM items WHERE id=? AND updated=?').bind(item.id,item.updated).run()
    }else if(status>=200&&status<300){
      data.times=data.times.filter(t=>t>now)
      await db.prepare('UPDATE items SET data=?,due=? WHERE id=? AND updated=?').bind(JSON.stringify(data),data.times[0]??null,item.id,item.updated).run()
    }
  }
}
