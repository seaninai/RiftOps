#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"
#include "RiftSim.h"
#include "RiftPawn.generated.h"

class UCameraComponent;
class ARiftStage;
class URiftAudio;

UCLASS()
class ARiftPawn : public APawn
{
    GENERATED_BODY()
public:
    ARiftPawn();
    virtual void BeginPlay() override;
    virtual void Tick(float DeltaSeconds) override;
    virtual void SetupPlayerInputComponent(UInputComponent* Input) override;
    virtual void EndPlay(const EEndPlayReason::Type Reason) override;

    Rift::Sim Sim;

private:
    UPROPERTY()
    TObjectPtr<UCameraComponent> Camera;
    UPROPERTY()
    TObjectPtr<ARiftStage> Stage;
    UPROPERTY()
    TObjectPtr<URiftAudio> Audio;

    bool bSkipLook = true;
    int32 StartingGun = 0;
    void RenderFrame(float Dt);
};
