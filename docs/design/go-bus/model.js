// Three.js r180. Metric, Y-up with the nose along -X.
import * as T from 'three'
import {RoundedBoxGeometry} from 'three/examples/jsm/geometries/RoundedBoxGeometry.js'
import {mergeGeometries} from 'three/examples/jsm/utils/BufferGeometryUtils.js'
import {GLTFExporter} from 'three/examples/jsm/exporters/GLTFExporter.js'
import logoURL from '../../../Go Transit-Tracker/Assets.xcassets/Logos/Transit Operators/GO_Transit.imageset/GO_Transit.png'
const logoTexture=new T.TextureLoader().loadAsync(logoURL)
const white=0xf9f9f2,lime=0x92cc32,green=0x00773f,black=0x172025,glass=0x233744,steel=0xb9c5c8
function bus(double,texture){
 const h=double?4.16:3.55, body=new T.Group(), batches=new Map()
 function add(g,c,x,y,z,rx=0,ry=0,rz=0){
  if(g.index)g=g.toNonIndexed()
  g.deleteAttribute('uv')
  g.rotateX(rx).rotateY(ry).rotateZ(rz).translate(x,y,z)
  if(!batches.has(c))batches.set(c,[])
  batches.get(c).push(g)
 }
 function box(x,y,z,w,t,d,c,r=.025,tilt=0){
  add(r?new RoundedBoxGeometry(w,t,d,1,r):new T.BoxGeometry(w,t,d),c,x,y,z,0,0,tilt)
 }
 // Keep the original PNG proportions, negative space and colour on every face.
 const decal=new T.MeshBasicMaterial({map:texture,transparent:true,depthWrite:false})
 function logo(x,y,z,height,roof=false,flip=false){
  const plane=new T.PlaneGeometry(height*texture.image.width/texture.image.height,height)
  if(roof)plane.rotateZ(Math.PI/2).rotateX(-Math.PI/2)
  if(flip)plane.rotateY(Math.PI)
  const mark=new T.Mesh(plane,decal)
  mark.position.set(x,y,z)
  mark.name=roof?'GO roof':'GO side'
  body.add(mark)
 }
 box(0,.51,0,12.92,.48,2.5,black,.14)
 box(0,(h+.49)/2,0,12.9,h-.49,2.54,white,.24)
 box(.12,.98,0,12.67,1.02,2.556,green,.12)
 box(.21,h-.135,0,11.95,.29,2.52,lime,.13)
 box(.18,h-.025,0,11.96,.08,1.95,white,.04)
 for(const s of [-1,1]){
  const z=s*1.28
  // Tapered white waist through the two greens.
  for(let upper of [true,false]){
   let y=double?2.44:1.83
   let sh=new T.Shape();sh.moveTo(-3.45,y);sh.bezierCurveTo(-2.8,y+.27,-1,y+.32,1.5,y+.32)
   sh.lineTo(6.16,y+.32);sh.lineTo(6.16,y+1);sh.lineTo(-3.45,y+1)

   let g=new T.ShapeGeometry(sh,18)
   if(!upper)g.translate(0,-y,0).scale(1,-1,1).translate(0,y-.08,0)
   add(g,upper?lime:green,0,0,z)
  }
  const bands=double?[[3.365,.925,12.29,0],[1.675,.94,9.15,-1.16]]:[[2.67,1.31,12.18,.01]]
  for(let [y,t,w,x] of bands){
   box(x,y,z, w,t,.04,black,.02)
   const count=w>10?9:7,step=w/count
   for(let i=0;i<count;i++){
    const cx=x-w/2+step*(i+.5)
    box(cx,y,s*1.307,step-.055,t-.09,.02,glass,.01)
    box(cx,y+t*.34,s*1.32,step-.06,.075,.01,0x435761,0)
   }
  }
  logo(-4.31,double?2.51:1.75,s*1.325,double?.55:.38,false,s<0)
  if(s<0){
   box(-5.59,1.45,s*1.33,1.15,2.15,.055,black)
   for(let x of [-5.85,-5.32])box(x,1.51,s*1.37,.465,1.81,.035,glass)
  }
  for(const x of [-4.05,3.36,4.93]){
   for(const [radius,depth,color,offset] of [[.566,.32,black,1.154],[.385,.06,steel,1.315],[.29,.065,0x64727a,1.33],[.17,.08,steel,1.35]]){
    add(new T.CylinderGeometry(radius,radius,depth,28),color,x,.566,s*offset,Math.PI/2)
   }
   for(let i=0;i<8;i++)add(new T.CircleGeometry(.035,8),black,x+.226*Math.cos(i*.7854),.566+.226*Math.sin(i*.7854),s*1.368)
  }
  for(let i=0;i<6;i++)box(5.87,1.14+i*.098,z*1.005,.58,.047,.03,black,0)
  box(-6.25,2.64,s*1.402,.24,.095,.51,white)
  box(-6.2,2.43,s*1.598,.205,.49,.157,black,.072)
  box(6.468,.97,s*1.054,.06,.64,.159,0xbd3026)
 }
 // A curved front skin with rounded glazing corners. The crown falls away
 // at the pillars so the windscreen wraps around the front of the body.
 function fascia(y,height,width,radius,depth,color,bow=0){
  const vertices=[],indices=[]
  for(let j=0;j<=40;j++){
   const a=-1+j/20,z=a*width/2
   const edge=Math.max(0,Math.abs(z)-width/2+radius)
   const dy=height/2-radius+Math.sqrt(Math.max(0,radius*radius-edge*edge))
   const x=-6.453-depth-.168*(1-z*z/1.69)
   vertices.push(x,y-dy+bow*a*a,z,x,y+dy+bow*a*a,z)
   const i=j*2
   if(j)indices.push(i-2,i-1,i,i-1,i+1,i)
  }
  const g=new T.BufferGeometry()
  g.setAttribute('position',new T.Float32BufferAttribute(vertices,3))
  g.setIndex(indices);g.computeVertexNormals()
  add(g,color,0,0,0)
 }
 fascia((h+.44)/2,h-.44,2.49,.31,0,white)
 fascia(.495,.33,2.48,.12,.024,double?black:white)
 fascia(.53,.083,1.18,.04,.036,black)
 const windshield=double?1.755:1.92, height=double?1.46:1.63
 fascia(windshield,height,2.39,.19,.036,black,.065)
 fascia(windshield,height-.115,2.28,.16,.052,glass,.065)
 fascia(windshield+height*.345,.105,2.25,.045,.065,0x334b57,.065)
 if(double){
  fascia(3.408,1.19,2.28,.2,.03,black,-.044)
  fascia(3.411,1.075,2.17,.165,.047,glass,-.044)
  fascia(3.77,.11,2.09,.055,.059,0x405765,-.044)
 }else{
  fascia(1.94,1.55,.036,.015,.074,black)
 }
 const sign=double?2.66:3.045
 fascia(sign,double?.436:.534,double?2.385:1.84,.11,.079,black)
 fascia(sign,.282,double?2.12:1.68,.058,.09,0x253137)
 for(const side of [-1,1]){
  for(let j=0;j<2;j++){
   const z=side*(.785+j*.207),y=.852+j*.063,x=-6.65+.1*z*z
   for(const [r,c,dx] of [[.106,black,0],[.084,steel,-.012],[.055,0xfff4cb,-.021]]){
    add(new T.CylinderGeometry(r,r,.035,20),c,x+dx,y,z,0,0,Math.PI/2)
   }
  }
  box(-6.57,.98,side*1.13,.085,.079,.095,0xf59e38)
  box(-6.545,h-.155,side*.89,.07,.053,.139,0xffa331)
 }
 // Use the app logo on the white front panel too.
 const front=new T.Mesh(new T.PlaneGeometry(.566,.271).rotateY(-Math.PI/2),decal)
 front.position.set(-6.65,.847,0)
 front.name='GO front'
 body.add(front)
 box(6.443,h-.75,0,.05,.81,2.04,glass)
 box(6.445,1.25,0,.07,.85,1.75,black)
 for(let j=0;j<7;j++)box(6.49,1+j*.09,0,.03,.03,1.62,0x455054,0)
 for(const x of [-3.49,3.07]){
  box(x,h+.035,0,.91,.067,.69,0xbcc8c6)
  box(x,h+.074,0,.814,.044,.582,glass)
 }
 if(!double){
  box(.12,h+.126,0,3.47,.24,1.59,0xd8e0df,.119)
  for(let j=-7;j<=7;j++)box(.12+j*.176,h+.25,0,.081,.02,1.08,0x67757a,0)
 }
 logo(4.925,h+.023,0,.787,true)
 for(const [c,gs] of batches){
  const mesh=new T.Mesh(mergeGeometries(gs),new T.MeshStandardMaterial({color:c,side:T.DoubleSide,roughness:c===glass?.24:.58}))
  // Rake the coach windshield more steeply than the two-deck front.
  const pos=mesh.geometry.attributes.position
  for(let j=0;j<pos.count;j++){
   const x=pos.getX(j),y=pos.getY(j)
   pos.setX(j,x+Math.min(1,Math.max(0,(-x-4.6)/1.4))*Math.max(0,y-1)*(double?.055:.225))
  }
  mesh.geometry.computeVertexNormals()
  body.add(mesh)
 }
 return body
}
const renderer=new T.WebGLRenderer({alpha:true,antialias:true,preserveDrawingBuffer:true})
const scene=new T.Scene(),sun=new T.DirectionalLight(0xfffaf2,2)
sun.position.set(-6,11,5)
scene.add(sun,new T.HemisphereLight(0xffffff,0xc3cfd9,1.72))
window.make=async(double,kind)=>{
 const texture=await logoTexture
 texture.colorSpace=T.SRGBColorSpace
 const model=bus(double,texture)
 if(kind==='glb'){
  const data=await new GLTFExporter().parseAsync(model,{binary:true})
  return await new Promise(resolve=>{const f=new FileReader();f.onload=()=>resolve(f.result);f.readAsDataURL(new Blob([data]))})
 }
 scene.add(model)
 const face=kind==='front',top=kind!=='angle'&&!face,w=face?5:top?3.76:15,h=face?5:top?14.1:8.7
 const camera=new T.OrthographicCamera(-w/2,w/2,h/2,-h/2,.1,100)
 if(top){camera.position.set(kind==="marker"?-7:0,30,0);camera.up.set(-1,0,0);camera.lookAt(0,2,0)}
 else if(face){camera.position.set(-30,2.3,0);camera.lookAt(0,2.1,0)}
 else{camera.position.set(-18,12,21);camera.lookAt(0,2,0)}
 renderer.setSize(face?500:top?94:1050,face?500:top?353:609)
 renderer.render(scene,camera);scene.remove(model)
 return renderer.domElement.toDataURL()
}
