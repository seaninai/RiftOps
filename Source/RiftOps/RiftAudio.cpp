#include "RiftAudio.h"
#include "RiftSim.h"
#include "Components/AudioComponent.h"
#include "Engine/World.h"
#include "HAL/PlatformTime.h"
#include "Kismet/GameplayStatics.h"
#include "Sound/SoundWaveProcedural.h"
#include <cmath>
#include <cstdint>
#include <vector>

namespace RiftSynthesis
{
constexpr int Rate = 24000;

// Each layer is a decaying pitch sweep blended with one-pole filtered noise.
// Render each distinct cue once. The audio thread only consumes mono PCM.
static std::vector<short> Render(Rift::Event::Kind Kind, int Index)
{
    using E = Rift::Event;
    std::vector<float> Mix;
    std::uint32_t Seed = 81723u;
    auto Layer = [&](float Start, float Length, float Hz, float TailHz,
                     float Tone, float Noise = 0.f, float Cut = .65f)
    {
        const int Offset = static_cast<int>(Start * Rate);
        const int Count = static_cast<int>(Length * Rate);
        if (Mix.size() < static_cast<std::size_t>(Offset + Count))
            Mix.resize(Offset + Count);
        float Phase = 0.f, Filter = 0.f, Sweep = 1.f, Gain = 1.f;
        const float Drop = std::exp(-5.f / Count);
        for (int I = 0; I < Count; ++I)
        {
            Seed = Seed * 1664525u + 1013904223u;
            Filter += Cut * (static_cast<float>(Seed >> 8) / 8388608.f - 1.f - Filter);
            Phase += (TailHz + (Hz - TailHz) * Sweep) * (6.2831853f / Rate);
            const float Attack = I < 24 ? I / 24.f : 1.f;
            const float Release = Count - I < 96 ? (Count - I) / 96.f : 1.f;
            Mix[Offset + I] += Attack * Release * Gain * (Tone * std::sin(Phase) + Noise * Filter);
            Sweep *= Drop * Drop;
            Gain *= Drop;
        }
    };
    switch (Kind)
    {
    case E::Shot:
        Layer(0, .051f, 2900, 660, .34f, 1.1f, .94f);
        if (Index == 1)
        {
            Layer(0, .44f, 195, 47, .92f, 1.45f, .21f);
            Layer(.019f, .32f, 380, 87, .33f, .86f);
            Layer(.29f, .13f, 930, 430, .18f, .54f);
        }
        else if (Index == 2)
        {
            Layer(0, .52f, 230, 52, .87f, .92f, .18f);
            Layer(.002f, .31f, 3160, 280, .37f, .46f);
            Layer(.073f, .49f, 1690, 395, .19f, .13f);
        }
        else
        {
            Layer(0, .2f, 252, 68, .84f, .94f, .34f);
            Layer(.003f, .106f, 1350, 147, .32f);
        }
        break;
    case E::Incoming:
        Layer(0, .19f, 710, 113, .32f, .43f);
        break;
    case E::Hit:
        Layer(0, .073f, 1580, 810, .43f, .58f);
        Layer(.013f, .057f, 2250, 1970, .24f);
        break;
    case E::Kill:
        Layer(0, .21f, 997, 988, .47f, .17f);
        Layer(.042f, .29f, 1480, 1480, .36f);
        Layer(.085f, .28f, 1976, 1976, .25f);
        break;
    case E::Hurt:
        Layer(0, .38f, 166, 42, .88f, 1.33f, .15f);
        Layer(.095f, .25f, 123, 51, .41f);
        break;
    case E::Pulse:
        Layer(0, .75f, 57, 395, .73f, .91f, .19f);
        Layer(.068f, .52f, 1890, 107, .38f);
        break;
    case E::Reload:
        Layer(0, .11f, 680, 215, .28f, .76f);
        Layer(.13f, .24f, 350, 770, .12f, .51f, .34f);
        Layer(.49f, .15f, 910, 140, .42f, .85f);
        Layer(.56f, .09f, 1200, 730, .22f, .55f);
        break;
    case E::Victory:
    case E::Defeat:
    {
        constexpr float Up[] = {392, 494, 587, 784};
        constexpr float Down[] = {392, 330, 294, 196};
        for (int I = 0; I < 4; ++I)
        {
            const float F = Kind == E::Victory ? Up[I] : Down[I];
            Layer(.145f * I, .73f, F, F, .39f);
            Layer(.145f * I, .86f, F / 2, F / 2, .32f);
            Layer(.145f * I, .35f, F * 2, F * 2, .14f);
        }
        break;
    }
    }
    std::vector<short> Result;
    Result.reserve(Mix.size());
    for (float Sample : Mix)
        Result.push_back(static_cast<short>(28000.f * Sample / (1.f + std::abs(Sample))));
    return Result;
}
}

void URiftAudio::Play(UWorld* World, const Rift::Event& Event)
{
    if (!IsValid(World) || World->GetNetMode() == NM_DedicatedServer) return;
    using E = Rift::Event;
    const int32 Index = Event.kind == E::Shot ? FMath::Clamp(Event.value, 0, 2) : 0;
    const int32 Key = static_cast<int32>(Event.kind) * 3 + Index;
    const double Now = FPlatformTime::Seconds();
    const double Gap = Event.kind == E::Incoming ? .065 : .032;
    if (const double* Prev = LastPlayed.Find(Key))
        if (Now - *Prev < Gap) return;
    LastPlayed.Add(Key, Now);

    TArray<int16>& PCM = Clips.FindOrAdd(Key);
    if (PCM.IsEmpty())
    {
        const auto Samples = RiftSynthesis::Render(Event.kind, Index);
        if (Samples.empty()) return;
        PCM.Append(Samples.data(), static_cast<int32>(Samples.size()));
    }

    // A procedural wave's FIFO is consumed destructively. Overlapping plays
    // need separate queues, but share the cached source samples above.
    USoundWaveProcedural* Wave = NewObject<USoundWaveProcedural>(GetTransientPackage());
    Wave->SetSampleRate(RiftSynthesis::Rate);
    Wave->NumChannels = 1;
    Wave->Duration = static_cast<float>(PCM.Num()) / RiftSynthesis::Rate;
    Wave->bLooping = false;
    Wave->QueueAudio(reinterpret_cast<const uint8*>(PCM.GetData()), PCM.Num() * sizeof(int16));
    UAudioComponent* Component = UGameplayStatics::SpawnSound2D(
        World, Wave, .63f, 1.f, 0.f, nullptr, false, true);
    // FIFO underflow alone does not guarantee completion. Explicitly schedule
    // the stop and let SpawnSound2D's auto-destroy release the transient wave.
    if (Component) Component->StopDelayed(Wave->Duration + .025f);
}
