// Local-only review. Serve just the page renders, never arbitrary paths or VPN data.
import {createServer} from 'node:http'
import {readFile,stat} from 'node:fs/promises'
import {watchFile} from 'node:fs'
import {execFile} from 'node:child_process'
import {fileURLToPath} from 'node:url'
const root=fileURLToPath(new URL('.',import.meta.url))
const files=['Passage.png','Routes.png','Import.png','History.png','Dark.png','Icon.png','Tailscale.png','Offline.png','Start.png','Dashboard.png','Overlap.png']
let rendering=false, pending=false
function render(){
  if(rendering){ pending=true; return }
  rendering=true
  execFile('./render.sh',{cwd:root},(err,out,stderr)=>{
    if(err)console.error(stderr||err.message)
    else console.log(out)
    rendering=false
    if(pending){pending=false;render()}
  })
}
watchFile(root+'Passage.fig',{interval:1200},(current,prev)=>{
  if(current.size&&current.mtimeMs!==prev.mtimeMs) render()
})
watchFile(root+'Passage-Overview.fig',{interval:1200},(now,prev)=>{
  if(now.size && now.mtimeMs!==prev.mtimeMs)execFile('./render.sh',['overview'],{cwd:root},err=>{if(err)console.error(err.message)})
})
createServer(async(req,res)=>{
  const path=req.url.split('?')[0]
  res.setHeader('Cache-Control','no-store')
  try {
    if(path==='/'){res.setHeader('Content-Type','text/html; charset=utf-8');return res.end(await readFile(root+'index.html'))}
    if(path==='/versions'){
      res.setHeader('Content-Type','application/json')
      return res.end(JSON.stringify(await Promise.all(files.map(f=>stat(root+f).then(s=>s.mtimeMs).catch(()=>0)))))
    }
    if(files.includes(path.slice(1))){
      const bytes=await readFile(root+path.slice(1))
      res.setHeader('Content-Type','image/png')
      return res.end(bytes)
    }
  }catch{}
  res.writeHead(404).end()
}).listen(53219,'127.0.0.1',()=>console.log('http://127.0.0.1:53219/'))
