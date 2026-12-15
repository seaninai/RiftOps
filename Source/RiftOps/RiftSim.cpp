#include "RiftSim.h"
#include <cmath>

namespace Rift {
const Box Walls[]={
 {-22,-19,10,8,7},{-23,19,9,10,8},{23,19,10,9,7},{23,-20,8,8,9},
 {-11,-24,3,9,3},{-10,9,8,3,3},{10,-9,8,3,3},{11,24,3,9,3},
 {-19,-7,7,3,3},{19,7,7,3,3},{0,-16,3,8,3},{0,16,3,8,3},
 {-12,-4,2,2,1.4f},{-16,4,3,2,1.4f},{12,4,2,2,1.4f},{16,-4,3,2,1.4f},
 {-6,-10,2,3,1.4f},{6,10,2,3,1.4f},{7,-22,2,2,1.4f},{-7,22,2,2,1.4f},
 {-26,9,2,3,1.4f},{26,-9,2,3,1.4f},{-4,6,2,2,1.4f},{4,-6,2,2,1.4f}
};
const int WallCount=sizeof(Walls)/sizeof(Walls[0]);
namespace {
const int capacity[]={32,8,12}, power[]={34,21,112}, damage[]={8,6,13};
const float period[]={.087f,.59f,.32f}, loads[]={1.36f,1.66f,1.45f};
const float speed[]={2.5f,4.2f,1.75f}, reach[]={9,5,12}, health[]={100,70,180};
const float rad=.01745329252f;
const V zones[]={V(),V(12,-19),V(-12,19)};
float low(float a,float b){return a<b?a:b;}
float high(float a,float b){return a>b?a:b;}
float limit(float a,float bound){return std::isfinite(a)?low(bound,high(-bound,a)):0;}
float length(float x,float y){return std::sqrt(x*x+y*y);}
float rangeXY(V a,V b){return length(a.x-b.x,a.y-b.y);}
float random01(Sim& s){
 s.seed=s.seed*1664525u+1013904223u;
 return (s.seed>>8)/16777216.f;
}
void emit(Sim& s,Event::Kind kind,V from,V to,int value=0){
 if(s.count<64)s.events[s.count++]={kind,from,to,value};
}
void finish(Sim& s,bool win){
 s.phase=win?Won:Lost;
 emit(s,win?Event::Victory:Event::Defeat,s.eye,s.eye);
}
bool clearAt(float x,float y,float r=.36f){
 if(std::fabs(x)>32-r||std::fabs(y)>32-r)return false;
 for(const Box& b:Walls)
  if(std::fabs(x-b.x)<b.w*.5f+r&&std::fabs(y-b.y)<b.d*.5f+r)return false;
 return true;
}
void moveBy(V& p,float x,float y){
 if(clearAt(p.x+x,p.y))p.x+=x;
 if(clearAt(p.x,p.y+y))p.y+=y;
}
bool slab(float p,float d,float r,float& a,float& b){
 if(std::fabs(d)<1e-7f)return std::fabs(p)<=r;
 float t=(-r-p)/d,u=(r-p)/d;
 a=high(a,low(t,u)); b=low(b,high(t,u));
 return a<=b;
}
float intersect(V p,V d,const Box& box,float padding=0){
 float a=0,b=1000;
 if(slab(p.x-box.x,d.x,box.w*.5f+padding,a,b)&&
    slab(p.y-box.y,d.y,box.d*.5f+padding,a,b)&&
    slab(p.z-box.h*.5f,d.z,box.h*.5f,a,b))return a;
 return 1001;
}
bool sees(V p,V q,float padding=0){
 V d(q.x-p.x,q.y-p.y,q.z-p.z);
 for(const Box& box:Walls)if(intersect(p,d,box,padding)<=1)return false;
 return true;
}

// One reverse flood per frame, shared by every unit needing a detour.
struct Routes {
 enum {N=64,Size=N*N};
 int next[Size];
 bool ready=false;
 static V center(int i){return V(i%N-31.5f,i/N-31.5f);}
 static int cell(V p){return int(p.x+32)+N*int(p.y+32);}
 void build(V goal){
  int queue[Size],tail=1,start=0;
  float best=1000;
  for(int i=0;i<Size;++i){
   V p=center(i);
   next[i]=clearAt(p.x,p.y)?-1:-2;
   if(next[i]==-1&&rangeXY(p,goal)<best){best=rangeXY(p,goal);start=i;}
  }
  queue[0]=next[start]=start;
  for(int k=0;k<tail;++k){
   int i=queue[k],adj[]={i-1,i+1,i-N,i+N};
   for(int j:adj)if(j>=0&&j<Size&&next[j]==-1&&std::abs(i%N-j%N)<=1){
    next[j]=i; queue[tail++]=j;
   }
  }
  ready=true;
 }
 V toward(V p,V goal){
  if(!ready)build(goal);
  int i=cell(p);
  if(next[i]>=0)return center(next[i]);
  float best=1000;
  V result=p;
  for(int j=0;j<Size;++j)if(next[j]>=0){
   V c=center(j);
   if(rangeXY(c,p)<best&&sees(p,c,.359f)){best=rangeXY(c,p);result=c;}
  }
  return result;
 }
};
void create(Bot& b,V pos,int type,float delay){
 b=Bot();b.pos=pos;b.type=type;b.hp=health[type];b.cooldown=delay;b.yaw=180;
}
void spawn(Sim& s){
 for(Bot& b:s.bots)if(b.hp<=0&&b.death<=0){
  for(int attempt=0;attempt<60;++attempt){
   V p;
   p.x=random01(s)*58-29;p.y=random01(s)*58-29;
   if(!clearAt(p.x,p.y,.65f)||rangeXY(p,s.eye)<14)continue;
   bool available=true;
   for(const Bot& other:s.bots)if(other.hp>0&&rangeXY(p,other.pos)<2)available=false;
   if(!available)continue;
   int type=random01(s)<.25f?1:(s.kills>=4&&random01(s)<.23f?2:0);
   create(b,p,type,.75f+random01(s));
   if(s.mode==2)--s.remaining;
   return;
  }
  return;
 }
}
void wound(Sim& s,Bot& b,int amount,bool head,V at){
 b.hp=high(0,b.hp-amount);b.flash=1;s.hit=1;s.crit=head;
 emit(s,b.hp>0?Event::Hit:Event::Kill,s.eye,at,amount);
 if(b.hp>0)return;
 b.death=1.15f;
 ++s.kills;s.points+=head?150:100;
 s.hp=low(100,s.hp+9);
 s.streak=s.time-s.lastKill<2.6f?s.streak+1:1;
 s.lastKill=s.time;
 if(s.streak%3==0){s.q=0;s.hp=low(100,s.hp+25);}
}
void beginLoad(Sim& s){
 if(s.reload==0&&s.ammo[s.gun]<capacity[s.gun]){
  s.reload=.001f;emit(s,Event::Reload,s.eye,s.eye,s.gun);
 }
}
void shoot(Sim& s,float motion){
 int g=s.gun;
 if(!s.ammo[g]){beginLoad(s);return;}
 --s.ammo[g];s.kick=1;s.fireWait+=period[g];
 float spread=g==1?.105f:(1-s.ads)*(g==2?.009f:.015f)*(motion+.25f);
 for(int pellet=0;pellet<(g==1?10:1);++pellet){
  float y=s.yaw*rad+(random01(s)-.5f)*spread;
  float p=s.pitch*rad+(random01(s)-.5f)*spread;
  V d(std::cos(y)*std::cos(p),std::sin(y)*std::cos(p),std::sin(p));
  float nearT=d.z<0?low(90,-s.eye.z/d.z):90;
  for(const Box& box:Walls)nearT=low(nearT,intersect(s.eye,d,box));
  Bot* target=nullptr;
  bool head=false;
  for(Bot& b:s.bots)if(b.hp>0){
   Box body={b.pos.x,b.pos.y,.72f,.8f,1.51f};
   float t=intersect(s.eye,d,body);
   if(t<nearT){nearT=t;target=&b;head=false;}
   V v(b.pos.x-s.eye.x,b.pos.y-s.eye.y,1.74f-s.eye.z);
   float axial=v.x*d.x+v.y*d.y+v.z*d.z;
   float disc=.31f*.31f-(v.x*v.x+v.y*v.y+v.z*v.z-axial*axial);
   if(disc>=0&&axial>=0){
    t=high(0,axial-std::sqrt(disc));
    if(t<nearT){nearT=t;target=&b;head=true;}
   }
  }
  V end(s.eye.x+d.x*nearT,s.eye.y+d.y*nearT,s.eye.z+d.z*nearT);
  if(pellet<3)emit(s,Event::Shot,s.eye,end,g);
  if(target)wound(s,*target,power[g]*(head?2:1),head,end);
 }
 if(!s.ammo[g])beginLoad(s);
}
void enemies(Sim& s,float dt,bool evade){
 Routes nav;
 int index=0;
 for(Bot& b:s.bots){
  ++index;
  b.flash=high(0,b.flash-dt*10);
  if(b.hp<=0){b.death=high(0,b.death-dt);continue;}
  V goal(s.eye.x,s.eye.y);
  float dist=rangeXY(goal,b.pos);
  b.yaw=std::atan2(goal.y-b.pos.y,goal.x-b.pos.x)/rad;
  bool direct=sees(b.pos,goal,.36f);
  if(!direct)goal=nav.toward(b.pos,goal);
  float span=high(.001f,rangeXY(goal,b.pos));
  float x=(goal.x-b.pos.x)/span,y=(goal.y-b.pos.y)/span;
  if(direct&&dist<reach[b.type]){
   float side=index%2?.45f:-.45f,back=dist<3?-.8f:0;
   float a=back*x-side*y;y=back*y+side*x;x=a;
  }
  for(const Bot& other:s.bots)if(&other!=&b&&other.hp>0){
   float r=rangeXY(b.pos,other.pos);
   if(r>0&&r<1){
    x+=(b.pos.x-other.pos.x)*(1-r)/r;
    y+=(b.pos.y-other.pos.y)*(1-r)/r;
   }
  }
  float stride=dt*speed[b.type]/high(1,length(x,y));
  moveBy(b.pos,x*stride,y*stride);
  V from(b.pos.x,b.pos.y,1.38f),to(s.eye.x,s.eye.y,s.eye.z-.18f);
  b.cooldown-=dt;
  if(!sees(from,to)){b.cooldown=high(.54f,b.cooldown);continue;}
  if(b.cooldown>0)continue;
  b.cooldown=1.38f+random01(s)*.44f;
  bool miss=random01(s)<(evade?.61f:.24f);
  if(miss)to.y+=1.4f;
  emit(s,Event::Incoming,from,to,b.type);
  if(!miss){
   s.hp=high(0,s.hp-damage[b.type]);s.hurt=1;s.regen=3.125f;
   emit(s,Event::Hurt,from,to,damage[b.type]);
   if(s.hp<=0)return;
  }
 }
}
}
void Sim::start(int modeIndex,int gunIndex){
 float saved=sensitivity;
 *this=Sim();
 sensitivity=std::isfinite(saved)&&saved>0?low(saved,5):1;
 phase=Playing;
 mode=modeIndex>=0&&modeIndex<3?modeIndex:0;
 gun=gunIndex>=0&&gunIndex<3?gunIndex:0;
 goal=mode==0?25:35;
 left=mode==0?120:(mode==1?150:0);
 eye=V(-24,0,1.64f);zone=zones[0];
 remaining=mode==2?2:0;
 create(bots[0],V(-4,0),0,1.25f);
 create(bots[1],V(-1,-3),0,1.55f);
 create(bots[2],V(1,3),0,1.9f);
 spawnWait=.85f;
}

void Sim::step(float dt,const Input& input){
 count=0;
 if(phase!=Playing||!std::isfinite(dt)||dt<=0)return;
 if(hp<=0){finish(*this,false);return;}
 dt=low(.1f,dt);
 float gain=.12f*limit(sensitivity,5)*(1-.42f*ads);
 if(std::fabs(input.dx)<=2048)yaw=std::fmod(yaw+input.dx*gain,360.f);
 if(input.level)pitch=0;
 else if(std::fabs(input.dy)<=(time<.15f?52:256))
  pitch=limit(pitch+limit(input.dy*gain,low(12,3+dt*550)),84);
 time+=dt;
 if(mode!=2)left=high(0,left-dt);
 hit=high(0,hit-4*dt);kick=high(0,kick-6*dt);hurt=high(0,hurt-.32f*dt);
 regen=high(0,regen-dt);q=high(0,q-dt);
 if(!regen)hp=low(100,hp+16*dt);
 slide=high(0,slide-dt);slideWait=high(0,slideWait-dt);
 if(input.select>=0&&input.select<3&&input.select!=gun){
  gun=input.select;reload=0;ads=0;fireWait=high(.18f,fireWait);
 }
 if(input.reload)beginLoad(*this);
 if(reload>0&&(reload+=dt/loads[gun])>=1){ammo[gun]=capacity[gun];reload=0;}
 if(input.slide&&!slideWait&&!height){slide=.53f;slideWait=1.35f;}
 if(input.jump&&!height&&!slide)vertical=6.6f;
 height=high(0,height+vertical*dt-9.5f*dt*dt);
 vertical=height>0?vertical-19*dt:0;
 eye.z=1.64f+height-low(.7f,low(slide*6,(.53f-slide)*8));
 ads+=((input.ads&&!reload&&!slide?1.f:0.f)-ads)*(1-std::exp(-18*dt));
 float f=limit(input.forward,1),r=limit(input.right,1);
 bool sprint=input.sprint&&f>0&&!input.ads&&!input.fire;
 float motion=length(f,r);
 float stride=(sprint?9:5.8f-ads*2.35f)*dt/high(1,motion);
 if(slide){f=1;r=0;stride=13*dt;}
 float c=std::cos(yaw*rad),s=std::sin(yaw*rad);
 moveBy(eye,(c*f-s*r)*stride,(s*f+c*r)*stride);
 if(input.pulse&&!q){
  q=16;emit(*this,Event::Pulse,eye,eye);
  for(Bot& b:bots)if(b.hp>0&&rangeXY(b.pos,eye)<10)
   wound(*this,b,155,false,V(b.pos.x,b.pos.y,1.1f));
 }
 // Carry fractional cooldown only while firing. Never bank shots during idle frames.
 if(input.fire&&!reload&&ammo[gun]>0){
  if(fireWait>0)fireWait=high(-.5f*period[gun],fireWait-dt);
  if(fireWait<=0)shoot(*this,low(1,motion));
 }else{
  fireWait=high(0,fireWait-dt);
  if(input.fire&&!ammo[gun])beginLoad(*this);
 }
 if(mode==1){
  rotate-=dt;
  if(rotate<=.0005f){
   rotate+=25;
   zone=zones[int((time+.01f)/25)%3];
  }
  inside=rangeXY(eye,zone)<=4;
  if(inside)score+=dt;
 }else score=float(kills);
 if(score>=goal-.0005f){score=goal;finish(*this,true);return;}
 if(mode!=2&&left<=0){finish(*this,false);return;}
 int alive=0;
 for(const Bot& b:bots)if(b.hp>0)++alive;
 if(mode==2&&!remaining&&!alive&&wave<5){
  ++wave;remaining=wave+4;hp=100;reload=0;
  for(int i=0;i<3;++i)ammo[i]=capacity[i];
  spawnWait=2.2f;
 }
 spawnWait-=dt;
 if(spawnWait<=0&&alive<(mode==2?7:5)&&(mode!=2||remaining>0)){
  spawn(*this);spawnWait=mode==2?.75f:1.15f;
 }
 enemies(*this,dt,sprint||slide>0);
 if(hp<=0)finish(*this,false);
}
}
