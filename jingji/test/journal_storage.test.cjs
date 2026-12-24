const assert = require('node:assert/strict')
const fs = require('node:fs')
const vm = require('node:vm')
const parseHistory = require('../preview/dates.js')
const src = fs.readFileSync(__dirname+'/../preview/storage.js','utf8')
const today=Date.UTC(2026,11,24)
const kinds=['月经开始','待确认','最后出血日','经量','疼痛','用药','就诊','备注']
const record={d:today,kind:kinds[0],note:'测试',gap:false}
const iso=d=>new Date(d).toISOString().slice(0,10)
function boot(state,native){
  const device=native?{read:()=>JSON.stringify(state),write:(raw,duration)=>{Object.assign(state,{raw,duration});return true}}:null
  const localStorage={getItem:()=>JSON.stringify(state),setItem:(_,v)=>Object.assign(state,JSON.parse(v))}
  const ctx=vm.createContext({window:{JournalAndroid:device},localStorage,crypto,atob,btoa,TextEncoder,TextDecoder,
    parseHistory,today,kinds,iso,entries:[],duration:7,show(){},finish(){}})
  vm.runInContext(src+'\nstartJournal()',ctx)
  return ctx
}
async function test(){
  for(const native of [true,false]){
    const state={}
    let ctx=boot(state,native)
    assert.equal(ctx.entries.length,0)
    ctx.entries.push(record)
    ctx.duration=180
    await ctx.persist('保存')
    ctx=boot(state,native)
    assert.deepEqual(ctx.entries,[record])
    assert.equal(ctx.duration,180)
    ctx.entries=[]
    await ctx.persist('清除',null,true)
    assert.equal(boot(state,native).entries.length,0)
  }
  const ctx=boot({raw:JSON.stringify({version:2,entries:[{...record,date:iso(today)}]})},true)
  assert.deepEqual(ctx.entries,[record])
  const salt=crypto.getRandomValues(new Uint8Array(16))
  const key=await crypto.subtle.importKey('raw',new TextEncoder().encode('test-password'),'PBKDF2',false,['deriveKey'])
  const aes=await crypto.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt,iterations:210000},key,{name:'AES-GCM',length:256},false,['encrypt'])
  const file=JSON.parse(await ctx.encodeJournal({key:aes,salt:ctx.encode64(salt)}))
  assert.equal(file.version,1)
  const restored=await ctx.unlock(file,'test-password')
  assert.deepEqual(parseHistory(restored.data,today,kinds,true).rows,[record])
  await assert.rejects(ctx.unlock(file,'wrong-password'))
  console.log('Empty state, write, reload, erase, version 2 and encrypted round-trip passed')
}
test().catch(e=>{console.error(e);process.exitCode=1})
