// LAST MILE — THE WANDERER. A tall pale thing on a stretched human skeleton.
// Its brain runs on the server only. It can show itself to one survivor and stay invisible
// (and silent) to the others — and come for one of those others when they least expect it.
// It ambushes where the team must go next, flanks whoever keeps it in their torchlight,
// remembers who blinded it and where people hid, has a different temper every night, and
// calls out in your friends' voices.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Character.h"
#include "LMTypes.h"
#include "LMCreature.generated.h"

class ALMGameMode;
class ALMPlayerState;
class UMaterialInstanceDynamic;
class UAudioComponent;

UENUM()
enum class ELMTemper : uint8 { Patient, Aggressive, Trickster };

UCLASS()
class LASTMILE_API ALMCreature : public ACharacter
{
	GENERATED_BODY()
public:
	ALMCreature();
	virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const override;
	virtual void BeginPlay() override;
	virtual void Tick(float Dt) override;

	// ---- replicated look
	UPROPERTY(Replicated) ELMCreatureState State = ELMCreatureState::Dormant;
	UPROPERTY(Replicated) bool bShown = false;                         // fading in (true) or out
	UPROPERTY(Replicated) bool bShowAll = true;                        // false: only ShownTo see it
	UPROPERTY(Replicated) TArray<TObjectPtr<APlayerState>> ShownTo;
	UPROPERTY(Replicated) FName Anim = "idle";
	UPROPERTY(Replicated) float AnimRate = 1.f;
	UPROPERTY(Replicated) float Tilt = 0.f;
	UPROPERTY(Replicated) TObjectPtr<APlayerState> Holding;            // who it drags

	bool IsShownTo(const APlayerState* P) const;   // can this player see (and hear) it right now
	float Fade = 0.f;
	FVector HoldPoint() const;
	FVector Eye() const { return GetActorLocation() + FVector(0, 0, 105); }

	// ---- the brain (server)
	void Init(ALMGameMode* InMode, int32 Seed, ELMDifficulty D);
	void Brain(float Dt);
	void Cue(FName Kind, const FVector& At);
	void OnPhase(int32 P);
	void SawHide(ALMPlayerState* P, FName Hide);
	void Blinded(ALMPlayerState* P);
	void Retreat();
	void ShadowCross(const FVector& From, const FVector& To);   // the scare director: across the headlights
	ELMTemper Temper = ELMTemper::Patient;
	TArray<TPair<FVector, float>> Noises;    // filled by the mode: (position, radius)

private:
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> SkinMat;
	UPROPERTY() TObjectPtr<UAudioComponent> BreathSnd;
	TWeakObjectPtr<ALMGameMode> Mode;
	FRandomStream Rng;
	ELMDifficulty Diff = ELMDifficulty::Normal;
	int32 Phase = 1;
	float StT = 0.f;
	TWeakObjectPtr<ALMPlayerState> Target;
	FVector TargetPos = FVector::ZeroVector;
	TArray<FVector> PathPts;
	int32 PathI = 0;
	TMap<TWeakObjectPtr<ALMPlayerState>, float> Aware;
	TMap<TWeakObjectPtr<ALMPlayerState>, FName> HiddenSeen;
	TMap<FName, int32> HideUses;            // it learns the favourite hiding places
	float LitOn = 0.f;
	float Cooldown = 25.f;
	float AttackCd = 0.f;
	float PerceptT = 0.f;
	float StuckT = 0.f;
	FVector StuckAt = FVector::ZeroVector;
	float ActT = 0.f;
	float LookT = 0.f;
	float LostT = 0.f;
	float CircleA = 0.f;
	float KnockT = 0.f;
	float SoundT = 30.f;
	float StepT = 0.f;
	float WindupT = 0.f;
	TSet<FName> CuesDone;
	FVector CrossTo = FVector::ZeroVector;
	FVector AmbushAt = FVector::ZeroVector;

	// helpers
	ALMGameMode* M() const { return Mode.Get(); }
	TArray<ALMPlayerState*> Players() const;
	FVector PosOf(const ALMPlayerState* P) const;
	FRotator ViewOf(const ALMPlayerState* P) const;
	float Aggression() const;
	float SpeedK() const { return Diff == ELMDifficulty::Hard ? 1.12f : 1.f; }
	void Enter(ELMCreatureState S);
	void Place(const FVector& P);
	void LookToward(const FVector& P);
	void Show(bool bOn, ALMPlayerState* Only = nullptr);
	void ShowEveryone();
	void PlayAnim(FName A, float Rate = 1.f) { Anim = A; AnimRate = Rate; }
	void Perceive(float Dt);
	bool CanSee(const FVector& P, float MaxD) const;
	bool SeenBy(const ALMPlayerState* P, float MinDot = 0.5f) const;
	bool SeenByAny() const;
	bool TorchOnMe(ALMPlayerState** Who = nullptr) const;
	void Hunt(ALMPlayerState* P);
	void Vanish();
	float MinPlayerDist(const FVector& P) const;
	void Go(const FVector& To);
	bool Follow(float Dt, float SpeedMs, FName A, float Rate = 1.f);
	void MoveDir(const FVector& Dir, float SpeedMs);
	void DoorCheck();
	bool AppearNear(const FVector& Near, float Dist, bool bBehind = false, const ALMPlayerState* Of = nullptr);
	void Sound(FName S, const FVector& At, const ALMPlayerState* About = nullptr, bool bOnlyWhoSees = false, const ALMPlayerState* Except = nullptr);
	void Decide();
	void KnockNear(const FVector& P);
	void Mimic(const FVector& Near);
	bool PlanAmbush();
	FVector DragPoint() const;
	void AmbientSounds(float Dt);
	void UpdateLook(float Dt);   // every PC

	void SDormant(float Dt);
	void SObserving(float Dt);
	void SStalking(float Dt);
	void SInvestigating(float Dt);
	void SHunting(float Dt);
	void SAttacking(float Dt);
	void SSearching(float Dt);
	void SRetreating(float Dt);
	void SDisappearing(float Dt);
	void SCircling(float Dt);
	void SDragging(float Dt);
	void SAmbushing(float Dt);
	void SFlanking(float Dt);
	void SManifesting(float Dt);
};
