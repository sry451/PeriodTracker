import {handle} from '../../pwa/service.mjs'
export async function onRequest({request,env}){
  try{return await handle(request,env.DB)}
  catch{return Response.json({error:'unavailable'},{status:503,headers:{'Cache-Control':'no-store'}})}
}
