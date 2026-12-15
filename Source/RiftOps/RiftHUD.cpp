#include "RiftHUD.h"
#include "RiftPawn.h"
#include "RiftSim.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/World.h"

void ARiftHUD::DrawHUD()
{
    Super::DrawHUD();
    const ARiftPawn* Pilot = Cast<ARiftPawn>(GetOwningPawn());
    if (!Canvas || !Pilot || !GEngine || !GetWorld()) return;
    UFont* Face = GEngine->GetLargeFont();
    if (!Face) return;

    const Rift::Sim& S = Pilot->Sim;
    const float Unit = FMath::Min(Canvas->SizeX / 1120.f, Canvas->SizeY / 760.f);
    if (Unit <= 0.f) return;
    const float W = Canvas->SizeX / Unit, H = Canvas->SizeY / Unit;
    const float CX = W * .5f, CY = H * .5f;
    const FLinearColor White(1.f,1.f,1.f);
    const FLinearColor Mist(.51f,.68f,.78f);
    const FLinearColor Orange(1.f,.23f,.035f);
    const FLinearColor Cyan(.13f,.91f,1.f);
    const FLinearColor Panel(.003f,.012f,.026f,.86f);
    const FLinearColor Ink(.003f,.012f,.026f);
    const FLinearColor Grid(.43f,.65f,.82f,.29f);
    const auto Box = [&](float X,float Y,float A,float B,FLinearColor Tint)
    {
        if (A>0.f && B>0.f) DrawRect(Tint,X*Unit,Y*Unit,A*Unit,B*Unit);
    };
    const auto Line = [&](float X,float Y,float A,float B,FLinearColor Tint,float Thick=1.f)
    {
        DrawLine(X*Unit,Y*Unit,A*Unit,B*Unit,Tint,Thick*Unit);
    };
    float GlyphW=0.f, GlyphH=0.f;
    GetTextSize(TEXT("Ag"),GlyphW,GlyphH,Face,1.f);
    const auto Type = [&](const FString& Str,float X,float Y,float Size,FLinearColor Tint,float Align=0.f)
    {
        const float Zoom = Unit*Size/FMath::Max(1.f,GlyphH);
        float TW=0.f, TH=0.f;
        GetTextSize(Str,TW,TH,Face,1.f);
        DrawText(Str,Tint,X*Unit-Align*TW*Zoom,Y*Unit-TH*Zoom*.5f,Face,Zoom,false);
    };
    const auto Meter = [&](float X,float Y,float A,float Fraction,FLinearColor Tint)
    {
        Box(X,Y,A,5,Grid);
        Box(X,Y,A*FMath::Clamp(Fraction,0.f,1.f),5,Tint);
    };
    const TCHAR* Modes[] = {TEXT("ELIMINATION"),TEXT("ZONE CONTROL"),TEXT("SURVIVAL")};
    const TCHAR* Goals[] = {TEXT("25 eliminations  /  120 sec"),TEXT("Hold for 35 sec  /  150 sec  /  rotates every 25 sec"),TEXT("Survive all 5 waves")};
    const TCHAR* Gear[] = {TEXT("VX   /   PULSE"),TEXT("KR   /   SCATTER"),TEXT("SR   /   PRECISION")};
    const int Capacity[] = {32,8,12};
    const float Dt = GetWorld()->GetDeltaSeconds();
    if (Dt>0.f) FrameSeconds = FrameSeconds>0.f ? FMath::Lerp(FrameSeconds,Dt,.08f) : Dt;
    const auto Stats = [&]()
    {
        Box(W-208,24,182,32,Panel);
        Type(FString::Printf(TEXT("SENS %.2f   /   %d FPS"),S.sensitivity,
            FMath::RoundToInt(1.f/FMath::Max(.0001f,FrameSeconds))),W-117,40,16,Mist,.5f);
    };

    if (S.phase!=Rift::Playing)
    {
        const bool PausedNow = S.phase==Rift::Paused;
        const bool LobbyNow = S.phase==Rift::Lobby;
        const float X = CX-510, Y = CY-288;
        Box(0,0,W,H,FLinearColor(.001f,.005f,.014f,.46f));
        Box(X,Y,620,576,Panel);
        Box(X,Y,7,576,Orange);
        Box(X+36,Y+34,30,5,Orange);
        Type(TEXT("RIFT OPS    /    ALPINE RESEARCH STATION"),X+80,Y+36,18,Mist);
        Type(LobbyNow?TEXT("RIFT OPS"):PausedNow?TEXT("PAUSED"):S.phase==Rift::Won?TEXT("VICTORY"):TEXT("DEFEAT"),
             X+34,Y+105,78,White);
        Type(LobbyNow?FString(TEXT("01   /   SELECT AN OPERATION")):
             FString::Printf(TEXT("%02d KILLS    /    %d PTS    /    %d SEC"),S.kills,S.points,FMath::FloorToInt(S.time)),
             X+38,Y+166,21,Orange);
        for (int I=0;I<2;++I)
        {
            const float Row = Y+216+I*108;
            Box(X+37,Row,545,68,Ink);
            Type(I?TEXT("LOADOUT"):TEXT("MISSION"),X+55,Row+34,17,Mist);
            Type(I?Gear[S.gun]:Modes[S.mode],X+180,Row+34,29,White);
            if (!PausedNow) Type(I?TEXT("UP / DN"):TEXT("<   >"),X+560,Row+34,17,Orange,1.f);
        }
        Type(Goals[S.mode],X+38,Y+303,17,Mist);
        Box(X+37,Y+430,545,66,Orange);
        Type(PausedNow?TEXT("[ P / ESC ]    RESUME"):TEXT("[ ENTER ]    DEPLOY"),X+309,Y+463,26,Ink,.5f);
        Type(PausedNow?TEXT("[ M ]   RETURN TO LOBBY"):TEXT("LEFT / RIGHT   Mission      UP / DOWN   Loadout"),X+38,Y+532,18,White);
        Box(X+644,Y+92,376,392,Panel);
        Box(X+644,Y+92,376,3,Orange);
        Type(TEXT("FIELD CONTROLS"),X+670,Y+134,23,Orange);
        const TCHAR* Keys[]={TEXT("WASD / SHIFT"),TEXT("SPACE / C"),TEXT("LMB / RMB"),TEXT("1  2  3 / R"),TEXT("Q"),TEXT("V"),TEXT("+ / -"),TEXT("P / ESC")};
        const TCHAR* Action[]={TEXT("Move / Sprint"),TEXT("Jump / Slide"),TEXT("Fire / Aim"),TEXT("Switch / Reload"),TEXT("Shockwave"),TEXT("Level view"),TEXT("Sensitivity"),TEXT("Pause / Resume")};
        for(int I=0;I<8;++I)
        {
            Type(Keys[I],X+670,Y+184+I*36,18,White);
            Type(Action[I],X+994,Y+184+I*36,18,Mist,1.f);
        }
        Stats();
        return;
    }

    if (S.hurt>0.f)
    {
        for(int I=0;I<16;++I)
        {
            const FLinearColor Red(.95f,.012f,.002f,S.hurt*.52f*(1.f-I/16.f));
            Box(0,6*I,W,6,Red); Box(0,H-6*(I+1),W,6,Red);
            Box(6*I,0,6,H,Red); Box(W-6*(I+1),0,6,H,Red);
        }
    }
    Stats();
    const bool Zone = S.mode==1, Waves = S.mode==2;
    int WaveLeft = S.remaining;
    for (const Rift::Bot& Enemy : S.bots) if (Enemy.hp>0.f) ++WaveLeft;
    const int Sec = FMath::Max(0,FMath::CeilToInt(S.left));
    Box(CX-221,24,442,56,Panel);
    Box(CX-221,24,5,56,Orange);
    Type(Modes[S.mode],CX-199,51,19,White);
    Type(Waves?FString::Printf(TEXT("WAVE %d / 5"),S.wave):
         FString::Printf(TEXT("%02d / %02d"),FMath::FloorToInt(S.score),Zone?35:25),CX+28,51,22,Orange,.5f);
    Type(Waves?FString::Printf(TEXT("%d LEFT"),WaveLeft):FString::Printf(TEXT("%02d:%02d"),Sec/60,Sec%60),
         CX+199,51,23,White,1.f);
    Meter(CX-216,75,437,Waves?S.wave/5.f:S.score/(Zone?35.f:25.f),Orange);

    // Keep north fixed and rotate the heading vector with the player.
    constexpr float RX=126.f, RY=126.f, RM=2.8f;
    const auto MapX=[](float B){ return RX+RM*B; };
    const auto MapY=[](float A){ return RY-RM*A; };
    Box(26,26,200,200,Panel);
    for(int I=-4;I<=4;++I)
    {
        Line(32,MapY(I*8),220,MapY(I*8),Grid);
        Line(MapX(I*8),32,MapX(I*8),220,Grid);
    }
    for(int I=0;I<Rift::WallCount;++I)
    {
        const Rift::Box& B=Rift::Walls[I];
        Box(MapX(B.y-B.d*.5f),MapY(B.x+B.w*.5f),B.d*RM,B.w*RM,FLinearColor(.24f,.36f,.42f));
    }
    for(const Rift::Bot& Enemy:S.bots)
    {
        if(Enemy.hp<=0.f) continue;
        Box(MapX(Enemy.pos.y)-4,MapY(Enemy.pos.x)-4,8,8,Ink);
        Box(MapX(Enemy.pos.y)-3,MapY(Enemy.pos.x)-3,6,6,Orange);
    }
    const float Bearing=FMath::DegreesToRadians(S.yaw);
    const float Fwd=FMath::Cos(Bearing), Side=FMath::Sin(Bearing);
    const float PX=MapX(S.eye.y), PY=MapY(S.eye.x);
    if(Zone)
    {
        const float ZX=MapX(S.zone.y), ZY=MapY(S.zone.x);
        Line(ZX-10,ZY,ZX,ZY-10,Cyan,3); Line(ZX,ZY-10,ZX+10,ZY,Cyan,3);
        Line(ZX+10,ZY,ZX,ZY+10,Cyan,3); Line(ZX,ZY+10,ZX-10,ZY,Cyan,3);
        const float DX=S.zone.x-S.eye.x, DY=S.zone.y-S.eye.y;
        const float Angle=FMath::Atan2(DY*Fwd-DX*Side,DX*Fwd+DY*Side);
        const TCHAR* Turn=FMath::Abs(Angle)<.18f?TEXT("AHEAD"):Angle<0.f?TEXT("<< LEFT"):TEXT("RIGHT >>");
        Box(CX-154,88,308,35,Panel);
        Type(FString::Printf(TEXT("%s   %d m    /    ROTATE %d s"),S.inside?TEXT("HOLD"):Turn,
             FMath::RoundToInt(FMath::Sqrt(DX*DX+DY*DY)),FMath::CeilToInt(S.rotate)),CX,105,19,Cyan,.5f);
    }
    Line(PX,PY,PX+Side*18,PY-Fwd*18,White,3);
    Box(PX-4,PY-4,8,8,White);
    Box(26,230,200,31,Panel);
    Type(FString::Printf(TEXT("%02d KILLS    /    %d PTS"),S.kills,S.points),126,245,17,White,.5f);

    const float Base=H-105;
    Box(26,Base,199,76,Panel);
    Box(45,Base+25,23,7,Orange); Box(53,Base+17,7,23,Orange);
    Type(FString::FromInt(FMath::CeilToInt(S.hp)),82,Base+29,37,White);
    Type(TEXT("HP"),205,Base+31,17,Mist,1.f);
    Meter(45,Base+56,160,S.hp/100.f,S.hp<=30.f?Orange:White);
    Box(233,Base,158,76,Panel);
    Type(TEXT("Q   SHOCKWAVE"),249,Base+18,16,Mist);
    Type(S.q>0.f?FString::Printf(TEXT("%.1f s"),S.q):FString(TEXT("READY")),249,Base+41,21,Orange);
    Meter(249,Base+56,126,1.f-S.q/16.f,Orange);

    const int Rounds=S.ammo[S.gun], Cap=Capacity[S.gun];
    Box(W-326,Base,300,76,Panel);
    Type(Gear[S.gun],W-309,Base+28,18,Mist);
    Type(FString::Printf(TEXT("%02d"),Rounds),W-99,Base+29,39,Rounds<=Cap/4?Orange:White,1.f);
    Type(FString::Printf(TEXT("/ %02d"),Cap),W-46,Base+32,20,Mist,1.f);
    Meter(W-309,Base+56,265,S.reload>0.f?S.reload:float(Rounds)/Cap,S.reload>0.f?Orange:White);
    if(S.reload>0.f || Rounds<=Cap/4)
    {
        Box(CX-76,CY+92,152,34,Panel);
        Type(S.reload>0.f?TEXT("RELOADING"):TEXT("[ R ]   RELOAD"),CX,CY+109,18,Orange,.5f);
    }
    const float Gap=(S.gun==1?14.f:7.f)*(1.f-.65f*S.ads)+14.f*S.kick;
    for(int I : {-1,1})
    {
        Box(CX-2,CY+I*(Gap+4)-5,4,10,Ink); Box(CX-1,CY+I*(Gap+4)-4,2,8,White);
        Box(CX+I*(Gap+4)-5,CY-2,10,4,Ink); Box(CX+I*(Gap+4)-4,CY-1,8,2,White);
        if(S.hit>0.f)
        {
            FLinearColor HitTint=S.crit?Orange:White;
            HitTint.A=FMath::Min(1.f,S.hit*2.f);
            for(int J : {-1,1}) Line(CX+I*8,CY+J*8,CX+I*16,CY+J*16,HitTint,3);
        }
    }
    Box(CX-2,CY-2,4,4,Ink); Box(CX-1,CY-1,2,2,White);
    if(S.time-S.lastKill<.85f)
    {
        Box(CX-96,CY+48,192,32,Panel);
        Type(FString::Printf(TEXT("ELIMINATED   x%d"),S.streak),CX,CY+64,18,Orange,.5f);
    }
}
