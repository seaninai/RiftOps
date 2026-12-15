#include "RiftStage.h"
#include "RiftSim.h"
#include "Camera/CameraComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/SceneComponent.h"
#include "Components/SkyAtmosphereComponent.h"
#include "Components/SkyLightComponent.h"
#include "Engine/StaticMesh.h"
#include "Materials/Material.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "UObject/UObjectGlobals.h"

namespace RiftVisual
{
    // All layout coordinates are metres. Engine primitives have a 100 cm span.
    enum Paint { Ice, Bone, Slate, Carbon, Glass, Safety, Aqua, Gold, Red, Rock, PaintCount };
    enum Model { Block, Round, Tube, Peak, ModelCount };
    constexpr int32 Slots = PaintCount * ModelCount;
    const uint32 Palette[PaintCount] = {
        0xe7f2ff,0xd3dadb,0x485c71,0x182233,0x194263,
        0xff6017,0x25e4ff,0xffcb29,0xff303e,0x79899e
    };
    FVector M(const Rift::V& V) { return FVector(V.x,V.y,V.z); }

    struct FParts
    {
        TArray<TArray<FTransform>>& Data;
        FTransform Basis = FTransform::Identity;

        void Add(int32 C, FVector P, FVector Size, FRotator R = FRotator::ZeroRotator, int32 Shape = Block)
        {
            Data[C + Shape*PaintCount].Add(FTransform(R,P*100.,Size)*Basis);
        }
        void Rod(int32 C,FVector A,FVector B,double D)
        {
            const FVector V=B-A;
            if(V.SizeSquared()>0.000001)
                Add(C,(A+B)*.5,FVector(V.Size(),D,D),V.Rotation());
        }
        void Ring(int32 C,FVector P,double R,double D,int32 Count)
        {
            for(int32 I=0;I<Count;++I)
            {
                const double A=2.*PI*I/Count;
                Add(C,P+FVector(FMath::Cos(A)*R,FMath::Sin(A)*R,0),
                    FVector(D,6.32*R/Count,D*.5),FRotator(0,360.*I/Count,0));
            }
        }
    };
}

ARiftStage::ARiftStage()
{
    PrimaryActorTick.bCanEverTick=false;
    SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("StageRoot")));
    RootComponent->SetMobility(EComponentMobility::Movable);
}

void ARiftStage::Build(UCameraComponent* Camera)
{
    using namespace RiftVisual;
    if(!Camera || View) return;
    View=Camera;

    auto Attach=[this](USceneComponent* Part)
    {
        Part->SetMobility(EComponentMobility::Movable);
        Part->SetupAttachment(RootComponent);
        Part->RegisterComponent();
    };
    auto* Air=NewObject<USkyAtmosphereComponent>(this);
    Attach(Air);
    auto* Sun=NewObject<UDirectionalLightComponent>(this);
    Sun->SetRelativeRotation(FRotator(-44,32,0));
    Sun->SetAtmosphereSunLight(true);
    Sun->SetIntensity(10.f);
    Sun->SetLightColor(FLinearColor(1.f,.92f,.81f));
    Attach(Sun);
    auto* Bounce=NewObject<UDirectionalLightComponent>(this);
    Bounce->SetRelativeRotation(FRotator(-27,210,0));
    Bounce->SetAtmosphereSunLight(false);
    Bounce->SetCastShadows(false);
    Bounce->SetLightColor(FLinearColor(.51f,.69f,1.f));
    Bounce->SetIntensity(2.f);
    Attach(Bounce);
    auto* Haze=NewObject<UExponentialHeightFogComponent>(this);
    Haze->SetFogDensity(.018f);
    Haze->SetStartDistance(3200.f);
    Attach(Haze);
    auto* Sky=NewObject<USkyLightComponent>(this);
    Attach(Sky);
    Sky->RecaptureSky();

    const TCHAR* Paths[]={
        TEXT("/Engine/BasicShapes/Cube.Cube"),TEXT("/Engine/BasicShapes/Sphere.Sphere"),
        TEXT("/Engine/BasicShapes/Cylinder.Cylinder"),TEXT("/Engine/BasicShapes/Cone.Cone")
    };
    auto* Master=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"));
    if(!ensure(Master)) return;
    UMaterialInstanceDynamic* Colors[PaintCount];
    for(int32 C=0;C<PaintCount;++C)
    {
        const uint32 P=Palette[C];
        Colors[C]=UMaterialInstanceDynamic::Create(Master,this);
        Colors[C]->SetVectorParameterValue(TEXT("Color"),FLinearColor::FromSRGBColor(
            FColor(uint8(P>>16),uint8(P>>8),uint8(P))));
    }
    for(int32 Pass=0;Pass<2;++Pass)
    {
        for(const TCHAR* Path:Paths)
        {
            auto* Mesh=LoadObject<UStaticMesh>(nullptr,Path);
            if(!ensure(Mesh)) return;
            for(auto* Color:Colors)
            {
                auto* Batch=NewObject<UInstancedStaticMeshComponent>(this);
                Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
                Batch->SetGenerateOverlapEvents(false);
                Batch->SetCanEverAffectNavigation(false);
                Batch->SetStaticMesh(Mesh);
                Batch->SetMaterial(0,Color);
                Batch->SetCastShadow(Pass==0);
                Attach(Batch);
                Batches.Add(Batch);
            }
        }
    }

    Poses.SetNum(Slots);
    FParts P{Poses};
    P.Add(Ice,{0,0,-.4},{83,83,.8});
    FRandomStream Noise(817);
    for(int32 J=0;J<100;++J)
    {
        const double A=2.*PI*J/100.;
        const FVector Dir(FMath::Cos(A),FMath::Sin(A),0);
        const double R=Noise.FRandRange(86,180);
        const double H=R*Noise.FRandRange(.27f,.72f);
        const double W=Noise.FRandRange(43,92);
        FVector Base=R*Dir;
        const FRotator Tilt(Noise.FRandRange(-17,17),A*57.296,Noise.FRandRange(-12,12));
        const FVector Axis=Tilt.RotateVector(FVector::UpVector);
        P.Add(J%2?Rock:Slate,Base+Axis*(H*.5-8),{W,W,H},Tilt,Peak);
        P.Add(Ice,Base+Axis*(H*.71-7),{W*.59,W*.59,H*.6},Tilt,Peak);
        for(int32 K=0;K<3;++K)
        {
            const FVector B=Dir*(Noise.FRandRange(42,59)/FMath::Max(FMath::Abs(Dir.X),FMath::Abs(Dir.Y)));
            const FRotator Ang(Noise.FRandRange(18,55),A*57.296,Noise.FRandRange(-27,27));
            const FVector Size(9,8,Noise.FRandRange(6,23));
            P.Add(Rock,B,Size,Ang);
            P.Add(Ice,B+Ang.RotateVector({0,0,Size.Z*.5}),{9.2,8.2,.65},Ang);
        }
    }
    for(int32 I=-31;I<=31;++I)
    {
        for(int32 S:{-1,1})
        {
            for(double Offset:{-1.,1.})
                P.Add(Rock,{double(I),S*6.+Offset,.003},{.36,.29,.006},FRotator(0,S*13.,0));
            if(I%2==0)
            {
                P.Add(Carbon,{I*1.,32.*S,.56},{.13,.14,1.12});
                P.Add(Carbon,{32.*S,I*1.,.56},{.14,.13,1.12});
                P.Add(Gold,{I*1.,30.5*S,.008},{1.4,.15,.014});
            }
        }
    }
    for(int32 S:{-1,1})
        for(double Z:{.45,1.04})
        {
            P.Add(Z>.5?Gold:Slate,{0,32.*S,Z},{64,.1,.1});
            P.Add(Z>.5?Gold:Slate,{32.*S,0,Z},{.1,64,.1});
        }

    for(int32 I=0;I<Rift::WallCount;++I)
    {
        const auto& B=Rift::Walls[I];
        const double W=B.w,D=B.d,H=B.h;
        const int32 Stripe=I%3?Safety:Glass;
        P.Basis=FTransform(FVector(B.x*100.,B.y*100.,0));
        P.Add(H>5?Bone:H>2?Stripe:Slate,{0,0,H*.5},{W,D,H});
        P.Add(Ice,{0,0,H+.046},{W+.08,D+.08,.096});
        P.Add(Carbon,{0,0,.105},{W+.06,D+.06,.21});
        for(int32 S:{-1,1})
        {
            for(int32 T:{-1,1})
                P.Add(Carbon,{W*.49*S,D*.49*T,H*.5},{.18,.18,H});
            if(H>5)
            {
                if(S>0) P.Add(Stripe,{0,0,H-.34},{W+.2,D+.2,.61});
                if(S>0) P.Add(Carbon,{0,0,H-1.42},{W+.09,D+.09,1.05});
                for(double J=-W*.5+.8;J<W*.5-.4;J+=1.36)
                    P.Add(Glass,{J,S*(D*.5+.06),H-1.42},{1.22,.84*.1,.85});
                for(double J=-D*.5+.8;J<D*.5-.4;J+=1.36)
                    P.Add(Glass,{S*(W*.5+.06),J,H-1.42},{.08,1.22,.85});
                P.Add(Stripe,{-W*.25,D*.5*S,H*.44},{W*.28,.23,H*.88});
                P.Add(Carbon,{W*.19,D*.5*S,1.6},{3.56,.24,3.2});
                for(int32 J=0;J<12;++J)
                    P.Add(Slate,{W*.19,(D*.5+.13)*S,.2+J*.24},{3.14,.09,.21});
                P.Add(Aqua,{W*.19,(D*.5+.14)*S,3.15},{2,.08,.07});
                P.Add(Slate,{W*.24*S,0,H+.58},{2.54,2.1,1.1});
                P.Add(Ice,{W*.24*S,0,H+1.16},{2.65,2.21,.1});
            }
            else if(H>2)
            {
                for(double J=-W*.5+.24;J<W*.5;J+=.37)
                    P.Add(Stripe,{J,D*.5*S,H*.5},{.15,.14,H-.3});
                for(double J=-D*.5+.24;J<D*.5;J+=.37)
                    P.Add(Stripe,{W*.5*S,J,H*.5},{.14,.15,H-.3});
                P.Add(Bone,{W*.26*S,0,H*.5},{.07,D+.21,H-.2});
                if(S>0) P.Add(Carbon,{0,0,H-.09},{W+.14,D+.14,.18});
            }
            else
            {
                P.Add(Carbon,{W*.33*S,0,H*.5},{.15,D+.07,H+.06});
                P.Add(Gold,{W*.5*S,0,H*.58},{.055,.61,.12});
            }
        }
    }
    P.Basis=FTransform::Identity;
    P.Add(Slate,{38,3,7},{6,6,14},FRotator::ZeroRotator,Tube);
    P.Add(Safety,{38,3,13},{8,8,1},FRotator::ZeroRotator,Tube);
    P.Add(Bone,{38,3,17.4},{10,10,10},FRotator::ZeroRotator,Round);
    for(int32 S:{-1,1})
    {
        for(int32 I=0;I<9;++I)
        {
            const double Y=S*24.;
            P.Rod(Safety,{36,Y-1,I*2.},{36,Y+1,I*2.+2},.14);
            P.Rod(Bone,{36,Y+1,I*2.},{36,Y-1,I*2.+2},.14);
            P.Add(Slate,{36,Y+1,I*2.+1},{.2,.2,2});
            P.Add(Slate,{36,Y-1,I*2.+1},{.2,.2,2});
        }
        P.Add(Red,{36,24.*S,18.3},{.45,2.5,.4});
    }
    for(int32 I=0;I<Slots;++I)
        if(Poses[I].Num()) Batches[I]->AddInstances(Poses[I],false,false,false);
}

void ARiftStage::Present(const Rift::Sim& S,float Dt)
{
    using namespace RiftVisual;
    if(!View || Batches.Num()!=Slots*2) return;
    for(auto& List:Poses) List.Reset();
    FParts P{Poses};
    if(S.mode==1 && S.phase!=Rift::Lobby)
    {
        const FVector Z=M(S.zone)+FVector(0,0,.052);
        P.Ring(Carbon,Z,4,.28,80);
        P.Ring(S.inside?Aqua:Gold,Z+FVector(0,0,.045),4,.16,80);
        for(int32 I=0;I<8;++I)
        {
            const double A=PI*I/4;
            P.Add(S.inside?Aqua:Gold,Z+FVector(4*FMath::Cos(A),4*FMath::Sin(A),.31),
                {.09,.09,.63});
        }
    }

    for(const auto& Bot:S.bots)
    {
        if(Bot.hp<=0 && Bot.death<=0) continue;
        const double Fall=Bot.hp>0?0.:FMath::Clamp((1.15-Bot.death)*3.,0.,1.);
        const double W=Bot.type==2?1.27:Bot.type==1?.86:1.;
        const double Stride=FMath::Sin(S.time*(Bot.type==1?16.:9.)+Bot.pos.y)*.17;
        const int32 Shell=Bot.flash>0?Ice:Bot.type==2?Safety:Bot.type==1?Gold:Red;
        P.Basis=FTransform(FRotator(90*Fall,Bot.yaw,0),
            M(Bot.pos)*100.+FVector(0,0,Fall*23.));
        P.Add(Carbon,{0,0,.95},{.39,.45*W,.42});
        P.Add(Shell,{0,0,1.27},{.47,.56*W,.46});
        P.Add(Carbon,{.22,0,1.31},{.08,.41*W,.21});
        P.Add(Gold,{.27,0,1.33},{.03,.22,.07});
        P.Add(Slate,{-.26,0,1.23},{.21,.48*W,.56});
        P.Add(Carbon,{.04,0,1.68},{.39,.385,.39},FRotator::ZeroRotator,Round);
        P.Add(Shell,{.04,0,1.79},{.37,.39,.15});
        P.Add(Gold,{.23,0,1.685},{.05,.31,.082});
        for(int32 K:{-1,1})
        {
            const double Y=.17*W*K;
            const FVector Knee(.08+Stride*K*.5,Y,.47);
            P.Rod(Slate,{0,Y,.87},Knee,.205);
            P.Rod(Carbon,Knee,{Stride*K,Y,.12},.19);
            P.Add(Shell,Knee,{.24,.23,.21});
            P.Add(Carbon,{Stride*K+.06,Y,.085},{.32,.235,.17});
            P.Add(Shell,{0,Y*2.15,1.35},{.33,.24,.31});
            P.Rod(Carbon,{0,Y*2.1,1.27},{.12,Y*2.1,1.04},.17);
            P.Rod(Slate,{.12,Y*2.1,1.04},{.51,.1*K,1.25},.16);
        }
        P.Add(Carbon,{.535,0,1.24},{.61,.185,.21});
        P.Add(Red,{.85,0,1.24},{.05,.135,.135});
    }

    if(S.phase==Rift::Lobby || (S.phase==Rift::Playing && S.time==0.f))
    {
        Trails.Reset();
        FlashTime=0;
        PulseAge=10;
    }
    const float Step=S.phase==Rift::Paused?0.f:Dt;
    FlashTime-=Step;
    PulseAge+=Step;
    const float Dip=FMath::Min(1.f,S.reload*5.f);
    const double Bob=.007*FMath::Sin(S.time*4.);
    const FVector Offset(.37-.052*S.kick,.205*(1-S.ads),-.186+.061*S.ads-.095*Dip+Bob);
    const FTransform Equip=FTransform(FRotator(4.*S.kick-18.*Dip,0,-34.*Dip),Offset*100.)*
        View->GetComponentTransform();
    const double Length=S.gun==2?.59:S.gun==1?.34:.44;
    const FVector Tip=Equip.TransformPosition(FVector((Length+.05)*100.,0,0))*.01;
    for(auto& T:Trails) T.Life-=Step;
    Trails.RemoveAll([](const FTrail& T){return T.Life<=0;});
    for(int32 I=0;I<S.count && S.phase==Rift::Playing;++I)
    {
        const auto& E=S.events[I];
        const FVector End=M(E.to);
        if(E.kind==Rift::Event::Shot)
        {
            FlashTime=.048f;
            Trails.Add(FTrail{Tip,End,.067f,Aqua,.016f});
        }
        else if(E.kind==Rift::Event::Incoming)
            Trails.Add(FTrail{M(E.from),End,.096f,Safety,.026f});
        else if(E.kind==Rift::Event::Pulse)
        {
            PulseCenter=M(S.eye);
            PulseCenter.Z=.18;
            PulseAge=0;
        }
        else if(E.kind==Rift::Event::Hit || E.kind==Rift::Event::Kill)
        {
            for(int32 J=0;J<10;++J)
            {
                const FVector V(FMath::Cos(4.*J),FMath::Sin(4.*J),FMath::Sin(8.*J)+.23);
                Trails.Add(FTrail{End+V*.11,End+V*(E.kind==Rift::Event::Kill?.63:.31),.117f,
                    J%2?Gold:Ice,.034f});
            }
        }
    }
    P.Basis=FTransform::Identity;
    if(PulseAge<.62f) P.Ring(Aqua,PulseCenter,.42+PulseAge*23.,.135,72);
    for(const auto& T:Trails) P.Rod(T.Color,T.A,T.B,T.Width*FMath::Min(1.f,T.Life*21.f));
    if(S.phase==Rift::Playing || S.phase==Rift::Paused)
    {
        P.Basis=Equip;
        const int32 Accent=S.gun==2?Gold:S.gun==1?Safety:Aqua;
        P.Add(Carbon,{.085,0,0},{.43,.123,.133});
        P.Add(Bone,{.08,0,.038},{.345,.128,.073});
        P.Add(Slate,{Length*.56,0,0},{Length*.92,.096,.106});
        P.Add(Accent,{Length-.025,0,0},{.057,.115,.119});
        P.Add(Carbon,{Length+.017,0,0},{.044,.092,.096});
        for(int32 I=0;I<6;++I)
            P.Add(Slate,{.025*I,0,.079},{.014,.102,.017});
        for(int32 K:{-1,1})
        {
            P.Add(Accent,{.13,.066*K,.039},{.19,.006,.014});
            P.Add(Carbon,{.16,.038*K,.096},{.027,.013,.046});
        }
        P.Add(Accent,{-.132,0,.008},{.06,.104,.033});
        P.Rod(Slate,{-.13,-.23,-.27},{.25,-.06,-.096},.11);
        P.Add(Carbon,{.25,-.04,-.069},{.14,.135,.12},FRotator(0,15,0),Round);
        if(FlashTime>0)
            P.Add(Accent,{Length+.112,0,0},{.19,.13,.13},FRotator::ZeroRotator,Round);
    }

    // Dynamic instances retain their buffers whenever group size is unchanged.
    for(int32 I=0;I<Slots;++I)
    {
        auto* Batch=Batches[I+Slots].Get();
        const auto& List=Poses[I];
        if(Batch->GetInstanceCount()!=List.Num())
        {
            Batch->ClearInstances();
            if(List.Num()) Batch->AddInstances(List,false,false,false);
        }
        else if(List.Num())
            Batch->BatchUpdateInstancesTransforms(0,List,false,true,true);
    }
}
