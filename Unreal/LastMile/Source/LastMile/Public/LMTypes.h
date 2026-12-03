// LAST MILE — shared types and constants.
#pragma once

#include "CoreMinimal.h"
#include "LMTypes.generated.h"

// Unreal units are centimetres. The map is designed in metres (same layout as the iPhone version):
// M(x) converts. Axes: X east, Y north (the road runs along Y, the car drives toward -Y), Z up.
#define LM_M(x) ((x) * 100.0f)

UENUM(BlueprintType)
enum class ELMHealth : uint8 { Healthy, Injured, Downed, Grabbed, Taken, Escaped };

UENUM(BlueprintType)
enum class ELMEngine : uint8 { Running, Failing, Dead, Cranking };

UENUM(BlueprintType)
enum class ELMDifficulty : uint8 { Normal, Hard };

UENUM(BlueprintType)
enum class ELMNight : uint8 { Clear, Rain };

UENUM(BlueprintType)
enum class ELMEnding : uint8 { None, Escape, Lost, Loop, Secret, Fail };

UENUM(BlueprintType)
enum class ELMItem : uint8
{
	None, Flashlight, Battery, Walkie, FuelCan, Toolbox, Medkit, Fuse, CarBattery, EnginePart, Flare,
	KeyWorkshop, KeyControl, EvPhotos, EvTape, EvBadge, Map
};

UENUM(BlueprintType)
enum class ELMCreatureState : uint8
{
	Dormant, Observing, Stalking, Investigating, Hunting, Attacking, Searching, Retreating,
	Disappearing, Circling, Dragging, Ambushing, Flanking, Manifesting
};

// Repair parts (bitmask positions in GameState::Req / Inst)
namespace LMPart { enum : uint8 { CarBattery = 1, Fuse = 2, Fuel = 4, EnginePart = 8 }; }

// Everything that happens and must be seen or heard on every PC.
UENUM()
enum class ELMEv : uint8
{
	None, Msg, Pick, Drop, Evidence, Door, Locked, Unlock, Seat, Hit, Grabbed, Released, Revived, Healed,
	Taken, Battery, Flare, ToolsAtCar, Install, Hood, Generator, GenFail, Radio, Switch, Barrier, Spark,
	Breakdown, Phase, Crank, Station, Horn, Found, CSound, ScareHouse, Scare, End, Glovebox, Reviving, MapFound
};

USTRUCT()
struct FLMEvent
{
	GENERATED_BODY()
	UPROPERTY() ELMEv Kind = ELMEv::None;
	UPROPERTY() FString Who;      // the player it is about
	UPROPERTY() FString By;       // who did it
	UPROPERTY() FVector At = FVector::ZeroVector;
	UPROPERTY() int32 I = 0;
	UPROPERTY() FString S;        // a sound name, a text, a part...
	UPROPERTY() TArray<FString> Audience; // empty = everyone; else only these players hear/see it
};

USTRUCT()
struct FLMMatchStats
{
	GENERATED_BODY()
	UPROPERTY() float Walked = 0.f;      // metres
	UPROPERTY() int32 Picked = 0;
	UPROPERTY() int32 Revives = 0;
	UPROPERTY() int32 Downs = 0;
	UPROPERTY() int32 Parts = 0;
	UPROPERTY() float Hidden = 0.f;      // seconds
	UPROPERTY() float Torch = 0.f;       // seconds of torch on the creature
	UPROPERTY() int32 Escapes = 0;       // 1 if this player got out
	UPROPERTY() int32 Photos = 0;
};

namespace LM
{
	// layout in metres
	constexpr float RoadStartY = 1080.f;
	constexpr float RoadEndY = -500.f;
	constexpr float RoadHalf = 3.75f;
	constexpr float BreakY = 70.f;
	constexpr float BarrierY = -330.f;
	constexpr float EscapeY = -385.f;
	constexpr float CarStartY = 1030.f;
	constexpr float TunnelZ = -6.f;
	constexpr float TunnelX = 40.f;

	inline float RoadX(float Y)
	{
		if (Y < 140.f) return 0.f;
		const float K = FMath::Clamp((Y - 140.f) / 160.f, 0.f, 1.f);
		return 18.f * FMath::Sin((Y - 140.f) / 330.f * PI) * K * K * (3.f - 2.f * K);
	}
	inline FVector2D RoadDir(float Y) // the way the car drives (toward -Y), in metres
	{
		const float DX = RoadX(Y - 1.f) - RoadX(Y + 1.f);
		return FVector2D(DX, -2.f).GetSafeNormal();
	}
	FString ItemName(ELMItem K);
	bool IsEvidence(ELMItem K);
	bool TakesSlot(ELMItem K);
	FString UseLabel(ELMItem K);
	FString PartName(uint8 Part);
	FString CharName(FName Char);
	FString PhaseText(int32 Phase);
	FString EndingTitle(ELMEnding E);
	FString EndingStory(ELMEnding E);
	bool IsMale(FName Char);
	extern const TArray<FName> Chars;
}
