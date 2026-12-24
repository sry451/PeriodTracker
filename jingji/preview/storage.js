// Keep the Flutter record format and never seed the journal on first launch.
const device = window.JournalAndroid
const storeKey='jingji.journal.v1'
let activeKey=null, savedRaw='', calendarTarget=null, notifyEnabled=false, saving=false
const decode64=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0))
function encode64(bytes){
  let s=''
  for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.subarray(i,i+8192))
  return btoa(s)
}
const serialized=()=>entries.map(e=>({date:iso(e.d),kind:e.kind,note:e.note,gap:e.gap}))
async function unlock(raw,password){
  const salt=decode64(raw.salt)
  const source=await crypto.subtle.importKey('raw',new TextEncoder().encode(password),'PBKDF2',false,['deriveKey'])
  const key=await crypto.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt,iterations:210000},source,
    {name:'AES-GCM',length:256},false,['encrypt','decrypt'])
  const box=decode64(raw.box)
  const clear=await crypto.subtle.decrypt({name:'AES-GCM',iv:box.slice(0,12)},key,box.slice(12))
  const text=new TextDecoder().decode(clear)
  const data=JSON.stringify({version:2,entries:JSON.parse(text)})
  parseHistory(data,today,kinds,true)
  return {data,credentials:{key,salt:raw.salt}}
}
async function encodeJournal(credentials){
  if(!credentials)return JSON.stringify({version:2,entries:serialized()})
  const iv=crypto.getRandomValues(new Uint8Array(12))
  const text=new TextEncoder().encode(JSON.stringify(serialized()))
  const cipher=await crypto.subtle.encrypt({name:'AES-GCM',iv},credentials.key,text)
  const box=new Uint8Array(iv.length+cipher.byteLength)
  box.set(iv);box.set(new Uint8Array(cipher),12)
  return JSON.stringify({version:1,salt:credentials.salt,box:encode64(box)})
}
function passwordPrompt(raw,restore){
  sheet(restore?'输入备份密码':'解锁我的记录本',
    '<form id="unlock"><label>记录本密码<input type="password" autocomplete="current-password" required></label><p class="danger" role="alert"></p><button class="primary">解锁</button></form>')
  const form=$('#unlock')
  form.onsubmit=async e=>{
    e.preventDefault()
    form.querySelector('button').disabled=true
    try{
      const result=await unlock(raw,form.querySelector('input').value)
      if(!modal.open||!form.isConnected)return
      if(restore)importRows(result.data,true,result.credentials)
      else{
        activeKey=result.credentials
        entries=parseHistory(result.data,today,kinds,true).rows
        modal.close()
        nav.hidden=false
        show('enter')
        refreshReminders()
      }
    }catch{
      form.querySelector('[role=alert]').textContent='无法打开，请检查密码和备份内容。'
      form.querySelector('button').disabled=false
    }
  }
}
function readState(){
  return JSON.parse(device?device.read():localStorage.getItem(storeKey)||'{}')
}
function startJournal(){
  try{
    const state=readState()
    savedRaw=state.raw||''
    duration=state.duration>=1&&state.duration<=180?state.duration:7
    calendarTarget=state.target?JSON.parse(state.target):null
    notifyEnabled=!!state.notify
    if(savedRaw){
      const raw=JSON.parse(savedRaw)
      if(raw.version===1){
        $('header').innerHTML='<h1>经期一记</h1>'
        main.innerHTML=btn('unlock','解锁我的记录本','primary')
        nav.hidden=true
        return
      }
      entries=parseHistory(savedRaw,today,kinds,true).rows
    }
    show('enter')
    refreshReminders()
  }catch{
    nav.hidden=true
    main.innerHTML='<h2>暂时无法读取记录</h2><p>原数据已保留，请检查本机存储后重新打开。</p>'
  }
}
async function persist(message,credentials=activeKey,clear=false){
  if(saving)return
  saving=true
  try{
    const raw=clear?'':await encodeJournal(credentials)
    if((readState().raw||'')!==savedRaw)throw Error('stale')
    if(device){
      if(!device.write(raw,duration))throw Error('storage')
    }else localStorage.setItem(storeKey,JSON.stringify({raw,duration}))
    savedRaw=raw
    activeKey=credentials
    finish(message)
    if(clear&&device){
      if(calendarTarget)device.sync(JSON.stringify(calendarTarget),'[]','off')
      if(notifyEnabled)device.schedule(0,false,true)
    }else refreshReminders()
  }catch(e){
    sheet('未保存', '<p class="copy">'+(e.message==='stale'?'记录已在其他页面更改，请重新打开。':'请检查设备存储空间，原记录未覆盖。')+'</p>'+btn('reload','重新打开','primary'))
    modal.oncancel=event=>event.preventDefault()
    modal.querySelector('[data-act=close]').hidden=true
    document.querySelector('.app').hidden=true
  }finally{saving=false}
}
function syncDates(target,mode){
  const times=forecast().map(d=>new Date(year(d),month(d)-1,date(d),0,target.minute).getTime()).filter(t=>t>Date.now())
  device.sync(JSON.stringify(target),JSON.stringify(times),mode)
}
function alarmDate(){
  const d=forecast()[0]
  return d?new Date(year(d),month(d)-1,date(d)-2,20).getTime():0
}
function refreshReminders(){
  if(!device)return
  if(calendarTarget)syncDates(calendarTarget,'auto')
  if(notifyEnabled)device.schedule(alarmDate(),true,false)
}
function calendarUpdated(raw){
  calendarTarget=raw?JSON.parse(raw):null
  toast(raw?'已刷新未来六个月的来潮提醒':'已关闭同步并移除未来日程')
}
function notificationUpdated(value){
  notifyEnabled=value==='true'
  toast(notifyEnabled?'已开启提前两天晚八点的提醒':'已关闭提前提醒')
}
function chooseCalendar(json){
  const choices=JSON.parse(json)
  const select=choice=>{
    modal.close()
    syncDates({...choice,minute:540},'enable')
  }
  if(calendarTarget){modal.close();syncDates(calendarTarget,'refresh');return}
  const local=choices.find(c=>c.type==='LOCAL')
  if(local){select(local);return}
  if(!choices.length){modal.close();toast('未找到支持提醒的可写日历');return}
  sheet('选择私人日历','<p class="sub">日程可能同步至云端，请避开共享日历。</p>'+choices.map((c,i)=>row('target:'+i,'calendar',c.name)).join(''))
  modal.querySelectorAll('.item').forEach((b,i)=>b.onclick=()=>select(choices[i]))
}
function reminderSettings(){
  const value=String(Math.floor(calendarTarget.minute/60)).padStart(2,'0')+':'+String(calendarTarget.minute%60).padStart(2,'0')
  sheet('管理来潮提醒','<p>'+esc(calendarTarget.name)+'</p><label>首日提醒时间<input type="time" required value="'+value+'"></label>'+btn('time','保存','primary')+btn('stop','关闭同步并移除未来日程','danger text'))
}
