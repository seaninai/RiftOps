#pragma once
#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "RiftGameMode.generated.h"

UCLASS()
class ARiftGameMode : public AGameModeBase
{
    GENERATED_BODY()
public:
    ARiftGameMode();
    virtual AActor* ChoosePlayerStart_Implementation(AController* Player) override;
};
