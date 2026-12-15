#include "RiftGameMode.h"
#include "RiftHUD.h"
#include "RiftPawn.h"

ARiftGameMode::ARiftGameMode()
{
    DefaultPawnClass = ARiftPawn::StaticClass();
    HUDClass = ARiftHUD::StaticClass();
}

// The engine's empty Entry map has no PlayerStart. Simulation owns the actual spawn.
AActor* ARiftGameMode::ChoosePlayerStart_Implementation(AController* Player)
{
    return this;
}
