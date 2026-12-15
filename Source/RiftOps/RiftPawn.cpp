#include "RiftPawn.h"
#include "RiftAudio.h"
#include "RiftStage.h"
#include "Camera/CameraComponent.h"
#include "Components/InputComponent.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"
#include "UnrealClient.h"

ARiftPawn::ARiftPawn()
{
    PrimaryActorTick.bCanEverTick = true;
    Camera = CreateDefaultSubobject<UCameraComponent>(TEXT("View"));
    SetRootComponent(Camera);
    Camera->bUsePawnControlRotation = false;
    bUseControllerRotationYaw = false;
    bUseControllerRotationPitch = false;
    bUseControllerRotationRoll = false;
}

void ARiftPawn::SetupPlayerInputComponent(UInputComponent* Input)
{
    Super::SetupPlayerInputComponent(Input);
    Input->BindAxis(TEXT("RiftLookX"));
    Input->BindAxis(TEXT("RiftLookY"));
}

void ARiftPawn::BeginPlay()
{
    Super::BeginPlay();
    Audio = NewObject<URiftAudio>(this);
    Stage = GetWorld()->SpawnActor<ARiftStage>();
    if (Stage) Stage->Build(Camera);
    RenderFrame(0);
}

void ARiftPawn::EndPlay(const EEndPlayReason::Type Reason)
{
    if (IsValid(Stage)) Stage->Destroy();
    Super::EndPlay(Reason);
}

void ARiftPawn::RenderFrame(float Dt)
{
    if (Sim.phase == Rift::Lobby)
    {
        SetActorLocationAndRotation(FVector(-2200,-450,470), FRotator(-9,15,0));
        Camera->SetFieldOfView(83);
    }
    else
    {
        const float Recoil[] = {.55f,1.9f,1.35f};
        const float Zoom[] = {23,15,44};
        const float Bob = Sim.slide > 0 ? -3.f : 0.f;
        SetActorLocationAndRotation(FVector(Sim.eye.x,Sim.eye.y,Sim.eye.z)*100.,
            FRotator(Sim.pitch+Recoil[Sim.gun]*Sim.kick,Sim.yaw,Bob));
        Camera->SetFieldOfView(96 - Sim.ads*Zoom[Sim.gun] + Sim.kick);
    }
    if (Stage) Stage->Present(Sim,Dt);
    for (int32 I=0; I<Sim.count; ++I) Audio->Play(GetWorld(),Sim.events[I]);
    Sim.count = 0;
}

void ARiftPawn::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    APlayerController* PC = Cast<APlayerController>(GetController());
    if (!PC || !PC->IsLocalController()) return;
    UGameViewportClient* Client = GetWorld()->GetGameViewport();
    if (Client && Client->Viewport && !Client->Viewport->HasFocus())
    {
        if (Sim.phase == Rift::Playing) Sim.phase = Rift::Paused;
        bSkipLook = true;
        return;
    }
    const auto Press = [PC](const FKey& Key){ return PC->WasInputKeyJustPressed(Key); };
    const auto Held = [PC](const FKey& Key){ return PC->IsInputKeyDown(Key); };
    if (Press(EKeys::Equals) || Press(EKeys::Add)) Sim.sensitivity = FMath::Min(2.5f, Sim.sensitivity+.1f);
    if (Press(EKeys::Hyphen) || Press(EKeys::Subtract)) Sim.sensitivity = FMath::Max(.2f, Sim.sensitivity-.1f);

    if (Sim.phase == Rift::Playing || Sim.phase == Rift::Paused)
    {
        if (Press(EKeys::P) || Press(EKeys::Escape))
        {
            Sim.phase = Sim.phase == Rift::Playing ? Rift::Paused : Rift::Playing;
            bSkipLook = true;
            return;
        }
        if (Sim.phase == Rift::Paused)
        {
            if (Press(EKeys::M))
            {
                Sim.start(Sim.mode,StartingGun);
                for (auto& Bot : Sim.bots) Bot = Rift::Bot();
                Sim.phase = Rift::Lobby;
                RenderFrame(0);
            }
            return;
        }
    }
    else
    {
        if (Press(EKeys::Left)) Sim.mode = (Sim.mode+2)%3;
        if (Press(EKeys::Right)) Sim.mode = (Sim.mode+1)%3;
        if (Press(EKeys::Up)) StartingGun = (StartingGun+2)%3;
        if (Press(EKeys::Down)) StartingGun = (StartingGun+1)%3;
        Sim.gun = StartingGun;
        if (Press(EKeys::Enter))
        {
            Sim.start(Sim.mode,StartingGun);
            PC->SetInputMode(FInputModeGameOnly());
            PC->bShowMouseCursor = false;
            bSkipLook = true;
            RenderFrame(0);
        }
        return;
    }

    Rift::Input In;
    In.forward = float(Held(EKeys::W)) - float(Held(EKeys::S));
    In.right = float(Held(EKeys::D)) - float(Held(EKeys::A));
    if (!bSkipLook)
    {
        In.dx = GetInputAxisValue(TEXT("RiftLookX"));
        In.dy = GetInputAxisValue(TEXT("RiftLookY"));
    }
    bSkipLook = false;
    In.fire = Held(EKeys::LeftMouseButton);
    In.ads = Held(EKeys::RightMouseButton);
    In.sprint = Held(EKeys::LeftShift);
    In.jump = Press(EKeys::SpaceBar);
    In.slide = Press(EKeys::C);
    In.pulse = Press(EKeys::Q);
    In.reload = Press(EKeys::R);
    In.level = Press(EKeys::V);
    if (Press(EKeys::One)) In.select=0;
    if (Press(EKeys::Two)) In.select=1;
    if (Press(EKeys::Three)) In.select=2;
    if (Press(EKeys::MouseScrollUp)) In.select=(Sim.gun+2)%3;
    if (Press(EKeys::MouseScrollDown)) In.select=(Sim.gun+1)%3;
    // Subdivide stalls so the clock keeps pace even at 5 FPS. Cap debugger stalls.
    const float Elapsed = FMath::Clamp(DeltaSeconds,0.f,1.f);
    const int32 Steps = FMath::Max(1,FMath::CeilToInt(Elapsed/.05f));
    Rift::Event Pending[64];
    int32 NumPending = 0;
    for (int32 I=0; I<Steps && Sim.phase==Rift::Playing; ++I)
    {
        Sim.step(Elapsed/Steps,In);
        for (int32 J=0; J<Sim.count && NumPending<64; ++J)
            Pending[NumPending++] = Sim.events[J];
        // Mouse deltas and edge-triggered actions belong to the first slice only.
        In.dx = In.dy = 0;
        In.jump = In.slide = In.pulse = In.reload = In.level = false;
        In.select = -1;
    }
    Sim.count = NumPending;
    for (int32 I=0; I<NumPending; ++I) Sim.events[I] = Pending[I];
    RenderFrame(Elapsed);
}
