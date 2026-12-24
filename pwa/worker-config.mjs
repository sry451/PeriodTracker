import {writeFileSync} from 'node:fs'
const [id,site]=process.argv.slice(2)
if(!/^[0-9a-f-]{36}$/.test(id)||!/^https:\/\/[a-z0-9-]+\.pages\.dev$/.test(site))throw Error('Expected D1 UUID and HTTPS Pages origin')
writeFileSync(new URL('worker.local.json',import.meta.url),JSON.stringify({
  name:'periodtracker-reminders',main:'cron.mjs',compatibility_date:'2025-09-01',
  workers_dev:false,preview_urls:false,observability:{enabled:false},
  triggers:{crons:['*/5 * * * *']},vars:{SITE:site},
  d1_databases:[{binding:'DB',database_name:'periodtracker',database_id:id}]
},null,2))
