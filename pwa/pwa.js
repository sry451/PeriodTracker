let db,journalState={},prefs={},ready=false,refreshing=false,dirty=false
const token=()=>encode64(crypto.getRandomValues(new Uint8Array(32))).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'')
function transact(key,update){
  return new Promise((resolve,reject)=>{
    const tx=db.transaction('local',update?'readwrite':'readonly')
    const store=tx.objectStore('local'),req=store.get(key)
    let value
    req.onsuccess=()=>{
      value=req.result
      if(update){
        try{value=update(value);store.put(value,key)}
        catch(error){tx.abort();reject(error)}
      }
    }
    tx.oncomplete=()=>resolve(value)
    tx.onabort=()=>reject(tx.error||Error('保存失败'))
  })
}
async function saveState(state){
  journalState=await transact('journal',old=>{
    if((old?.raw||'')!==savedRaw)throw Error('stale')
    return state
  })
  navigator.storage?.persist?.().catch(()=>{})
}
async function setPrefs(changes){
  prefs=await transact('prefs',old=>({...old,...changes}))
}
async function bootPwa(){
  nav.hidden=true
  if('serviceWorker' in navigator)navigator.serviceWorker.register('/sw.js',{updateViaCache:'none'}).catch(()=>toast('离线缓存未就绪，请联网重试'))
  try{
    db=await new Promise((resolve,reject)=>{
      const req=indexedDB.open('jingji',1)
      req.onupgradeneeded=()=>req.result.createObjectStore('local')
      req.onsuccess=()=>resolve(req.result)
      req.onerror=()=>reject(req.error)
    })
    journalState=await transact('journal')
    if(!journalState){
      const old=localStorage.getItem(storeKey)
      journalState=await transact('journal',existing=>existing||JSON.parse(old||'{}'))
      if(old&&JSON.stringify(journalState)===old)localStorage.removeItem(storeKey)
    }
    prefs=await transact('prefs')||{}
    ready=true
    nav.hidden=false
    startJournal()
  }catch{
    main.innerHTML='<h2>无法打开本机存储</h2><p>请检查浏览器设置及可用空间后重新打开。</p>'
  }
}
function backupReminder(clear){
  if(clear){setPrefs({cloud:null,backup:null,reminded:null});return}
  if(!entries.length)return
  const last=prefs.backup||prefs.reminded
  if(!last)setPrefs({reminded:Date.now()})
  else if(Date.now()-last>30*day){
    setPrefs({reminded:Date.now()})
    setTimeout(()=>toast('建议在设置中导出备份，防止本机数据丢失'),2700)
  }
}
const help=s=>'<p class="copy">'+s+'</p>'
const action=(a,s)=>btn(a,s,'primary')
function reminders(){
  sheet('来潮提醒',help('日历订阅只上传未来六个月的预计首日。推送只上传通知地址和提前两天晚八点的提醒时间。由 Cloudflare 保存，关闭时删除。连续 210 天未更新将过期。')+
    row('ics','save','导出日历文件','仅本机 · 首日 09:00')+
    row('feed','calendar',prefs.feed?'查看私人订阅链接':'开启私人日历订阅')+
    (prefs.feed?row('noFeed','trash','停止日历订阅'):'')+
    row(prefs.push?'noPush':'push','bell',prefs.push?'关闭提前通知':'开启提前通知','iPhone 请先添加到主屏幕')+
    (prefs.pending?help('上次同步未完成，联网打开后重试。'):''))
}
function privacy(){
  sheet('数据保护与备份',help('记录保存在此设备。删除网页数据或更换设备可能丢失记录，请定期导出备份。')+
    (activeKey?row('lock','file','锁定记录本'):row('encrypt','file','设置记录本密码','同时加密本机记录和后续备份'))+
    row('backup','save','导出本机备份')+
    row('cloud','cycle','保存加密云备份','仅保存最新密文，上传后保留 365 天')+
    row('recover','file','用恢复码找回云备份')+
    (prefs.cloud?row('code','file','查看恢复码')+row('noCloud','trash','删除云备份'):''))
}
function encrypt(){
  sheet('设置记录本密码',help('重新打开时需要密码。忘记密码无法找回，已有的明文导出文件不会自动加密。')+
    '<form id="protect"><label>密码<input type="password" minlength="8" required autocomplete="new-password"></label><label>再次输入<input type="password" required autocomplete="new-password"></label><p role="alert"></p><button class="primary">加密保存</button></form>')
  const form=$('#protect')
  form.onsubmit=async e=>{
    e.preventDefault()
    const [a,b]=form.querySelectorAll('input'),err=form.querySelector('p')
    if(a.value!==b.value){err.textContent='两次密码不一致';return}
    form.querySelector('button').disabled=true
    try{
      const salt=crypto.getRandomValues(new Uint8Array(16))
      const source=await crypto.subtle.importKey('raw',new TextEncoder().encode(a.value),'PBKDF2',false,['deriveKey'])
      const key=await crypto.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt,iterations:210000},source,
        {name:'AES-GCM',length:256},false,['encrypt','decrypt'])
      if(form.isConnected&&modal.open)await persist('已加密记录本',{key,salt:encode64(salt)})
    }catch{err.textContent='无法完成加密';form.querySelector('button').disabled=false}
  }
}
async function api(path,key,body){
  const response=await fetch('/api/'+path,{
    method:body===undefined?'GET':body===null?'DELETE':'PUT',
    headers:{...(key?{Authorization:'Bearer '+key}:{}),'Content-Type':'application/json'},
    body:body==null?undefined:JSON.stringify(body),cache:'no-store',redirect:'error',credentials:'omit',signal:AbortSignal.timeout(15000)
  })
  if(!response.ok||!response.headers.get('Content-Type')?.includes('application/json'))throw Error('服务未连接，请联网后重试')
  return response.json()
}
function planned(push){
  return forecast().map(d=>new Date(year(d),month(d)-1,date(d)-(push?2:0),push?20:9).getTime()).filter(t=>t>Date.now())
}
function queueRefresh(){
  if(!ready||nav.hidden||(!prefs.feed&&!prefs.push))return
  dirty=true
  if(refreshing)return
  refreshing=true
  ;(async()=>{
    while(dirty){
      dirty=false
      const key=savedRaw
      const live=await transact('journal')
      if((live?.raw||'')!==key||nav.hidden)continue
      const config=await transact('prefs')
      for(const type of ['feed','push']){
        if(!config[type]||config[type]!==prefs[type])continue
        const times=planned(type==='push')
        if(JSON.stringify(times)===JSON.stringify(config[type+'Times'])&&!config.pending&&Date.now()-config[type+'At']<30*day)continue
        await api(type,config[type],{times,update:true})
        await setPrefs({[type+'Times']:times,[type+'At']:Date.now()})
      }
      if(prefs.pending)await setPrefs({pending:false})
    }
  })().catch(async()=>{await setPrefs({pending:true});toast('提醒未同步，联网打开后重试')}).finally(()=>{refreshing=false})
}
window.addEventListener('online',queueRefresh)
document.addEventListener('visibilitychange',()=>{if(!document.hidden)queueRefresh()})
function secretSheet(title,secret,link){
  sheet(title,help(link?'持有链接的人可以读取预测日期，请勿分享。若未自动打开日历，请复制到系统日历的「添加订阅日历」。刷新时间与提醒由系统控制。':'请分开保管恢复码和记录本密码，换设备恢复时两者都需要。')+
    '<textarea readonly rows="3">'+esc(secret)+'</textarea>'+
    (link?'<a class="primary" href="'+esc(secret.replace(/^https:/,'webcal:'))+'">在日历中订阅</a>':'')+btn('copy','复制','text'))
}
async function onlineAction(act){
  if(act==='copy'){await navigator.clipboard.write(modal.querySelector('textarea').value);toast('已复制');return}
  if(act==='feed'||act==='push'){
    const isPush=act==='push',times=planned(isPush)
    if(!times.length&&!prefs[act]){toast('暂无可提醒日期，请先补充记录');return}
    let subscription
    if(isPush){
      if(!('PushManager' in window)||!('Notification' in window)){toast('请先添加到主屏幕，并使用支持通知的系统');return}
      if(await Notification.requestPermission()!=='granted'){toast('未获通知权限');return}
      const {publicKey}=await api('key')
      const reg=await navigator.serviceWorker.ready
      subscription=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:decode64(publicKey)})
    }
    const key=prefs[act]||token()
    const result=await api(act,key,{times,endpoint:subscription?.endpoint})
    await setPrefs({[act]:key,[act+'Times']:times,[act+'At']:Date.now()})
    if(isPush)finish('已开启提前两天晚八点的通知')
    else secretSheet('私人日历订阅',location.origin+'/api/calendar/'+result.id+'.ics',true)
  }else if(act==='cloud'){
    if(!activeKey||!savedRaw){toast('请先设置记录本密码');return}
    const key=prefs.cloud||token()
    await api('cloud',key,{raw:savedRaw})
    await setPrefs({cloud:key,backup:Date.now()})
    secretSheet('已备份 · 保存恢复码',key)
  }else if(act==='getCloud'){
    const key=modal.querySelector('input').value.trim()
    if(!/^[\w-]{43}$/.test(key)){toast('恢复码格式不正确');return}
    const result=await api('cloud',key)
    if(modal.open)importRows(result.raw,true)
  }else if(act.startsWith('no')){
    const type=act.slice(2).toLowerCase()
    if(!prefs[type])return
    await api(type,prefs[type],null)
    await setPrefs({[type]:null,[type+'Times']:null})
    if(type==='push')await (await (await navigator.serviceWorker.ready).pushManager.getSubscription())?.unsubscribe()
    finish(type==='cloud'?'云备份已删除':'已停止提醒')
  }
}
let onlineBusy=false
function pwaAction(act){
  if(act==='reminders')reminders()
  else if(act==='privacy')privacy()
  else if(act==='encrypt')encrypt()
  else if(act==='install'&&/Android/i.test(navigator.userAgent))sheet('添加到主屏幕',
    help('打开浏览器菜单，选择「安装应用」或「添加到主屏幕」。安装网页版无需开启未知来源权限。')+
    '<h3>仅限单独安装 APK</h3>'+help('如果系统提示「允许安装未知来源应用」，请先核实安装包来源。仅为打开该文件的浏览器或文件管理器临时开启「允许来自此来源」，安装后关闭。来源不明的 APK 请取消安装。'))
  else if(act==='install')sheet('添加到主屏幕',help('在 iPhone Safari 中轻点「分享」→「添加到主屏幕」，开启「作为网页 App 打开」。首次请联网启动。')+help('主屏幕与浏览器的记录可能分开保存。已有记录请先导出备份，再从主屏幕打开并恢复。'))
  else if(act==='recover')sheet('恢复加密云备份','<label>恢复码<input autocomplete="off"></label>'+action('getCloud','读取备份'))
  else if(act==='code')secretSheet('云备份恢复码',prefs.cloud)
  else if(act==='backup'){setPrefs({backup:Date.now()});return false}
  else if(act==='clearOk'&&prefs.cloud){sheet('请先处理云备份',help('清除本机记录前，请保存恢复码并解除关联，或删除云备份。')+row('code','file','查看恢复码')+row('detach','file','仅解除本机关联')+row('noCloud','trash','删除云备份'));return true}
  else if(act==='detach'){setPrefs({cloud:null}).then(()=>finish('已解除本机关联'));return true}
  else if(act==='clearOk'&&(prefs.feed||prefs.push)){sheet('请先关闭在线提醒',help('避免清除记录后继续收到旧提醒。云备份可在数据保护中单独删除。')+action('reminders','管理提醒'));return true}
  else if(['copy','feed','push','cloud','getCloud','noFeed','noPush','noCloud'].includes(act)){
    if(!onlineBusy){
      onlineBusy=true
      onlineAction(act).catch(()=>toast('操作未完成，请检查网络、权限或恢复码')).finally(()=>{onlineBusy=false})
    }
  }else return false
  return true
}
