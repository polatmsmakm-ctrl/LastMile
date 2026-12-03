// LAST MILE — the shared state of a match every PC sees: phase, repair progress, the station,
// the barrier puzzle, the evidence, the doors, the ending; and the event stream (sounds, HUD).
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameStateBase.h"
#include "LMTypes.h"
#include "LMGameState.generated.h"

class ALMWorld;
class ALMCar;
class ALMCreature;
class ALMPlayerState;

USTRUCT()
struct FLMDoorState
{
	GENERATED_BODY()
	UPROPERTY() FName Id;
	UPROPERTY() bool bOpen = false;
	UPROPERTY() bool bLocked = false;
};

USTRUCT()
struct FLMFlare
{
	GENERATED_BODY()
	UPROPERTY() FVector At = FVector::ZeroVector;
	UPROPERTY() float Until = 0.f;
};

DECLARE_MULTICAST_DELEGATE_OneParam(FLMOnEvent, const FLMEvent&);

UCLASS()
class LASTMILE_API ALMGameState : public AGameStateBase
{
	GENERATED_BODY()
public:
	ALMGameState();
	virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const override;
	virtual void Tick(float Dt) override;

	// ---- settings of this match (from the lobby)
	UPROPERTY(ReplicatedUsing = OnRep_Setup) int32 Seed = 0;
	UPROPERTY(ReplicatedUsing = OnRep_Setup) ELMNight Night = ELMNight::Clear;
	UPROPERTY(Replicated) ELMDifficulty Difficulty = ELMDifficulty::Normal;

	// ---- progress
	UPROPERTY(Replicated) float T = 0.f;
	UPROPERTY(Replicated) int32 Phase = 1;
	UPROPERTY(Replicated) uint8 Req = 0;
	UPROPERTY(ReplicatedUsing = OnRep_Inst) uint8 Inst = 0;
	UPROPERTY(Replicated) bool bToolsAtCar = false;
	UPROPERTY(ReplicatedUsing = OnRep_Station) bool bGenerator = false;
	UPROPERTY(ReplicatedUsing = OnRep_Station) bool bRadio = false;
	UPROPERTY(ReplicatedUsing = OnRep_Switches) uint8 Switches = 0;
	UPROPERTY(ReplicatedUsing = OnRep_Switches) uint8 Solution = 0;
	UPROPERTY(ReplicatedUsing = OnRep_Barrier) bool bBarrier = false;
	UPROPERTY(Replicated) int32 Evidence = 0;
	UPROPERTY(Replicated) bool bGlovebox = false;
	UPROPERTY(Replicated) bool bMapFound = false;
	UPROPERTY(Replicated) ELMEnding Ending = ELMEnding::None;
	UPROPERTY(ReplicatedUsing = OnRep_Doors) TArray<FLMDoorState> DoorStates;
	UPROPERTY(Replicated) TArray<FLMFlare> Flares;
	UPROPERTY(Replicated) TArray<FName> NotesRead;

	FLMOnEvent OnEvent;
	UFUNCTION(NetMulticast, Reliable) void MulticastEvent(const FLMEvent& Ev);

	// ---- helpers
	ALMWorld* World() const;
	ALMCar* Car() const;
	ALMCreature* Creature() const;
	TArray<ALMPlayerState*> Survivors() const;
	ALMPlayerState* FindPlayer(const FString& Name) const;
	bool AllPartsIn() const { return (Inst & Req) == Req; }
	uint8 Missing() const { return Req & ~Inst; }
	bool DoorOpen(FName Id) const;
	bool DoorLocked(FName Id) const;
	void SetDoorState(FName Id, bool bOpen, bool bLocked);
	TArray<TPair<FString, bool>> Checklist() const;

	UFUNCTION() void OnRep_Setup();
	UFUNCTION() void OnRep_Inst();
	UFUNCTION() void OnRep_Station();
	UFUNCTION() void OnRep_Switches();
	UFUNCTION() void OnRep_Barrier();
	UFUNCTION() void OnRep_Doors();
	void ApplyAll();   // push every replicated state into the world (late joiners, rebuilds)

private:
	mutable TWeakObjectPtr<ALMWorld> WorldCache;
	mutable TWeakObjectPtr<ALMCar> CarCache;
	mutable TWeakObjectPtr<ALMCreature> CreatureCache;
	bool bWorldBuilt = false;
	void EnsureWorld();
};
