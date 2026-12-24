import {DatabaseSync} from 'node:sqlite'
import {readFileSync as read} from 'node:fs'
import assert from 'node:assert/strict'
import {handle,tick} from './service.mjs'
const sqlite=new DatabaseSync(':memory:')
sqlite.exec(read(new URL('schema.sql',import.meta.url),'utf8'))
const db={prepare(sql){
  const query=sqlite.prepare(sql)
  let a=[]
  return {bind(...args){a=args;return this},first:()=>query.get(...a),run:()=>query.run(...a),all:()=>({results:query.all(...a)})}
}}
const key='a'.repeat(43),site='https://example.org'
async function call(path,body,k=key){
  const headers={Authorization:'Bearer '+k}
  if(body)headers['Content-Length']=Buffer.byteLength(JSON.stringify(body))
  return handle(new Request(site+'/api/'+path,{headers,method:body===null?'DELETE':body?'PUT':'GET',body:body?JSON.stringify(body):undefined}),db)
}
const time=Date.now()+86400000
assert.equal((await call('feed',{times:[time]},'')).status,401)
const {id}=await (await call('feed',{times:[time]})).json()
const feed='calendar/'+id+'.ics'
assert.match(await (await call(feed)).text(),/BEGIN:VALARM/)
await call('feed',{times:[],update:true})
assert.doesNotMatch(await (await call(feed)).text(),/BEGIN:VEVENT/)
await call('feed',null)
assert.equal((await call(feed)).status,404)
assert.equal((await call('feed',{times:[],update:true})).status,404)
assert.equal((await call('cloud',{raw:'{"version":2}'})).status,400)
const raw=JSON.stringify({version:1,salt:'A'.repeat(24),box:'X'.repeat(56)})
assert.ok((await call('cloud',{raw})).ok)
assert.equal((await (await call('cloud')).json()).raw,raw)
assert.equal((await call('cloud',undefined,'b'.repeat(43))).status,404)
await call('cloud',null)
assert.equal((await call('cloud')).status,404)
assert.equal((await call('push',{times:[time],endpoint:'https://example.org/not-allowed'})).status,400)
const endpoint='https://web.push.apple.com/test-only'
assert.ok((await (await call('key')).json()).publicKey)
await call('push',{times:[time,Date.now()-100],endpoint})
let sent=0
const deliver=async to=>{assert.equal(to,endpoint);sent++;return 201}
await tick(db,site,deliver)
await tick(db,site,deliver)
assert.equal(sent,1)
assert.equal(sqlite.prepare('select due from items').get().due,time)
console.log('Calendar, backup isolation, validation, revocation and scheduled push tests passed')
