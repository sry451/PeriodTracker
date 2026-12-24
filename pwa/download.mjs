import {copyFileSync,existsSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {runInNewContext} from 'node:vm'

const version='0.1.4'
const sha='54cf9d0211781bb61cd8e216975bea24ce23f903bd6ba84d6e0198e02d1f7566'
const name='jingji-'+version+'.apk'
const release='https://github.com/sry451/PeriodTracker/releases/download/v'+version+'/'+name
const local='jingji/build/offline/'+name
async function fromRelease(){
  const response=await fetch(release,{signal:AbortSignal.timeout(120000)})
  if(!response.ok)throw Error('APK download failed: '+response.status)
  return Buffer.from(await response.arrayBuffer())
}
const apk=existsSync(local)?readFileSync(local):await fromRelease()
if(createHash('sha256').update(apk).digest('hex')!==sha)throw Error('APK checksum mismatch')
const out='dist/download/'
mkdirSync(out,{recursive:true})
writeFileSync(out+name,apk)
for(const file of ['guide.css','guide.js','qr.png'])copyFileSync('pwa/download/'+file,out+file)
copyFileSync('dist/icon-192.png',out+'icon.png')
// Render the existing illustration once, without loading the journal on the download page.
const source=readFileSync('jingji/preview/index.html','utf8')
const art=source.match(/function landscape\(\)\{[\s\S]*?\n\}(?=\nconst art=landscape)/)
if(!art)throw Error('Missing landscape illustration')
const svg=runInNewContext(art[0]+'\nlandscape()',{}, {timeout:1000})
const page=readFileSync('pwa/download/index.html','utf8')
  .replace('__ART__',()=>svg).replace('__VERSION__',version)
  .replace('__SIZE__',String(Math.round(apk.length/1024))).replace('__FILE__',name)
  .replace('__SHA__',sha).replace('__RELEASE__',release)
  .replaceAll('__SITE__','https://periodtracker-6c2.pages.dev/')
writeFileSync(out+'index.html',page)
console.log('Download page ready:',name,sha)
