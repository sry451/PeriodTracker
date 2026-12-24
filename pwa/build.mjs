import {readFileSync as read,writeFileSync as write,mkdirSync,copyFileSync as copy,readdirSync,rmSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('..',import.meta.url)))
const src='jingji/preview/'
rmSync('dist',{recursive:true,force:true})
mkdirSync('dist')
for(const f of ['dates.js','motion.css']) copy(src+f,'dist/'+f)
for(const n of [192,512]) copy('jingji/web/icons/Icon-'+n+'.png','dist/icon-'+n+'.png')
for(const f of ['manifest.webmanifest','pwa.js'])copy('pwa/'+f,'dist/'+f)
function patch(file,pairs){
  let s=read(src+file,'utf8')
  for(const [a,b] of pairs){
    if(s.split(a).length!==2)throw Error('Review integration: '+a)
    s=s.replace(a,()=>b)
  }
  return s
}
// Keep all changes in the web build, leaving the Android assets untouched.
const html=patch('index.html',[
  ['<title>',`<link rel="manifest" href="/manifest.webmanifest">
<link rel="icon" href="/icon-192.png"><link rel="apple-touch-icon" href="/icon-192.png">
<meta name="apple-mobile-web-app-capable" content="yes">
<title>`],
  ["<script src=\"storage.js\"></script>",'<script src="storage.js"></script><script src="pwa.js"></script>'],
  ["row('ics','bell','来潮提醒')","row('reminders','bell','来潮提醒')"],
  ["row('clear','trash'","row('privacy','file','数据保护与备份')+row('install','save','添加到主屏幕')+row('clear','trash'"],
  ["switch(act){","if(pwaAction(act))return\nswitch(act){"],
  ['startJournal()','bootPwa()'],
  ["function toast(s){","function toast(s){if(modal.open){let info=modal.querySelector('.pwa-status');if(!info){info=document.createElement('p');info.className='pwa-status';info.setAttribute('role','status');modal.append(info)}info.textContent=s;info.scrollIntoView({block:'nearest'});return}"],
  ['type=\'file\';input.accept=act===\'restore\'?\'.jingji\':\'.txt\'',"type='file';if(act!=='restore')input.accept='.txt,text/plain'"]
])
const page=html.replace(/<script>\n([\s\S]*?)<\/script>/,(_,script)=>{
  write('dist/app.js',script);return '<script src="app.js"></script>'
})
write('dist/index.html',page)
write('dist/storage.js',patch('storage.js',[
 ['const device = window.JournalAndroid','const device = null'],
 ["localStorage.getItem(storeKey)||'{}'",'JSON.stringify(journalState)'],
 ["localStorage.setItem(storeKey,JSON.stringify({raw,duration}))","await saveState({raw,duration})"],
 ["if(!device)return","if(!device){queueRefresh();return}"],
 ["finish(message)","finish(message);backupReminder(clear)"]
]))
const files=readdirSync('dist').sort()
const hash=createHash('sha256').update(read('pwa/sw.js'))
for(const f of files)hash.update(f).update(read('dist/'+f))
write('dist/sw.js',read('pwa/sw.js','utf8').replace('__VERSION__',hash.digest('hex').slice(0,16)).replace('__FILES__',JSON.stringify(files.map(f=>'/'+f))))
copy('pwa/headers','dist/_headers')
write('dist/_routes.json',JSON.stringify({version:1,include:['/api/*'],exclude:[]}))
console.log('Published assets:',files.join(', '),'sw.js')
// Do not precache the guide or APK when installing the journal.
await import('./download.mjs')
