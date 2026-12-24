const ua=navigator.userAgent
const apple=/iPhone|iPad|iPod/i.test(ua)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1)
document.getElementById(apple?'ios':'android').checked=true
if(/MicroMessenger|QQ\/|Weibo|DingTalk|AliApp|Aweme/i.test(ua)){
  const tip=document.getElementById('tip')
  tip.textContent='请点右上角「···」，选择「在浏览器中打开」，用'+(apple?' Safari 添加到主屏幕。':'手机浏览器下载安装。')
  tip.hidden=false
}
const copy=document.getElementById('copy')
copy.hidden=false
copy.onclick=async()=>{
  const url=location.protocol==='file:'?'https://periodtracker-6c2.pages.dev/download/':location.origin+location.pathname
  const result=document.getElementById('result')
  try{
    await navigator.clipboard.writeText(url)
    result.textContent='链接已复制，可以发给朋友了'
  }catch{result.textContent=url}
}
