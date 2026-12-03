// LAST MILE — one survivor's replicated state: who they play, health, where they sit or hide,
// what they carry, their torch, and this match's statistics.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/PlayerState.h"
#include "LMTypes.h"
#include "LMPlayerState.generated.h"

class ALMItem;

UCLASS()
class LASTMILE_API ALMPlayerState : public APlayerState
{
	GENERATED_BODY()
public:
	ALMPlayerState();
	virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const override;
	virtual void CopyProperties(APlayerState* PS) override;

	static constexpr int32 Slots = 4;

	// ---- lobby
	UPROPERTY(Replicated) FName Char;
	UPROPERTY(Replicated) bool bReady = false;

	// ---- match
	UPROPERTY(ReplicatedUsing = OnRep_Hp) ELMHealth Hp = ELMHealth::Healthy;
	UPROPERTY(Replicated) float Bleed = 0.f;          // seconds left while downed
	UPROPERTY(Replicated) int32 Seat = -1;            // 0 driver .. 3, -1 on foot
	UPROPERTY(Replicated) FName HideId;
	UPROPERTY(Replicated) TArray<TObjectPtr<ALMItem>> Inv;
	UPROPERTY(Replicated) int32 Sel = 0;
	UPROPERTY(Replicated) bool bFlash = false;        // owns a torch
	UPROPERTY(Replicated) bool bLight = false;        // torch switched on
	UPROPERTY(Replicated) float Battery = 0.6f;
	UPROPERTY(Replicated) bool bWalkieTalk = false;   // talking on the walkie right now
	UPROPERTY(Replicated) float Rescue = 0.f;         // grabbed: how close to being free (1.6)
	UPROPERTY(Replicated) float Grab = 0.f;
	UPROPERTY(Replicated) bool bConn = true;
	UPROPERTY(Replicated) FLMMatchStats Stats;
	UPROPERTY(Replicated) FString Title;              // given at the end

	// server only
	float Prot = 0.f;
	bool bGenTried = false;
	float Aware = 0.f;
	int32 Blinds = 0;          // how many times this player drove the creature off with the torch
	float LastBlind = -100.f;

	bool Able() const { return Hp == ELMHealth::Healthy || Hp == ELMHealth::Injured; }
	bool Alive() const { return Hp != ELMHealth::Taken && Hp != ELMHealth::Escaped && bConn; }
	ALMItem* Held() const;
	ALMItem* Has(ELMItem K) const;
	FString Nick() const { return GetPlayerName(); }
	class ALMCharacter* Body() const;

	UFUNCTION() void OnRep_Hp();
};
