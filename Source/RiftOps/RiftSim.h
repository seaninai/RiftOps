#pragma once
// Engine-independent simulation. Metres, seconds, degrees. +X forward, +Y right, +Z up.
namespace Rift {
struct V { float x=0,y=0,z=0; V()=default; V(float X,float Y,float Z=0):x(X),y(Y),z(Z){} };
struct Box {float x,y,w,d,h;}; // footprint centre, full dimensions, base z=0
extern const Box Walls[];
extern const int WallCount;
struct Bot {V pos; float hp=0, flash=0, cooldown=0, yaw=0, death=0; int type=0;};
struct Input {
 float forward=0,right=0,dx=0,dy=0; // raw mouse counts, positive dy = look up
 bool fire=false,ads=false,sprint=false,jump=false,slide=false,pulse=false,reload=false,level=false;
 int select=-1;
};
enum Phase { Lobby,Playing,Paused,Won,Lost };
struct Event {
 enum Kind {Shot,Hit,Kill,Incoming,Hurt,Pulse,Reload,Victory,Defeat};
 Kind kind; V from,to; int value; // Shot: gun index, Hit/Kill: damage
};
struct Sim {
 Phase phase=Lobby;
 int mode=0,gun=0,ammo[3]={32,8,12},kills=0,wave=1,points=0,remaining=0;
 float hp=100,yaw=0,pitch=0,ads=0,kick=0,reload=0,slide=0,q=0,hit=0,hurt=0;
 float time=0,left=0,score=0,goal=0,rotate=25,sensitivity=1;
 V eye,zone;
 bool inside=false,crit=false;
 Bot bots[12];
 Event events[64]; int count=0; // events emitted in current step only
 void start(int modeIndex,int gunIndex);
 void step(float dt,const Input& input);
 // Private gameplay state kept serializable for deterministic tests.
 float vertical=0,height=0,fireWait=0,spawnWait=0,slideWait=0,regen=0,lastKill=-10;
 int streak=0; unsigned seed=1234567;
};
}
