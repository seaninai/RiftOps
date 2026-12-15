#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "RiftStage.generated.h"

namespace Rift { struct Sim; }
class UCameraComponent;
class UInstancedStaticMeshComponent;

UCLASS()
class ARiftStage : public AActor
{
    GENERATED_BODY()

public:
    ARiftStage();
    void Build(UCameraComponent* Camera);
    void Present(const Rift::Sim& S, float Dt);

private:
    UPROPERTY()
    TObjectPtr<UCameraComponent> View;

    UPROPERTY()
    TArray<TObjectPtr<UInstancedStaticMeshComponent>> Batches;

    struct FTrail
    {
        FVector A, B;
        float Life;
        int32 Color;
        float Width;
    };
    TArray<FTrail> Trails;
    TArray<TArray<FTransform>> Poses;
    float FlashTime = 0;
    float PulseAge = 10;
    FVector PulseCenter = FVector::ZeroVector;
};
