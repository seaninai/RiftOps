#include "RiftSim.h"
#include <cassert>
#include <cmath>
#include <cstdio>
#include <limits>
using namespace Rift;

static bool event(const Sim& s,Event::Kind kind){
 for(int i=0;i<s.count;++i)if(s.events[i].kind==kind)return true;
 return false;
}
static void isolate(Sim& s){
 for(Bot& b:s.bots)b=Bot();
 s.spawnWait=1000;
}
static void controls(){
 Sim s;
 Input in;
 s.start(0,0);
 isolate(s);
 in.dx=1500;in.dy=180;
 s.step(.016f,in);
 assert(s.yaw==180&&s.pitch==0);
 in.dx=std::numeric_limits<float>::infinity();in.dy=std::numeric_limits<float>::quiet_NaN();
 in.forward=in.dy;
 s.step(.016f,in);
 assert(s.yaw==180&&s.pitch==0&&s.eye.x==-24);
 in=Input();in.dy=.2f;
 s.step(.01f,in);
 assert(s.pitch>0&&s.pitch<.1f);
 in.level=true;s.step(.01f,in);assert(!s.pitch);
 s.step(.1f,Input());s.step(.1f,Input());
 for(int sign=-1;sign<=1;sign+=2){
  in=Input();in.dy=sign*100.f;
  for(int j=0;j<20;++j)s.step(.016f,in);
  assert(s.pitch==sign*84.f);
  in.dy=-sign*.2f;
  s.step(.016f,in);
  assert(std::fabs(sign*s.pitch-83.976f)<.001f);
  float before=s.pitch,heading=s.yaw;
  in.dx=25;in.dy=-sign*2000.f;
  s.step(.016f,in);
  assert(s.pitch==before&&std::fabs(s.yaw-heading-3.f)<.001f);
 }
 s.phase=Paused;
 float t=s.time;
 s.step(.1f,in);assert(s.time==t&&!s.count);
 s.start(0,0);isolate(s);
 in=Input();in.forward=1;in.sprint=true;in.jump=true;
 s.step(.1f,in);assert(s.eye.x>-23.2f&&s.eye.z>2);
 for(int i=0;i<8;i++)s.step(.1f,Input());
 assert(!s.height);
 in=Input();in.slide=true;
 s.step(.05f,in);s.step(.1f,Input());assert(s.slide>0&&s.eye.z<1.1f);
 s.eye=V(-25,-7,1.64f);in=Input();in.forward=1;
 for(int i=0;i<15;i++)s.step(.1f,in);
 assert(s.eye.x<=-22.86f&&s.eye.x>-24);
 s.eye=V(31,0,1.64f);s.step(.1f,in);s.step(.1f,in);assert(s.eye.x<=31.64f);
}
static void combat(){
 Sim s;Input in;in.fire=true;
 for(int gun=0;gun<3;++gun){
  s.start(0,gun);
  int ammo=s.ammo[gun];
  s.step(.016f,in);
  assert(event(s,Event::Shot)&&s.ammo[gun]==ammo-1&&s.kick==1);
  if(gun==0)assert(event(s,Event::Hit)&&s.crit&&s.hit==1&&s.bots[0].hp==32);
  if(gun==2)assert(event(s,Event::Kill)&&s.kills==1&&s.points==150);
  Input load;load.reload=true;s.step(.05f,load);
  assert(event(s,Event::Reload)&&s.reload>0&&s.reload<1);
  for(int j=0;j<18;++j)s.step(.1f,Input());
  assert(!s.reload&&s.ammo[gun]==ammo);
 }
 s.start(0,2);isolate(s);
 s.eye=V(-25,-7,1.64f);
 Bot& b=s.bots[0];b.pos=V(-13,-7);b.hp=100;
 s.step(.016f,in);
 assert(b.hp==100&&!event(s,Event::Incoming)&&!s.hit);
 bool came=false;
 for(int i=0;i<150;++i){
  s.step(.05f,Input());
  came=came||event(s,Event::Incoming);
  assert(std::fabs(b.pos.x+19)>=3.86f||std::fabs(b.pos.y+7)>=1.86f);
 }
 assert(came&&s.hp<100);
 s.start(0,0);s.eye=V(0,0);s.hp=20;s.regen=1;
 Input pulse;pulse.pulse=true;s.step(.01f,pulse);
 assert(s.kills==3&&s.hp==72&&!s.q&&event(s,Event::Pulse));
 s.start(0,0);s.hp=1;s.regen=2;
 for(int i=0;i<100&&s.phase==Playing;i++)s.step(.05f,Input());
 assert(s.phase==Lost&&event(s,Event::Defeat)&&event(s,Event::Hurt));
 s.start(0,0);assert(s.hp==100&&!s.count&&!s.kills&&!s.hit&&!s.hurt&&s.phase==Playing);
}
static void modes(){
 Sim s;
 for(int mode=0;mode<2;mode++){
  s.start(mode,0);isolate(s);
  assert(s.left==(mode?150:120));
  s.left=.05f;s.step(.1f,Input());
  assert(s.phase==Lost&&event(s,Event::Defeat));
 }
 s.start(1,0);isolate(s);
 s.eye=V(0,0);
 for(int i=0;i<250;++i)s.step(.1f,Input());
 assert(s.zone.x==12&&s.zone.y==-19&&!s.inside&&s.score>24);
 s.eye=s.zone;
 for(int i=0;i<110&&s.phase==Playing;++i)s.step(.1f,Input());
 assert(s.phase==Won&&s.score==35&&event(s,Event::Victory));
 for(int mode=0;mode<=2;mode+=2){
  s.start(mode,2);
  // Place live units in the test lane. Spawn counts, wave transitions and damage run normally.
  Input fire;fire.fire=true;
  for(int i=0;i<1200&&s.phase==Playing;++i){
   for(Bot& b:s.bots)if(b.hp>0)b.pos=V(-20,0);
   s.step(.1f,fire);
  }
  assert(s.phase==Won&&event(s,Event::Victory)&&s.kills==(mode?35:25));
  if(mode)assert(s.wave==5&&!s.remaining);
 }
}
static int burst(int hz){
 Sim s;s.start(0,0);isolate(s);
 Input in;in.fire=true;
 for(int i=0;i<hz*2;++i)s.step(1.f/hz,in);
 int rounds=32-s.ammo[0];
 for(int i=0;i<hz;++i)s.step(1.f/hz,Input());
 assert(s.fireWait==0);
 s.step(1.f/hz,in);
 assert(s.ammo[0]==31-rounds&&s.fireWait>.086f);
 in.reload=true;s.step(1.f/hz,in);in.reload=false;
 for(int i=0;i<hz;++i)s.step(1.f/hz,in);
 assert(s.reload>0&&s.fireWait==0&&s.ammo[0]==31-rounds);
 return rounds;
}
int main(){
 int a=burst(60),b=burst(144);
 std::printf("2s firing: 60 Hz %d, 144 Hz %d\n",a,b);
 assert(a>=22&&a<=24&&b>=22&&b<=24&&std::abs(a-b)<=1);
 controls();combat();modes();
 std::puts("RiftSim controls, combat, modes passed");
}
