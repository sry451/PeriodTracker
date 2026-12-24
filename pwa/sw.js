const cacheName='jingji-__VERSION__'
const files=__FILES__.map(f=>f==='/index.html'?'/':f)
self.addEventListener('install',event=>event.waitUntil(
  caches.open(cacheName).then(c=>c.addAll(files.map(path=>new Request(path,{cache:'reload'}))))
))
self.addEventListener('activate',event=>event.waitUntil((async()=>{
  for(const key of await caches.keys())if(key.startsWith('jingji-')&&key!==cacheName)await caches.delete(key)
  await clients.claim()
})()))
self.addEventListener('fetch',event=>{
  const url=new URL(event.request.url)
  if(event.request.method!=='GET'||url.origin!==location.origin||url.pathname.startsWith('/api/'))return
  const key=url.pathname==='/index.html'?'/':url.pathname
  if(files.includes(key))event.respondWith(caches.open(cacheName).then(async cache=>
    (await cache.match(key))||fetch(event.request)))
})
self.addEventListener('push',event=>event.waitUntil(self.registration.showNotification('日程提醒',{
  body:'请查看你的私人日历。',tag:'period-reminder',icon:'/icon-192.png'
})))
self.addEventListener('notificationclick',event=>{
  event.notification.close()
  event.waitUntil(clients.matchAll({type:'window'}).then(list=>list.length?list[0].focus():clients.openWindow('/')))
})
