// LAST MILE — the rules (server). Port of the iPhone version's Match: every request is checked here;
// bleeding, grabs, the story beats and phases, the scare director, difficulty, stats, titles, endings.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "LMTypes.h"
#include "LMCharacter.h"
#include "LMGameMode.generated.h"

class ALMGameState;
class ALMPlayerState;
class ALMWorld;
class ALMCar;
class ALMCreature;
class ALMItem;

UCLASS()
class LASTMILE_API ALMGameMode : public AGameModeBase
{
	GENERATED_BODY()
public:
	ALMGameMode();
	virtual void InitGame(const FString& MapName, const FString& Options, FString& ErrorMessage) override;
	virtual void InitGameState() override;
	virtual void PostLogin(APlayerController* PC) override;
	virtual void Logout(AController* C) override;
	virtual void Tick(float Dt) override;
	virtual AActor* ChoosePlayerStart_Implementation(AController* Player) override;
	virtual void HandleSeamlessTravelPlayer(AController*& C) override;

	// ---- for the creature and the pawns
	ALMGameState* G() const;
	ALMWorld* W() const;
	ALMCar* Car() const;
	ALMCreature* Creature() const;
	void Request(ALMPlayerState* P, const FLMReq& R);
	void HitPlayer(ALMPlayerState* P);
	bool GrabPlayer(ALMPlayerState* P);
	void ReleasePlayer(ALMPlayerState* P, const FString& Why);
	void PullFromHide(ALMPlayerState* P);
	void SetDoor(FName Id, bool bOpen, const FString& By);
	void Noise(const FVector& At, float RadiusM);
	void Ev(FLMEvent E);
	TMap<TWeakObjectPtr<ALMPlayerState>, TArray<FVector>> Crumbs;

private:
	bool bStarted = false;
	FRandomStream Rng;
	int32 NextItem = 1;
	TArray<TPair<FVector, float>> Noises;   // (position, radius) with time in Times
	TArray<float> NoiseT;
	float CrumbT = 0.f, GenNoiseT = 0.f, StepNoiseT = 0.f, ScareT = 60.f, BatteryT = 0.f;
	bool bHouseDone = false, bHitchDone = false, bBreakdownDone = false, bCrossDone = false;
	float DriveT = 0.f;
	float WipeSince = -1.f;
	float EndT = -1.f;
	float FailT = -1.f;
	TMap<TWeakObjectPtr<ALMPlayerState>, FVector> LastPos;
	ELMDifficulty Difficulty = ELMDifficulty::Normal;
	ELMNight Night = ELMNight::Clear;

	void Start();
	void Randomize();
	ALMItem* Spawn(ELMItem K, const FVector& At);
	void PlaceInSeat(ALMPlayerState* P, int32 Seat);
	void Unseat(ALMPlayerState* P);
	FName PickChar(ALMPlayerState* P) const;

	bool Near(ALMPlayerState* P, const FVector& At, float RM) const;
	FVector PosOf(const ALMPlayerState* P) const;
	int32 FreeSlots(const ALMPlayerState* P) const;
	void Consume(ALMPlayerState* P, ALMItem* I);
	void DropAll(ALMPlayerState* P);
	void Unhide(ALMPlayerState* P);

	void RqPick(ALMPlayerState* P, ALMItem* I);
	void RqDrop(ALMPlayerState* P, int32 Slot, const FVector& At);
	void RqUse(ALMPlayerState* P, int32 Slot);
	void RqDoor(ALMPlayerState* P, FName Id);
	void RqHide(ALMPlayerState* P, FName Id);
	void RqSeat(ALMPlayerState* P, int32 Seat);
	void RqAct(ALMPlayerState* P, FName Id, int32 I);
	void RqRevive(ALMPlayerState* P, const FString& Who, bool bDone);

	void Story(float Dt);
	void ScareDirector(float Dt);
	void SetPhase(int32 P);
	void HouseScare();
	void CheckEnd(float Dt);
	void End(ELMEnding E);
	void AssignTitles();
	bool HasAny(ELMItem K) const;
	FLMEvent Make(ELMEv K, const FString& Who = FString(), const FString& By = FString(), const FString& S = FString(), int32 I = 0, FVector At = FVector::ZeroVector) const;
};
