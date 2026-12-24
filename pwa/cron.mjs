import {tick} from './service.mjs'
export default {
  async scheduled(event,env){await tick(env.DB,env.SITE)}
}
