// Passage · editable macOS mockups. The addresses and measurements are examples.
import { computeImageHash } from '@open-pencil/scene-graph/images'
import { readFileSync, writeFileSync, renameSync } from 'node:fs'
import { SceneGraph } from '@open-pencil/scene-graph'
import { parseSVGPath } from '@open-pencil/scene-graph/parse-path'
import { exportFigFile } from '@open-pencil/core/io/formats/fig'
import * as icons from 'lucide'

const graph = new SceneGraph()
const W=1200, H=800, S=262, A=54, M=W-S-2*A
const ink='#20242C', muted='#515B6F', secondary='#657391', blue='#255BE9', teal='#009C8D', edge='#D6DFEF', white='#FFFFFF'
const color = (hex, a=1) => {
  const [r,g,b]=hex.slice(1).match(/../g).map(v=>parseInt(v,16)/255)
  return {r,g,b,a}
}
const solid=(c,a=1)=>({type:'SOLID',color:color(c),opacity:a,visible:true})
const gradient=(c1,c2,a=1,b=1)=>({
  ...solid(c1),type:'GRADIENT_LINEAR',
  gradientTransform:{m00:0,m01:1,m02:0,m10:-1,m11:0,m12:1},
  gradientStops:[{position:0,color:color(c1,a)},{position:1,color:color(c2,b)}]
})
const stroke=(c,weight=1,align='INSIDE')=>({...solid(c),weight,align,cap:'ROUND',join:'ROUND'})
const shadow=(y=2,radius=6,a=.07)=>({type:'DROP_SHADOW',color:color('#152C50',a),offset:{x:0,y},radius,spread:0,visible:true})
const paint=c=>c?[typeof c==='string'?solid(c):c]:[]
function node(p,type,name,x,y,width,height,c,params={}){
  return graph.createNode(type,p.id,{name,x,y,width,height,fills:paint(c),...params})
}
const box=(p,name,x,y,w,h,c=null,r=0,border=null,effects=[])=>node(p,'FRAME',name,x,y,w,h,c,
  {cornerRadius:r,clipsContent:false,strokes:border?[stroke(border)]:[],strokeAlign:'INSIDE',effects})
const rect=(p,name,x,y,w,h,c,r=0)=>node(p,'RECTANGLE',name,x,y,w,h,c,{cornerRadius:r})
const dot=(p,name,cx,cy,d,c)=>node(p,'ELLIPSE',name,cx-d/2,cy-d/2,d,d,c)
const text=(p,t,x,y,w,h,size=14,weight=500,c=ink,align='LEFT',font=null,tracking=0)=>node(p,'TEXT',t,x,y,w,h,c,{
  text:t,fontSize:size,fontWeight:weight,fontFamily:font||'Noto Sans KR',letterSpacing:{value:tracking,unit:'PIXELS'},
  textAlignVertical:'CENTER',textAlignHorizontal:align,textAutoResize:'NONE'
})
function path(p,name,x,y,w,h,d,fill=null,line=null,thickness=1){
  const vectorNetwork=parseSVGPath(d)
  return node(p,'VECTOR',name,x,y,w,h,fill,{vectorNetwork,strokes:line?[stroke(line,thickness,'CENTER')]:[],
    strokeWeight:thickness,strokeAlign:'CENTER',strokeCap:'ROUND',strokeJoin:'ROUND'})
}
function iconData([type,v]){
  if(type==='path')return v.d.startsWith('m')?'M0 0 '+v.d:v.d
  if(type==='circle')return 'M'+(+v.cx-v.r)+' '+v.cy+'a'+v.r+' '+v.r+' 0 1 0 '+2*v.r+' 0a'+v.r+' '+v.r+' 0 1 0 '+(-2*v.r)+' 0Z'
  if(type==='line')return 'M'+v.x1+' '+v.y1+'L'+v.x2+' '+v.y2
  if(type==='polyline'||type==='polygon')return 'M'+v.points+(type==='polygon'?'Z':'')
  if(type!=='rect')throw Error(type)
  const x=+v.x,y=+v.y,r=+v.rx||0,w=+v.width,h=+v.height
  return 'M'+(x+r)+' '+y+'h'+(w-2*r)+'q'+r+' 0 '+r+' '+r+'v'+(h-2*r)+'q0 '+r+' '+(-r)+' '+r+'h'+(2*r-w)+'q'+(-r)+' 0 '+(-r)+' '+(-r)+'v'+(2*r-h)+'q0 '+(-r)+' '+r+' '+(-r)+'Z'
}
function icon(p,n,x,y,s,c=muted,weight=1.7,fill=null){
  const net=parseSVGPath(icons[n].map(iconData).join(' '))
  for(const v of [...net.vertices,...net.segments.flatMap(v=>[v.tangentStart,v.tangentEnd])]){
    v.x*=s/24; v.y*=s/24
  }
  return node(p,'VECTOR',n,x,y,s,s,fill,{vectorNetwork:net,strokes:[stroke(c,weight,'CENTER')],
    strokeWeight:weight,strokeAlign:'CENTER',strokeCap:'ROUND',strokeJoin:'ROUND'})
}
const wash = [
  [-150,-140,650,485,'#BCD9FA',.74,'#385D94',.48],
  [630,-255,680,470,'#DBC9F6',.54,'#624C91',.34],
  [810,570,630,590,'#BCEBE8',.45,'#237D8B',.24],
  [50,640,550,410,'#FFD8C6',.42,'#723E58',.22]
]
function blur(type,radius){
  return {type,radius,offset:{x:0,y:0},spread:0,color:color('#000000',0),visible:true}
}
function glass(p,name,x,y,w,h,r=18,a=.58,raised=false){
  const f=box(p,name,x,y,w,h,solid(white,a),r,null,
    [blur('BACKGROUND_BLUR',22),raised?shadow(8,28,.1):shadow(3,10,.044)])
  graph.updateNode(f.id,{strokes:[{...stroke(white),opacity:.94}]})
  return f
}
function symbol(p,x,y,w,fill,eyes) {
  const body='M32 1C49.5 1 62 12 62 30V39C62 46.2 58.2 50 51 50H45C42.8 50 41.5 49.1 40.5 47.3L37 41.3C36.1 39.8 34.8 39 33 39H31C29.2 39 27.9 39.8 27 41.3L23.5 47.3C22.5 49.1 21.2 50 19 50H13C5.8 50 2 46.2 2 39V30C2 12 14.5 1 32 1Z'
  const face='M17.5 21a4.5 4.5 0 0 1 9 0v7a4.5 4.5 0 0 1-9 0ZM37.5 21a4.5 4.5 0 0 1 9 0v7a4.5 4.5 0 0 1-9 0Z'
  const mark=box(p,'Passage  /  터널',x,y,w,w*52/64)
  for(const [key,shape,c] of [['실루엣',body,fill],['눈',face,eyes]]){
    const net=parseSVGPath(shape)
    for(const v of [...net.vertices,...net.segments.flatMap(t=>[t.tangentStart,t.tangentEnd])]){
      v.x*=w/64; v.y*=w/64
    }
    node(mark,'VECTOR',key,0,0,w,w*52/64,c,{vectorNetwork:net})
  }
}
function background(page,name){
  const f=box(page,name,0,0,W,H,'#F3F6FB',23)
  graph.updateNode(f.id,{clipsContent:true})
  for(const [x,y,w,h,c,a] of wash)
    node(f,'ELLIPSE','배경 빛  /  '+c,x,y,w,h,solid(c,a),{effects:[blur('FOREGROUND_BLUR',180)]})
  return f
}
function sidebar(frame,selected='',offline=false){
  const p=glass(frame,'사이드바',10,10,252,780,20,.62)
  ;['#FF6058','#FFBD44','#29C941'].forEach((c,i)=>dot(p,'창',20+20*i,19,12,c))
  ;[['PanelLeft',88],['ChevronLeft',184],['ChevronRight',216]].forEach(([n,x])=>icon(p,n,x,11,16,muted,1.35))
  symbol(p,15,63,28,ink,white)
  text(p,'Passage',50,57,126,33,19,700,ink)
  icon(p,'ListFilter',181,66,17,muted,1.4)
  icon(p,'Search',213,66,17,muted,1.4)
  ;[['SquarePlus','프로필 추가'],['ChartNoAxesColumn','사용량'],['History','연결 기록']].forEach(([n,t],i)=>{
    icon(p,n,20,113+i*40,17,ink,1.4)
    text(p,t,50,108+i*40,175,26,15,500)
  })
  ;[['즐겨찾기',251],['다른 프로필',396]].forEach(([label,y])=>{
    text(p,label,19,y,155,24,13,600,secondary)
    icon(p,label==='즐겨찾기'?'Star':'Plus',211,y+4,16,secondary,1.35)
  })
  ;[['Landmark','연구 캠퍼스',286],['House','홈 서버',326],['Building2','서울 사무실',431],
    ['CodeXml','개발 환경',471],['Warehouse','부산 지사',511],['FlaskConical','테스트 랩',551]].forEach(([n,t,y],i)=>{
    const row=!selected&&i===0?glass(p,t,12,y,228,36,12,.91):box(p,t,12,y,228,36)
    icon(row,n,9,9.5,17,i||selected?muted:blue,1.4)
    text(row,t,38,5,156,26,15,i||selected?500:600,i||selected?ink:blue)
    if(!i)dot(row,'연결됨',208,18,7,'#0DA477')
  })
  const t=selected==='Tailscale'?glass(p,'Tailscale',12,679,228,38,12,.91):box(p,'Tailscale',12,679,228,38)
  mesh(t,9,10,18,selected==='Tailscale'?blue:ink)
  text(t,'Tailscale',38,5,156,28,15,600,selected==='Tailscale'?blue:ink)
  dot(t,offline?'연결 해제됨':'연결됨',208,19,7,offline?secondary:'#0DA477')
  icon(p,'Settings',20,736,18,muted,1.5)
  text(p,'설정',50,731,133,28,15,500)
  icon(p,'RefreshCw',215,737,16,muted,1.4)
}
function shell(page,title,section='개요') {
  const f=background(page,title)
  sidebar(f)
  const h=box(f,'도구 막대',S,0,W-S,55)
  icon(h,'Network',29,19,17,muted,1.35)
  text(h,'프로필',54,14,54,26,14,500,muted)
  text(h,'/',112,14,12,26,14,400,secondary)
  text(h,'연구 캠퍼스',134,14,150,26,14,600)
  ;['Layers','SquareTerminal','PanelRight'].forEach((n,i)=>icon(h,n,818+37*i,19,17,muted,1.4))
  const header=box(f,'연결 제어',S+A,78,M,124)
  text(header,'연구 캠퍼스',0,0,154,43,28,700,ink,'LEFT',null,-.8)
  icon(header,'Star',135,12,20,'#E5A52C',1.45,'#FBC044')
  dot(header,'활성',5,63,8,'#13A87A')
  text(header,'연결됨',16,49,54,28,14,600,'#087558')
  dot(header,'·',72,64,3,'#8E9AB0')
  text(header,'01:24:08',85,49,78,28,14,500,muted)
  dot(header,'·',156,64,3,'#8E9AB0')
  text(header,'WireGuard',169,49,165,28,14,500,muted)
  const off=glass(header,'연결 해제',M-154,14,114,39,13,.8)
  icon(off,'Power',16,11,17,ink,1.55)
  text(off,'연결 해제',42,0,68,39,14,600)
  icon(header,'Ellipsis',M-22,23,20,ink,1.9)
  rect(header,'탭 경계',0,122,M,1,edge)
  ;[['개요',0,28],['라우팅',58,41],['연결 기록',129,60]].forEach(([label,x,w])=>{
    text(header,label,x-5,85,w+10,36,14,label===section?600:500,label===section?blue:muted,'CENTER')
    if(label===section)rect(header,'선택됨',x,121,w,2.5,blue,1.25)
  })
  return f
}
const typeLabel=text
const home=graph.getPages()[0]
if(process.argv.includes('--dashboard')) {
  graph.updateNode(home.id,{name:'01  홈'})
  dashboard(home)
  dashboard(graph.addPage('02  대역 비교'),true)
} else {
graph.updateNode(home.id,{name:'01  연결 개요'})
const main=shell(home,'Passage  /  연결 개요')
overview(main)
routePage()
importPage()
historyPage()
darkPage()
identityPage()
tailscalePage()
tailscalePage(true)
firstPage()
}
await finish()
async function finish(){
  const data=await exportFigFile(graph,{documentName:'Passage',renderHeadlessThumbnail:true})
  writeFileSync('../.work/Passage.fig',data)
  renameSync('../.work/Passage.fig',process.argv[2] || '../.work/Passage-generated.fig')
}
function overview(f){
  const route=glass(f,'연결 경로',S+A,228,M,146,21,.6)
  const pc=134,vpn=M/2,host=M-pc
  for (const [a,b] of [[pc+31,vpn-32],[vpn+32,host-31]]){
    rect(route,'터널',a,48,b-a,2,gradient('#94BAFA','#9CBFFB'),1)
    ;[.15,.5,.84].forEach((x,i)=>{
      if(i===1)dot(route,'신호',a+x*(b-a),49,16,solid(blue,.1))
      dot(route,'패킷',a+x*(b-a),49,i===1?7:4,i===1?blue:'#5F95EF')
    })
  }
  for(const [x,n,name,detail] of [[pc,'Laptop','이 Mac','Wi-Fi  ·  en0'],[vpn,'ShieldCheck','WireGuard','10.24.0.2'],[host,'Server','lab-backup','10.24.0.15']]){
    const active=x===vpn
    if(active)dot(route,'글로우',x,49,70,solid('#4785F8',.08))
    const bubble=box(route,name,x-26,23,52,52,active?gradient('#518BFF','#2053DB'):gradient('#FFFFFF','#F1F6FF'),26,
      active?'#6DA8FF':white,[shadow(3,9,.09),{...blur('GLASS',4),glass:{depth:6,refraction:.35,lightAngle:-55,lightIntensity:.46,dispersion:.08}}])
    icon(bubble,n,13,13,26,active?white:'#324565',1.8)
    text(route,name,x-105,84,210,24,15,600,ink,'CENTER')
    text(route,detail,x-105,108,210,22,13,500,muted,'CENTER')
  }
  const stats=box(f,'최근 1분 트래픽',S+A,403,M,188)
  text(stats,'실시간 트래픽',0,0,178,32,18,650)
  for (const [x,n,c,t] of [[434,'ArrowDown',blue,'24.8 Mbps'],[570,'ArrowUp',teal,'6.2 Mbps']]){
    icon(stats,n,x,8,16,c,2)
    text(stats,t,x+22,0,102,32,14,600,ink)
  }
  const range=glass(stats,'기간 선택',M-100,0,100,32,11,.72)
  text(range,'최근 1분',15,0,60,32,13,500)
  icon(range,'ChevronDown',71,9,14,muted,1.45)
  const cw=763,ch=104,top=55
  for(let i=0;i<3;i++){
    const y=top+ch*i/2
    rect(stats,'눈금',0,y,cw,1,solid('#BCCBE0',.52))
    text(stats,['40 Mbps','20 Mbps','0'][i],cw+4,y-12,63,23,11,500,secondary,'RIGHT')
  }
  const down=[9,11,10,12,17,15,23,25,21,22,14,12,12,10,8,11,12,11,16,15,20,24,23,28,36,30,31,26,20,23,17,18,15,10,11,9,12,16,14,18,25,20,21,17,16,20,21,23,32,34,28,26,22,19,16,18,16,19,26,22,24.8]
  const up=[2,3,3,4,4,5,7,5,5,4,3,3,4,3,2,3,4,3,4,5,4,5,4,6,9,8,10,6,6,7,5,5,4,4,3,4,3,4,5,4,7,5,6,5,4,6,5,7,8,11,10,8,9,6,6,4,5,4,6,7,6.2]
  for(const [values,c,label] of [[down,blue,'다운로드'],[up,teal,'업로드']]){
    const pts=values.map((v,i)=>[cw*i/(values.length-1),ch*(1-v/40)])
    let d='M0 '+pts[0][1]
    for(let i=1;i<pts.length;i++){
      const [x,y]=pts[i], [a,b]=pts[i-1], mid=(x+a)/2
      d+='C'+mid+' '+b+' '+mid+' '+y+' '+x+' '+y
    }
    path(stats,label+' 면적',0,top,cw,ch,d+'L'+cw+' '+ch+'H0Z',gradient(c,c,.16,0))
    path(stats,label,0,top,cw,ch,d,null,c,2.1)
    dot(stats,label+' 현재',cw,top+pts.at(-1)[1],10,white)
    dot(stats,label+' 현재',cw,top+pts.at(-1)[1],6.5,c)
  }
  ;['60초 전','45초 전','30초 전','15초 전','현재'].forEach((s,i)=>
    text(stats,s,i*cw/4-(i===0?0:i===4?72:36),166,72,20,12,500,secondary,i===0?'LEFT':i===4?'RIGHT':'CENTER'))
  const info=glass(f,'연결 정보',S+A,621,M,139,20,.64)
  for (const [i,n,k,v] of [[0,'Activity','응답 시간','18 ms'],[1,'Clock3','마지막 핸드셰이크','12초 전'],[2,'Route','라우팅 방식','분할 터널링']]){
    const x=26+268*i
    if(i)rect(info,'구분선',x-26,24,1,44,edge)
    icon(info,n,x,21,16,muted,1.5)
    text(info,k,x+23,16,203,25,13,500,muted)
    text(info,v,x,42,200,31,18,600)
  }
  rect(info,'구분선',24,86,M-48,1,edge)
  icon(info,'CircleCheck',26,104,17,'#058065',1.6)
  text(info,'VPN 서버에는 현재 네트워크로 직접 연결해요.',57,97,572,29,14,500,muted)
  text(info,'경로 보기',M-134,97,81,29,14,600,blue,'RIGHT')
  icon(info,'ChevronRight',M-43,104,16,blue,1.6)
}
function routePage(){
  const f=shell(graph.addPage('02  라우팅'),'Passage  /  라우팅','라우팅')
  const pane=glass(f,'라우팅 방식',S+A,228,M,94,19,.64)
  const badge=box(pane,'분할 터널링',23,24,46,46,'#E0EAFF',14)
  icon(badge,'Route',12,12,22,blue,1.8)
  text(pane,'분할 터널링',86,17,360,28,17,600)
  text(pane,'지정한 주소만 VPN을 통해 연결해요.',86,48,498,26,14,400,muted)
  const change=glass(pane,'방식 변경',M-109,29,85,36,11,.85)
  text(change,'변경',14,0,39,36,14,600)
  icon(change,'ChevronDown',54,10,16,muted,1.5)
  text(f,'연결 경로',S+A,350,200,36,18,600)
  icon(f,'Plus',W-A-95,360,16,blue,1.7)
  text(f,'경로 추가',W-A-75,349,75,36,14,600,blue,'CENTER')
  const list=glass(f,'주소별 경로',S+A,399,M,208,19,.66)
  ;[['대상 주소',24],['연결 방식',326],['설정',631]].forEach(([t,x])=>text(list,t,x,9,165,28,13,500,secondary))
  ;[
    ['10.24.0.0/16','ShieldCheck','WireGuard','프로필'],
    ['203.0.113.225/32','Wifi','직접 연결','자동 제외'],
    ['그 외 모든 주소','Globe2','직접 연결','기본 경로']
  ].forEach(([addr,n,method,source],i)=>{
    const y=46+i*54
    rect(list,'행 구분선',23,y,M-46,1,edge)
    text(list,addr,24,y+9,275,36,15,500)
    icon(list,n,326,y+18,18,i?muted:blue,1.5)
    text(list,method,356,y+9,200,36,14,500)
    text(list,source,631,y+9,105,36,14,500,muted)
    if(i<2)icon(list,i?'LockKeyhole':'Ellipsis',M-48,y+19,16,secondary,1.45)
  })
  text(f,'네트워크 전환',S+A,632,300,33,18,600)
  const automatic=glass(f,'VPN 서버 자동 제외',S+A,678,M,89,18,.64)
  icon(automatic,'RefreshCw',24,22,19,blue,1.7)
  text(automatic,'VPN 서버 자동 제외',58,16,350,29,15,600)
  text(automatic,'Wi-Fi나 핫스팟을 바꾸면 새 네트워크에 맞춰 서버 연결 경로를 갱신해요.',58,45,650,26,14,400,muted)
  toggle(automatic,M-71,31)
}
function toggle(p,x,y){
  const sw=box(p,'켜짐',x,y,45,26,gradient('#4482FD',blue),13)
  dot(sw,'손잡이',32,13,21,white)
}
function importPage(){
  const f=shell(graph.addPage('03  프로필 추가'),'Passage  /  프로필 추가')
  overview(f)
  node(f,'RECTANGLE','배경 흐림',0,0,W,H,solid('#1B2741',.19),{effects:[blur('BACKGROUND_BLUR',14)]})
  const modal=glass(f,'프로필 추가',311,101,578,598,26,.9,true)
  text(modal,'프로필 추가',31,25,350,38,23,700)
  icon(modal,'X',525,35,19,muted,1.7)
  text(modal,'WireGuard 설정 파일을 확인한 뒤 프로필을 저장하세요.',31,66,516,26,14,400,muted)
  const file=glass(modal,'선택한 설정 파일',30,112,518,75,16,.91)
  const glyph=box(file,'설정 파일',17,17,41,41,'#E1EBFF',12)
  icon(glyph,'FileKey2',10,10,21,blue,1.6)
  text(file,'home.conf',73,12,300,26,15,600)
  text(file,'WireGuard  ·  피어 1개',73,37,288,24,13,400,muted)
  text(file,'파일 변경',406,21,92,33,14,500,blue,'RIGHT')
  text(modal,'프로필 이름',31,210,250,26,14,600)
  const field=box(modal,'프로필 이름',30,244,518,46,white,12,'#CED8E8')
  text(field,'집 네트워크',16,0,400,46,15,500)
  ;[['VPN 서버','198.51.100.42:51820'],['VPN 주소','10.8.0.2/32'],['허용 IP','0.0.0.0/0']].forEach(([k,v],i)=>{
    text(modal,k,32,307+33*i,160,27,14,500,muted)
    text(modal,v,192,307+33*i,352,27,14,500,ink,'RIGHT')
  })
  const auto=box(modal,'자동 제외 제안',30,423,518,78,solid('#DBE9FF',.63),14)
  icon(auto,'Route',16,16,17,blue,1.5)
  text(auto,'VPN 서버 자동 제외',45,11,318,26,14,600)
  text(auto,'VPN 서버가 허용 IP에 포함돼 있어 직접 연결 경로를 추가해요.',45,37,438,26,13,400,muted)
  toggle(auto,455,14)
  rect(modal,'구분선',30,521,518,1,edge)
  text(modal,'취소',344,538,75,38,14,500,muted,'CENTER')
  const add=box(modal,'저장',430,538,118,39,ink,13)
  text(add,'프로필 저장',0,0,118,39,14,600,white,'CENTER')
}
function historyPage(){
  const f=shell(graph.addPage('04  연결 기록'),'Passage  /  연결 기록','연결 기록')
  text(f,'오늘',S+A,224,200,36,18,600)
  const filter=glass(f,'필터',W-A-108,226,108,32,11,.76)
  text(filter,'모든 기록',14,0,70,32,13,500)
  icon(filter,'ChevronDown',81,9,14,muted,1.45)
  const list=glass(f,'연결 기록',S+A,277,M,462,20,.6)
  const events=[
    ['15:42:11','ShieldCheck','연결 복구','새 네트워크에서 WireGuard 핸드셰이크를 확인했어요.'],
    ['15:42:10','Route','직접 연결 경로 갱신','VPN 서버 203.0.113.225에 새 Wi-Fi로 직접 연결했어요.'],
    ['15:42:08','Wifi','네트워크 변경','개인용 핫스팟에서 Wi-Fi로 전환했어요.'],
    ['14:59:32','ShieldCheck','연결 완료','lab-backup에 연결할 수 있어요.'],
    ['14:59:31','Power','연결 시작','연구 캠퍼스 프로필로 WireGuard 연결을 시작했어요.']
  ]
  events.forEach(([time,n,title,desc],i)=>{
    const y=i*90+6
    if(i)rect(list,'구분선',88,y,M-116,1,edge)
    const ok=n==='ShieldCheck',c=ok?'#0A795F':blue
    const tile=box(list,n,25,y+25,40,40,ok?'#D7F3EB':'#E6EEFF',13)
    icon(tile,n,10,10,20,c,1.6)
    text(list,title,88,y+16,470,28,16,600)
    text(list,desc,88,y+46,585,25,14,400,muted)
    text(list,time,M-136,y+18,108,24,13,500,muted,'RIGHT')
  })
}
function darkPage(){
  const f=shell(graph.addPage('05  다크 모드'),'Passage  /  연결 개요 · 다크')
  overview(f)
  const palette=new Map([[ink,'#F3F5FB'],[muted,'#BECADE'],[secondary,'#A9B7D1'],[blue,'#88B5FF'],[teal,'#57D7C7'],[edge,'#3F4759'],['#324565','#DAE7FA'],['#087558','#5DE1BA'],['#058065','#5DE1BA'],['#13A87A','#37D0A3'],['#0DA477','#37D0A3'],['#BCCBE0','#48546B'],['#F3F6FB','#151821'],['#94BAFA','#4669A1'],['#9CBFFB','#4669A1']])
  const hex=c=>'#'+[c.r,c.g,c.b].map(v=>Math.round(v*255).toString(16).padStart(2,'0')).join('').toUpperCase()
  const tint=c=>color(palette.get(hex(c))||hex(c),c.a)
  function apply(n){
    const ambient=wash.find(a=>n.name.endsWith(a[4]))
    if(ambient){graph.updateNode(n.id,{fills:[solid(ambient[6],ambient[7])]});return}
    const convert=(fill,isLine)=>{
      let v={...fill,color:tint(fill.color)}
      if(hex(fill.color)===white&&fill.type==='SOLID'){
        if(isLine&&n.type==='FRAME'){v.color=color('#BFCFED');v.opacity=.17}
        else if(n.type==='FRAME'){v.color=color(n.name==='연구 캠퍼스'?'#364057':'#232733');v.opacity*=.92}
        else if(n.name==='눈')v.color=color('#20242C')
        else if(n.type==='ELLIPSE')v.color=color('#1D2538')
      }
      if(fill.gradientStops)v.gradientStops=fill.gradientStops.map(({position,color:c})=>({position,color:hex(c)===white?color('#38465E'):hex(c)==='#F1F6FF'?color('#2C354B'):tint(c)}))
      return v
    }
    graph.updateNode(n.id,{fills:n.fills.map(x=>convert(x,false)),strokes:n.strokes.map(x=>convert(x,true))})
    for(const id of n.childIds)apply(graph.getNode(id))
  }
  apply(f)
}
function identityPage(){
  const f=background(graph.addPage('06  앱 아이콘'),'Passage  /  아이콘')
  const bytes=new Uint8Array(readFileSync('../assets/icon.png'))
  const imageHash=computeImageHash(bytes)
  graph.images.set(imageHash,bytes)
  const tile=(p,x,y,size)=>rect(p,'Passage  /  '+size+'px',x,y,size,size,{...solid(white),type:'IMAGE',imageHash,imageScaleMode:'FIT'})
  tile(f,60,132,500)
  text(f,'Passage',610,171,410,79,54,700,ink,'LEFT',null,-2)
  text(f,'WireGuard 클라이언트 · macOS',613,264,440,40,21,500,muted)
  const sizes=glass(f,'앱 아이콘',610,340,484,170,23,.55)
  for(const [x,size] of [[28,128],[187,64],[301,32],[399,16]])tile(sizes,x,85-size/2,size)
  const menu=glass(f,'메뉴 막대',610,532,484,86,22,.58)
  text(menu,'메뉴 막대',28,20,180,46,17,600)
  symbol(menu,256,28,36,ink,white)
  const dark=box(menu,'다크 모드',342,13,116,60,'#202737',15)
  symbol(dark,40,15,36,'#F3F6FB','#202737')
}
function mesh(p,x,y,size,c){
  for(let i=0;i<9;i++)dot(p,'기기',x+(i%3+.5)*size/3,y+(Math.floor(i/3)+.5)*size/3,size*.254,solid(c,[3,4,5,7].includes(i)?1:.3))
}
function tailscalePage(stopped=false){
  const f=background(graph.addPage(stopped?'08  Tailscale 연결 해제':'07  Tailscale'),'Passage  /  Tailscale')
  sidebar(f,'Tailscale',stopped)
  mesh(f,291,19,17,muted)
  text(f,'네트워크    /    Tailscale',318,14,290,26,14,500,muted)
  icon(f,'RefreshCw',1146,20,17,muted,1.55)
  text(f,'Tailscale',316,78,380,43,29,700)
  dot(f,'상태',321,141,8,stopped?secondary:'#13A87A')
  text(f,stopped?'연결 해제됨':'연결됨',332,127,97,28,14,600,stopped?muted:'#087558')
  text(f,'·    studio.ts.net',stopped?423:395,127,300,28,14,500,muted)
  const action=glass(f,'연결 제어',1032,92,114,39,13,.86)
  icon(action,'Power',stopped?29:16,11,17,ink,1.55)
  text(action,stopped?'연결':'연결 해제',stopped?55:42,0,68,39,14,600)
  const card=glass(f,'이 Mac',316,187,830,112,19,.66)
  const tile=box(card,'기기',24,27,58,58,gradient('#548FFF','#1F55D9'),19)
  icon(tile,'Laptop',14,14,30,white,1.7)
  text(card,'Studio MacBook',104,21,440,36,19,650)
  text(card,stopped?'연결을 시작하면 주소가 표시돼요.':'이 Mac    ·    100.81.20.10',104,58,500,29,14,500,muted)
  text(card,'Tailscale 열기',616,37,158,36,14,600,blue,'RIGHT')
  icon(card,'ArrowUpRight',780,47,17,blue)
  text(f,'기기',316,332,60,34,19,650)
  if(stopped){
    const pane=glass(f,'연결 대기',316,385,M,300,19)
    mesh(pane,M/2-23,73,46,muted)
    text(pane,'Tailscale 연결이 꺼져 있어요',0,146,M,36,20,600,ink,'CENTER')
    text(pane,'연결하면 같은 네트워크에 있는 기기를 볼 수 있어요.',0,188,M,26,15,400,muted,'CENTER')
    return
  }
  text(f,'온라인 3 / 4',370,333,150,34,14,500,muted)
  const field=glass(f,'기기 검색',931,331,215,34,12,.65)
  icon(field,'Search',12,9,16,muted,1.45)
  text(field,'이름 또는 IP 검색',39,3,160,28,14,400,secondary)
  const list=glass(f,'기기 목록',316,385,M,347,20,.63)
  ;[['HardDrive','studio-nas','Linux','100.88.12.7'],['Monitor','home-imac','macOS','100.87.22.3'],['Smartphone','phone','iOS','100.69.12.4'],['Server','lab-server','Linux','100.81.24.8']].forEach(([n,name,os,ip],i)=>{
    const y=7+i*83
    if(i)rect(list,'구분선',85,y,716,1,edge)
    const tile=box(list,name,24,y+21,41,41,'#E6EEFF',13)
    icon(tile,n,10,10,21,blue,1.5)
    text(list,name,85,y+13,265,31,16,600)
    text(list,os,85,y+44,212,25,13,400,muted)
    dot(list,'상태',365,y+41,7,i===3?secondary:'#13A87A')
    text(list,i===3?'오프라인':'온라인',380,y+26,96,30,14,500,i===3?muted:'#087558')
    text(list,ip,503,y+26,235,30,15,500,muted,'RIGHT')
    icon(list,'Copy',768,y+32,18,muted,1.5)
  })
}
function firstPage(){
  const f=background(graph.addPage('09  시작하기'),'Passage  /  시작하기')
  sidebar(f,'시작')
  const sb=graph.getNode(f.childIds.at(-1))
  for(const id of [...sb.childIds]){
    const child=graph.getNode(id)
    if(child.y>235&&child.y<640)graph.deleteNode(id)
  }
  text(sb,'프로필',21,251,182,27,13,600,secondary)
  text(sb,'저장된 프로필이 없어요.',21,290,212,30,14,400,muted)
  symbol(f,682,218,98,ink,white)
  text(f,'Passage 시작하기',316,328,M,50,30,700,ink,'CENTER')
  text(f,'WireGuard 설정 파일을 이곳에 놓거나 직접 선택하세요.',316,388,M,35,16,400,muted,'CENTER')
  const add=box(f,'프로필 추가',642,454,178,46,ink,15)
  icon(add,'Plus',31,14,18,white,1.7)
  text(add,'프로필 추가',60,0,116,46,16,600,white)
  text(f,'Tailscale 기기 보기  →',316,521,M,38,15,600,blue,'CENTER')
}

// Current workspace, kept separately from the nine earlier concept pages.
function dashboard(page,compare=false){
  const text=(p,t,x,y,w,h,size=14,weight=500,c=ink,align='LEFT')=>{
    const sizes={29:24,30:26,19:16,18:16,16:14,15:14,14:13,13:12}
    return typeLabel(p,t,x,y,w,h,t==="Passage"?18:sizes[size]||size,weight>=600?600:400,c,align,/^[ -~]+$/.test(t)?'Inter':'Noto Sans KR')
  }
  const title=compare?'대역 비교':'홈', f=background(page,'Passage  /  '+title)
  const p=glass(f,'사이드바',10,10,264,780,20,.62)
  const amber='#A35508', green='#087558', x0=322,w=830
  const rows=[
    ['Server','연구실','WireGuard',true,true],
    ['Grid','Tailscale','studio.ts.net',true,true],
    ['Shield','서울 사무실','L2TP/IPsec',false,false],
    ['Server','개발 환경','WireGuard',false,false],
    ['Server','홈 서버','WireGuard',false,false]
  ]
  function mark(parent,n,x,y,c){
    if(n==='Grid')mesh(parent,x,y,18,c)
    else icon(parent,n,x,y,18,c,1.55)
  }
  ;['#FF6058','#FFBD44','#29C941'].forEach((c,i)=>dot(p,'창',18+20*i,16,12,c))
  icon(p,'PanelLeft',89,8,16,muted,1.4)
  symbol(p,19,58,24,ink,white)
  text(p,'Passage',52,51,125,33,19,700)
  icon(p,'ListFilter',187,59,17,muted,1.45)
  icon(p,'Search',224,59,17,muted,1.45)
  ;[['SquarePlus','프로필 추가'],['House','홈'],['ChartNoAxesColumn','사용량'],['Layers','대역 비교'],['History','연결 기록']].forEach(([n,t],i)=>{
    const y=98+i*38,c=ink
    if(t===title)glass(p,'선택',12,y,240,36,7,.73)
    icon(p,n,22,y+9.5,17,muted,1.35)
    text(p,t,51,y+4,170,28,15,500,c)
  })
  text(p,'⌘O',184,102,52,28,14,450,muted,'RIGHT')
  ;[['즐겨찾기',308],['프로필',473]].forEach(([t,y],i)=>{
    text(p,t,20,y,180,25,13,600,secondary)
    icon(p,i?'Plus':'Star',228,y+5,15,secondary,1.4)
  })
  rows.forEach(([n,t,sub,on],i)=>{
    const y=i<2?350+i*52:505+(i-2)*52
    mark(p,n,22,y+15,muted)
    text(p,t,51,y+1,168,25,15,450)
    text(p,sub,51,y+24,165,21,12,450,muted)
    if(on)dot(p,'연결됨',237,y+24,7,teal)
  })
  icon(p,'Settings',22,737,18,muted,1.5)
  text(p,'설정',51,732,133,28,15)
  icon(f,'Network',301,18,17,muted,1.4)
  text(f,'네트워크    /    '+title,329,13,305,26,14,550,muted)
  icon(f,'RefreshCw',1149,18,17,muted,1.6)
  text(f,compare?title:'네트워크 개요',x0,74,402,43,29,700)
  if(!compare){
    const add=glass(f,'프로필 추가',1031,76,121,39,13,.79)
    icon(add,'Plus',15,11,17,blue)
    text(add,'프로필 추가',41,3,80,32,14,600)
    const summary=glass(f,'요약',x0,144,w,110,19)
    ;[['Layers','전체 프로필','5',blue],['CircleCheck','연결됨','2',green],['Blend','대역 겹침','2',amber]].forEach(([n,t,v,c],i)=>{
      const x=277*i
      if(i)rect(summary,'구분선',x,26,1,58,edge)
      icon(summary,n,x+25,23,17,c)
      text(summary,t,x+51,16,170,29,14,550,muted)
      text(summary,v,x+26,44,140,49,30,650,c)
      if(i===2)icon(summary,'ChevronRight',w-42,45,18,muted)
    })
    text(f,'내 프로필',x0,280,240,34,19,650)
    text(f,'연결된 프로필 우선',x0+580,284,244,29,14,500,muted,'RIGHT')
    const list=glass(f,'내 프로필',x0,332,w,412,19,.64)
    rows.forEach(([n,t,sub,on,star],i)=>{
      const y=6+i*80
      if(i)rect(list,'구분선',84,y,w-108,1,edge)
      rect(list,'아이콘',23,y+19,42,42,'#E5EDFF',13)
      mark(list,n,35,y+31,blue)
      text(list,t,84,y+13,260,30,16,500)
      text(list,sub,84,y+43,260,23,13,450,muted)
      text(list,['분할 터널링','기기 3대 온라인','macOS','분할 터널링','분할 터널링'][i],340,y+23,211,34,14,500,muted)
      dot(list,'상태',655,y+40,8,on?teal:'#98A0AF')
      text(list,on?'연결됨':'연결 안 됨',670,y+25,107,30,14,550,on?green:muted)
      icon(list,'ChevronRight',788,y+31,17,secondary)
    })
  }else{
    const picker=glass(f,'범위 선택',952,77,200,35,12,.58)
    glass(picker,'선택됨',3,3,89,29,9,.90)
    text(picker,'전체',3,2,89,30,14,600,ink,'CENTER')
    text(picker,'연결됨',93,2,103,30,14,500,muted,'CENTER')
    text(f,'프로필 간에 겹치는 대역 2개',x0,130,555,31,16,550,muted)
    ;[['연구실','10.24.0.0/16','개발 환경','10.24.64.0/18',.25,.25],['Tailscale','100.64.0.0/10','홈 서버','100.96.0.0/11',.5,.5]].forEach(([a,b,c,d,offset,scale],i)=>{
      const card=glass(f,'겹치는 구간 '+d,x0,184+i*198,w,178,19,.65)
      icon(card,'Blend',24,22,18,amber)
      text(card,d,53,12,399,36,18,650)
      text(card,'IPv4',710,17,92,27,13,600,secondary,'RIGHT')
      const x=378,width=425
      rect(card,'공통 범위',x+width*offset,61,width*scale,91,solid('#F4B259',.19),7)
      ;[[a,b,blue,0,1],[c,d,teal,offset,scale]].forEach(([name,cidr,col,off,part],j)=>{
        const cy=84+j*45
        dot(card,'표식',29,cy,8,col)
        text(card,name,43,cy-16,131,32,15,600)
        text(card,cidr,171,cy-16,200,32,14,500,muted)
        rect(card,'전체 구간',x,cy-5,width,10,solid('#A4B0C8',.22),5)
        rect(card,'주소 범위',x+off*width,cy-5,width*part,10,col,5)
      })
    })
    text(f,'비교한 대역',x0,584,300,34,18,650)
    const info=glass(f,'비교 범위',x0,635,w,116,18,.65)
    icon(info,'Info',24,22,17,muted)
    text(info,'WireGuard 허용 IP와 Tailscale 기본 대역을 비교해요.',53,14,720,35,15,500)
    text(info,'서울 사무실은 확인할 수 있는 경로가 없어 제외했어요.',53,47,732,33,14,450,muted)
    text(info,'프로필별 대역 보기',53,80,550,26,14,600,blue)
  }
}
