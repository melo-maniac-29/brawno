// The hair, head coverings, beards, glasses and hearing aid of the avatar, worked out over the head of the
// standing figure. See README.md.
import * as THREE from 'three'
export type V=[number,number,number]
export interface Body{points:number[];normals:number[];tri:number[]}
const {sin,cos,abs,min,max,hypot,PI,atan2,floor,sqrt,exp}=Math
const clamp=(x:number,a=0,b=1)=>min(b,max(a,x)),S=(a:number,b:number,x:number)=>{const t=clamp((x-a)/(b-a));return t*t*(3-2*t)},mix=(a:number,b:number,t:number)=>a+(b-a)*t
const hash=(x:number,y:number,z:number)=>{let h=(x*374761393+y*668265263+z*2147483647)|0;h=(h^(h>>>13))*1274126177|0;return((h^(h>>>16))>>>0)/4294967295}
export function noise(x:number,y:number,z=0){const X=floor(x),Y=floor(y),Z=floor(z),f=(t:number)=>t*t*(3-2*t),u=f(x-X),v=f(y-Y),w=f(z-Z),h=(i:number,j:number,k:number)=>hash(X+i,Y+j,Z+k);return mix(mix(mix(h(0,0,0),h(1,0,0),u),mix(h(0,1,0),h(1,1,0),u),v),mix(mix(h(0,0,1),h(1,0,1),u),mix(h(0,1,1),h(1,1,1),u),v),w)*2-1}
export function cells(x:number,y:number,z:number){let d=9;const X=floor(x),Y=floor(y),Z=floor(z);for(let i=-1;i<2;i++)for(let j=-1;j<2;j++)for(let k=-1;k<2;k++){const a=X+i,b=Y+j,c=Z+k;d=min(d,hypot(a+hash(a,b,c)-x,b+hash(b,c,a+7)-y,c+hash(c,a,b+13)-z))}return d}
const line=(t:[number,number][],a:number)=>{a=abs(a);for(let i=1;i<t.length;i++)if(a<=t[i][0]){const[p,q]=[t[i-1],t[i]],u=(a-p[0])/(q[0]-p[0]);return mix(p[1],q[1],u*u*(3-2*u))}return t.at(-1)![1]}
const NA=420,NE=300,E0=-1.35,E1=PI/2,GA=210,GE=150
export class Head{
 c:V;near:Float32Array;far:Float32Array;p:Float32Array
 constructor(readonly b:Body){const p=b.points;let top=-9;for(let i=1;i<p.length;i+=3)top=max(top,p[i]);let x=0,z0=9,z1=-9,n=0;for(let i=0;i<p.length;i+=3)if(abs(p[i+1]-top+.05)<.03){x+=p[i];n++;z0=min(z0,p[i+2]);z1=max(z1,p[i+2])}
  this.c=[x/n,top-.095,(z0+z1)/2];this.p=new Float32Array(p.length);for(let i=0;i<p.length;i++)this.p[i]=p[i]-this.c[i%3]
  const T:number[]=[];const q=this.p,t=b.tri;for(let i=0;i<t.length;i+=3)if(q[3*t[i]+1]>-.36&&abs(q[3*t[i]])<.3)T.push(t[i],t[i+1],t[i+2])
  this.near=new Float32Array(GA*GE);this.far=new Float32Array(GA*GE)
  for(let e=0;e<GE;e++)for(let a=0;a<GA;a++){const az=a/GA*2*PI-PI,el=mix(E0,E1,e/(GE-1)),d=[cos(el)*sin(az),sin(el),cos(el)*cos(az)];let r0=9,r1=0
   for(let i=0;i<T.length;i+=3){const A=3*T[i],B=3*T[i+1],C=3*T[i+2],e1x=q[B]-q[A],e1y=q[B+1]-q[A+1],e1z=q[B+2]-q[A+2],e2x=q[C]-q[A],e2y=q[C+1]-q[A+1],e2z=q[C+2]-q[A+2],px=d[1]*e2z-d[2]*e2y,py=d[2]*e2x-d[0]*e2z,pz=d[0]*e2y-d[1]*e2x,det=e1x*px+e1y*py+e1z*pz;if(abs(det)<1e-12)continue;const u=-(q[A]*px+q[A+1]*py+q[A+2]*pz)/det;if(u<-1e-4||u>1.0001)continue;const qx=-q[A+1]*e1z+q[A+2]*e1y,qy=-q[A+2]*e1x+q[A]*e1z,qz=-q[A]*e1y+q[A+1]*e1x,v=(d[0]*qx+d[1]*qy+d[2]*qz)/det;if(v<-1e-4||u+v>1.0001)continue;const r=(e2x*qx+e2y*qy+e2z*qz)/det;if(r>.01){r0=min(r0,r);r1=max(r1,r)}}
   this.near[e*GA+a]=r0>8?.1:r0;this.far[e*GA+a]=r1||.1}
 }
 at(g:Float32Array,az:number,el:number){const x=((az+PI)/(2*PI)*GA%GA+GA)%GA,y=clamp((el-E0)/(E1-E0))*(GE-1),X=floor(x),Y=min(GE-2,floor(y)),u=x-X,v=y-Y,q=(i:number,j:number)=>g[(Y+j)*GA+(X+i)%GA];return mix(mix(q(0,0),q(1,0),u),mix(q(0,1),q(1,1),u),v)}
 /** A closed surface around the head: `f` gives the distance from the centre, or null where there is none. */
 shell(f:(o:{az:number,el:number,deg:number,d:V,r:number,far:number,x:number,y:number,z:number})=>number|null){
  const P=new Float32Array((NA+1)*NE*3),ok=new Uint8Array((NA+1)*NE)
  for(let e=0;e<NE;e++)for(let a=0;a<=NA;a++){const az=a/NA*2*PI-PI,el=mix(E0,E1-1e-3,e/(NE-1)),d:V=[cos(el)*sin(az),sin(el),cos(el)*cos(az)],r=this.at(this.near,az,el),k=e*(NA+1)+a,R=f({az,el,deg:az*180/PI,d,r,far:this.at(this.far,az,el),x:d[0]*r,y:d[1]*r,z:d[2]*r});ok[k]=R==null?0:1;const q=R??r*.97;P[3*k]=d[0]*q;P[3*k+1]=d[1]*q;P[3*k+2]=d[2]*q}
  const I:number[]=[];for(let e=0;e<NE-1;e++)for(let a=0;a<NA;a++){const i=e*(NA+1)+a,j=i+NA+1;if(ok[i]||ok[i+1]||ok[j])I.push(i,i+1,j);if(ok[i+1]||ok[j]||ok[j+1])I.push(i+1,j+1,j)}
  const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.BufferAttribute(P,3));g.setIndex(I);g.computeVertexNormals()
  const n=g.getAttribute('normal');for(let e=0;e<NE;e++){const i=e*(NA+1),j=i+NA,x=n.getX(i)+n.getX(j),y=n.getY(i)+n.getY(j),z=n.getZ(i)+n.getZ(j),l=hypot(x,y,z)||1;n.setXYZ(i,x/l,y/l,z/l);n.setXYZ(j,x/l,y/l,z/l)}
  return g}
 /** The body, or a smoothed coat over it. */
 skin(off=0,smooth=0,low=-.62){const t=this.b.tri,I:number[]=[],p=this.p.slice();for(let i=0;i<t.length;i+=3)if(p[3*t[i]+1]>low&&(off==0||p[3*t[i]+1]<-.06))I.push(t[i],t[i+1],t[i+2])
  const n=p.length/3,q=new Float32Array(p.length),c=new Float32Array(n);for(let k=0;k<smooth;k++){q.fill(0);c.fill(0);for(let i=0;i<I.length;i+=3)for(let j=0;j<3;j++){const a=I[i+j];for(let m=1;m<3;m++){const b=I[i+(j+m)%3];for(let o=0;o<3;o++)q[3*a+o]+=p[3*b+o];c[a]++}}for(let a=0;a<n;a++)if(c[a])for(let o=0;o<3;o++)p[3*a+o]=q[3*a+o]/c[a]}
  const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.BufferAttribute(p,3));g.setIndex(I);g.computeVertexNormals()
  if(off){const N=g.getAttribute('normal').array as Float32Array;for(let i=0;i<p.length;i++)p[i]+=N[i]*off;g.computeVertexNormals()}return g}
}
/** Hairlines: degrees from the front, and the height there in metres from the middle of the head. */
export const LINE:Record<string,[number,number][]>={
 soft:[[0,.052],[30,.05],[48,.036],[62,.02],[72,-.012],[80,-.022],[86,-.004],[96,.012],[112,.0],[126,-.05],[150,-.078],[180,-.08]],
 back:[[0,.066],[22,.066],[38,.074],[52,.05],[64,.02],[74,-.014],[81,-.022],[87,-.002],[97,.012],[112,.0],[126,-.05],[150,-.074],[180,-.076]],
 bald:[[0,.2],[60,.2],[74,.03],[80,-.02],[86,-.002],[97,.012],[112,.0],[126,-.05],[150,-.074],[180,-.076]],
}
export const hair:Record<string,(h:Head)=>THREE.BufferGeometry[]>={}
const strand=(u:number,v:number,k=1)=>noise(u*46,v*3,1)*.0016*k+noise(u*19,v*2.2,5)*.0032*k+noise(u*100,v*5,3)*.0007*k
type O=Parameters<Parameters<Head['shell']>[0]>[0]
// Direction of combing: from a crown a little behind the top, or from the brow backwards.
const crown=(o:O)=>{const y=o.d[1],z=o.d[2]+.35;return{u:atan2(o.d[0],z*.9),v:Math.acos(clamp(y/hypot(o.d[0],y,z),-1,1))}}
const swept=(o:O)=>({u:o.x*13,v:o.z*9})
const cap=(h:Head,ln:[number,number][],T:(o:O,k:number)=>number,tex:(o:O)=>number)=>[h.shell(o=>{const k=o.y-line(ln,o.deg);if(k<-.004)return null;const t=T(o,k)*S(-.001,.011,k)-.0025*(1-S(-.001,.004,k));return o.r+t+(t>.001?tex(o)*S(0,.012,k):0)})]
const k0=(o:O)=>o.y-line(LINE.back,o.deg)
hair.buzz=h=>cap(h,LINE.soft,()=>.0032,o=>noise(o.x*900,o.y*900,o.z*900)*.0004)
hair.short=h=>cap(h,LINE.back,(o,k)=>mix(.0035,.021,S(.0,.045,k)*S(-.01,.07,o.y)),o=>{const c=swept(o);return strand(c.u*.7+o.z*4,c.v+o.x*5,1.0)*S(.0,.05,k0(o))})
hair.fade=h=>cap(h,LINE.back,(o,k)=>mix(.0016,.03,S(.028,.07,o.y))+.012*S(.045,.09,o.y)*S(-.02,.07,o.z),o=>{const c=swept(o);return strand(c.u*.55,c.v,1.3)*S(.02,.05,o.y)+noise(o.x*900,o.y*900,o.z*900)*.0003})
hair.side=h=>cap(h,LINE.back,(o,k)=>{const p=o.x-.034;return mix(.005,.02,S(.0,.07,o.y))+.016*S(.03,.08,o.y)*S(.0,-.05,p)*S(-.1,.05,o.z)-.012*exp(-p*p/.000012)*S(.03,.05,o.y)*S(-.05,.02,o.z)},o=>strand(o.z*9+o.y*3,o.x*8,1.2))
hair.receding=h=>cap(h,[[0,.09],[16,.088],[34,.099],[50,.07],[62,.03],[74,-.014],[81,-.022],[87,-.002],[97,.012],[112,.0],[126,-.05],[150,-.074],[180,-.076]],(o,k)=>mix(.0055,.009,S(0,.09,o.y)),o=>{const c=crown(o);return strand(c.u,c.v,.8)})
hair.ring=h=>cap(h,LINE.bald,(o,k)=>.012*S(.075,.035,o.y),o=>{const c=crown(o);return strand(c.u*1.1,c.v,.9)}).map(g=>g)
hair.curls=h=>cap(h,LINE.soft,(o,k)=>mix(.012,.034,S(-.0,.08,o.y)),o=>{const s=62;return .009*(.72-cells(o.x*s,o.y*s,o.z*s))+.0016*noise(o.x*300,o.y*300,o.z*300)})
hair.afro=h=>[h.shell(o=>{const k=o.y-line(LINE.soft,o.deg)-.0;if(k<-.004)return null;const R=.142+.012*o.d[1]-.012*S(20,70,90-abs(o.deg))*S(.6,-.1,o.d[1]),t=S(-.002,.024,k),s=95;return mix(o.r-.002,max(o.r+.01,R),sqrt(t))+(.0055*(.7-cells(o.d[0]*s*.14,o.d[1]*s*.14,o.d[2]*s*.14)))*t})]
const rows=(o:O,n:number)=>{const c={u:atan2(o.x,.1-0*o.z)*1.0,v:o.z};const f=(c.u*n+100)%1;return abs(f-.5)*2}
hair.cornrows=h=>cap(h,LINE.back,()=>.0025,o=>{const u=(atan2(o.x,max(.02,o.y+.05))*4.6+50)%1,b=sqrt(max(0,1-(2*u-1)**2)),v=o.z*150+abs(2*u-1)*1.4;return b*(.0062+.0017*sin(v*2))})
function tube(pts:THREE.Vector3[],r:(t:number)=>number,n=60,m=12){const c=new THREE.CatmullRomCurve3(pts),fr=c.computeFrenetFrames(n,false),P:number[]=[],I:number[]=[];for(let i=0;i<=n;i++){const t=i/n,p=c.getPointAt(t),R=r(t);for(let j=0;j<=m;j++){const a=j/m*2*PI,x=cos(a)*R,y=sin(a)*R;P.push(p.x+fr.normals[i].x*x+fr.binormals[i].x*y,p.y+fr.normals[i].y*x+fr.binormals[i].y*y,p.z+fr.normals[i].z*x+fr.binormals[i].z*y)}}for(let i=0;i<n;i++)for(let j=0;j<m;j++){const a=i*(m+1)+j,b=a+m+1;I.push(a,b,a+1,b,b+1,a+1)}const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.Float32BufferAttribute(P,3));g.setIndex(I);g.computeVertexNormals();return g}
/** Strands hung from the head: locs and braids. */
function hang(h:Head,len:(a:number)=>number,r:number,bead:number,from=52,rings=[.075,.045,.012]){const G:THREE.BufferGeometry[]=[];rings.forEach((y,k)=>{const n=[13,20,24][k];for(let i=0;i<n;i++){const a=((i+(k%2)/2)/n)*2*PI-PI,deg=abs(a*180/PI);if(deg<from+k*12)continue;const el=Math.asin(clamp(y/.1,-1,.85)),R=h.at(h.near,a,el)+.004,d=new THREE.Vector3(cos(el)*sin(a),sin(el),cos(el)*cos(a)),p0=d.clone().multiplyScalar(R),out=new THREE.Vector3(sin(a),0,cos(a)),j=noise(i*3.1,k*7.7)*.012,Lx=len(deg)+j,W=.098+.006*k+noise(i*2.2,k)*.006,q=(yy:number,w:number)=>new THREE.Vector3(out.x*w*1.0,yy,out.z*w*1.12-.004);G.push(tube([p0.clone().multiplyScalar(.96),p0.clone().addScaledVector(d,.007),q(min(y-.012,.03),W),q(-.05,W+.004),q(mix(-.05,-Lx,.6),W+.002+j*.3),q(-Lx,W-.004+j*.5)],t=>r*(1+bead*sin(t*Lx*620+i))*(t>.97?sqrt(max(.02,(1-t)/.03)):1)*(.86+.14*S(0,.1,t)),90,10))}});return G}
hair.locs=h=>[...cap(h,LINE.soft,()=>.006,o=>.004*(.7-cells(o.x*80,o.y*80,o.z*80))),...hang(h,()=>.155,.0072,.07)]
hair.braids=h=>[...hair.cornrows(h),...hang(h,()=>.24,.0048,.16,62,[.05,.025,.0])]
/** Hair that falls: a mass around the head and neck, open to the face. */
const fall=(L:number,wave:number,open:number,W=.1,front=0)=>(h:Head)=>[h.shell(o=>{const A=abs(o.deg),k=o.y-line(LINE.back,o.deg),c=crown(o),part=o.x-.018,top=o.r+.016+.006*S(.02,.08,o.y)-.011*exp(-part*part/.00001)*S(.045,.07,o.y)*S(-.05,.0,o.z)
  const dx=o.d[0],dz=o.d[2],hd=hypot(dx/(W+.004),(dz+0)/(W*1.17)),rc=1/max(hd,1e-3),rb=L/max(1e-3,-o.d[1]),yy=o.d[1]*min(rc,rb)
  const low=S(.02,-.02,o.d[1]),gate=open+16*S(0,-.12,yy)*front,side=S(gate-3,gate+4,A)
  let R=mix(top,max(min(rc,rb),0),S(.62,-.1,o.d[1]))
  R=-Math.log(exp(-R*220)+exp(-rb*220))/220
  if(k<-.004&&A<gate-3)return null
  const fr=k>0?S(-.001,.028,k):0,on=mix(max(fr,side*S(.05,-.02,o.y)),side,S(.0,-.2,o.d[1]))
  const g=strand(c.u*1.25,c.v*.9,1.5)+wave*sin(yy*95+c.u*3+noise(c.u*5,1)*2.5)*S(.05,-.05,o.y)
  return mix(o.r-.004,R+g,on)})]
hair.bob=fall(.115,0,58,.098,.4)
hair.long=fall(.23,0,60,.098,1)
hair.waves=fall(.2,.0045,60,.104,1)
hair.pony=h=>[...cap(h,LINE.back,()=>.009,o=>{const c=swept(o);return strand(c.u*.6,c.v,.9)}),tube([new THREE.Vector3(0,.055,-.095),new THREE.Vector3(.004,.07,-.13),new THREE.Vector3(.02,.03,-.165),new THREE.Vector3(.035,-.06,-.165),new THREE.Vector3(.045,-.15,-.14)],t=>.011+.024*S(0,.35,t)*S(1.02,.6,t)+.001,70,22)]
const ball=(x:number,y:number,z:number,r:number,tex:(a:number,b:number,c:number)=>number)=>{const g=new THREE.SphereGeometry(1,110,80),p=g.getAttribute('position');for(let i=0;i<p.count;i++){const a=p.getX(i),b=p.getY(i),c=p.getZ(i),R=r+tex(a,b,c);p.setXYZ(i,x+a*R,y+b*R*.94,z+c*R)}g.computeVertexNormals();return g}
hair.bun=h=>[...cap(h,LINE.back,()=>.009,o=>{const c=swept(o);return strand(c.u*.6,c.v,.9)}),ball(0,.118,-.045,.036,(a,b,c)=>.0022*sin(atan2(c,a)*2+b*13)+.0008*noise(a*30,b*30,c*30))]
hair.puffs=h=>[...cap(h,LINE.back,()=>.007,o=>strand(o.x*6,o.z*4,.7)),...[-1,1].map(s=>ball(s*.082,.075,-.035,.047,(a,b,c)=>.006*(.7-cells(a*5,b*5,c*5+s))))]
hair.top=h=>[...cap(h,LINE.back,(o)=>mix(.0016,.012,S(.02,.06,o.y)),o=>strand(o.x*7,o.z*5,.8)*S(.02,.05,o.y)),ball(0,.112,-.02,.026,(a,b,c)=>.0018*sin(atan2(c,a)*2+b*12))]
export const beard:typeof hair={}
// How far up the beard goes at each degree from the front, and under the chin.
const chin=(o:O,up:[number,number][])=>line(up,o.deg)-o.y
const full:[number,number][]=[[0,-.07],[12,-.068],[19,-.056],[26,-.05],[36,-.047],[52,-.034],[66,-.012],[78,.0],[84,.004],[86,-.2],[180,-.2]]
const jaw=(h:Head,up:[number,number][],T:(o:O)=>number,k=1)=>h.shell(o=>{const c=chin(o,up),un=S(-.128,-.112,o.y);if(c<-.004||o.y<-.13||abs(o.deg)>88)return null;const m=S(-.001,.009,c)*un;return o.r+T(o)*m-.0025*(1-m)+strand(o.az*2.2,o.y*22,k)*m})
const tash=(h:Head,T=.007)=>h.shell(o=>{const x=abs(o.x),c=min(o.y+.0635+.5*max(0,x-.02),-.0445-.22*x-o.y,.04-x)+.0;if(c<-.004)return null;const m=S(-.0008,.005,c);return o.r+T*m-.0025*(1-m)+strand(o.az*3,o.y*20+x*30,.6)*m})
beard.stubble=h=>[jaw(h,full,()=>.0008,0),tash(h,.0008)]
beard.short=h=>[jaw(h,full,o=>.0075,.8),tash(h,.006)]
beard.full=h=>[jaw(h,full,o=>.011+.019*S(-.06,-.105,o.y)*S(60,10,abs(o.deg)),1.5),tash(h,.009)]
beard.goatee=h=>[jaw(h,[[0,-.07],[12,-.068],[18,-.056],[24,-.056],[27,-.075],[32,-.2],[180,-.2]],o=>.009,.9),tash(h,.006)]
beard.tash=h=>[tash(h,.0095)]
export const cover:typeof hair={}
const brim=(h:Head)=>h
cover.hijab=h=>[h.shell(o=>{const e=hypot(o.x/.064,(o.y+.02)/.075),front=o.z>0;if(front&&e<.95)return null;const d=o.d,w=.1,rc=1/hypot(d[0]/(w+.012),d[2]/(w*1.06+.012)),rb=.225/max(.001,-d[1])
  let R=(d[1]>-.35&&o.z>-.06&&abs(o.deg)>65?max(o.r+.0085,min(o.far+.004,.106)):o.r+.0085);const q=-o.r*d[1];if(d[1]<0)R=max(R,mix(R,min(rc,rb),S(0,-.45,d[1])));if(d[1]<-.8)R=rb
  const y=d[1]*R,fold=.0045*sin(y*62+o.az*1.5+1.4*noise(o.az*1.4,y*14,2))*S(-.03,-.09,y)*S(-.225,-.19,y)
  const edge=front?S(.95,1.1,e):1,roll=front?.003*exp(-((e-1.08)**2)/.004):0;return mix(o.r-.004,R+fold+roll,edge)})]
cover.turban=h=>[h.shell(o=>{const ln=line([[0,.028],[25,.034],[50,.026],[75,.006],[90,.004],[120,-.02],[180,-.045]],o.deg),k=o.y-ln;if(k<-.004)return null;const y=o.d[1],up=S(.1,.95,y)
  const A=o.az,s=A>0?1:-1,q=(y*1.05-(cos(A)*.34)*(1-up))*5.2+.3*s,f=((q%1)+1)%1,l=Math.floor(q),lay=(.0085*(1-f)*S(0,.16,f)+.0012*sin(f*13+A*2))*S(1,.8,y)
  const R=.121+.012*y+.012*S(90,180,abs(o.deg))-.02*S(.9,1,y);return mix(o.r-.003,max(R,o.r+.01)+lay,sqrt(S(-.002,.016,k)))})]
cover.beanie=h=>[h.shell(o=>{const ln=line([[0,.03],[60,.022],[90,.01],[130,-.02],[180,-.03]],o.deg),k=o.y-ln;if(k<-.004)return null;const cuff=S(.046,.042,k),rib=abs(sin(o.az*46))*.0016*S(1.45,1.2,o.el);return mix(o.r-.003,o.r+.012+.008*S(.05,.09,o.y)+cuff*.005+rib,sqrt(S(-.001,.007,k)))})]
function bill(h:Head,back:boolean){const g=new THREE.PlaneGeometry(1,1,60,24),p=g.getAttribute('position');for(let i=0;i<p.count;i++){const u=p.getX(i)*2,v=p.getY(i)+.5,a=u*1.12,R=.113+.074*v*sqrt(max(0,1-(u*.93)**2)),s=back?-1:1;p.setXYZ(i,sin(a)*R*.84,.034-.016*u*u-.018*v-.004*v*v,s*cos(a)*R)}g.computeVertexNormals();return g}
const dome=(h:Head,low:[number,number][])=>h.shell(o=>{const k=o.y-line(low,o.deg);if(k<-.004)return null;const seam=.0011*exp(-(((((o.az/(PI/3)+.5)%1+1)%1-.5)*24)**2));return mix(o.r-.003,o.r+.012+.007*S(.03,.08,o.y)-seam,sqrt(S(-.001,.006,k)))})
cover.cap=h=>[dome(h,[[0,.034],[60,.026],[90,.018],[130,.0],[180,-.012]]),bill(h,false)]
cover.kippah=h=>[h.shell(o=>{const x=o.d[0],y=o.d[1],z=o.d[2]+.42,a=Math.acos(clamp((y*.92-(o.d[2])*.39),-1,1));if(a>.66)return null;return o.r+mix(-.003,.014,S(.66,.6,a))})]
cover.band=h=>[h.shell(o=>{const m=.052-.026*S(20,110,abs(o.deg)),c=.017-abs(o.y-m);if(c<-.004)return null;return o.r+mix(-.003,.0145,sqrt(S(-.001,.006,c)))})]
export function aid(h:Head){const a=(s:number)=>{const p=(x:number,y:number,z:number)=>new THREE.Vector3(s*x,y,z);return[tube([p(.089,.012,-.012),p(.095,.018,-.022),p(.097,.006,-.034),p(.094,-.014,-.036)],t=>.0052*sqrt(sin(clamp(t,.02,.98)*PI)),40,12),tube([p(.089,.012,-.012),p(.097,.006,.004),p(.092,-.012,.006)],()=>.0011,20,8)]};return a(1)}
export function glasses(h:Head,kind:string){const G:THREE.BufferGeometry[]=[],y=-.004,z=h.at(h.near,.33,y/.1)*cos(.33)+.012,w=kind==='round'?.0245:.029,hh=kind==='round'?.0245:.019;for(const s of [-1,1]){const pts:THREE.Vector3[]=[];for(let i=0;i<48;i++){const a=i/48*2*PI,n=kind==='round'?2:3.6,cx=Math.sign(cos(a))*abs(cos(a))**(2/n)*w,cy=Math.sign(sin(a))*abs(sin(a))**(2/n)*hh,x=s*.034+cx;pts.push(new THREE.Vector3(x,y+cy,z-6.2*x*x))}const c=new THREE.CatmullRomCurve3(pts,true);G.push(new THREE.TubeGeometry(c,96,.0022,8,true));const x=s*(.034+w);G.push(new THREE.TubeGeometry(new THREE.CatmullRomCurve3([new THREE.Vector3(x,y+.006,z-6.2*x*x),new THREE.Vector3(s*.083,y+.006,z-.04),new THREE.Vector3(s*.088,y+.004,-.0),new THREE.Vector3(s*.086,y-.004,-.012)]),30,.002,8))}G.push(new THREE.TubeGeometry(new THREE.CatmullRomCurve3([new THREE.Vector3(-.034+w-.001,y+.004,z-.0005),new THREE.Vector3(0,y+.0085,z+.0025),new THREE.Vector3(.034-w+.001,y+.004,z-.0005)]),16,.002,8));return G}
