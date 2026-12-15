#pragma once

#include "CoreMinimal.h"
#include "UObject/Object.h"
#include "RiftAudio.generated.h"

class UWorld;
namespace Rift { struct Event; }

UCLASS()
class URiftAudio : public UObject
{
    GENERATED_BODY()

public:
    void Play(UWorld* World, const Rift::Event& Event);

private:
    TMap<int32, TArray<int16>> Clips;
    TMap<int32, double> LastPlayed;
};
