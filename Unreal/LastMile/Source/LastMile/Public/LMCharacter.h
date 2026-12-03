// LAST MILE — a survivor. First person for its owner (camera, torch, hands with the held item),
// a full animated body for everyone else. Movement is Unreal's own (predicted, replicated); every
// game action goes to the server as a request that the rules check.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Character.h"
#include "LMTypes.h"
#include "LMCar.h"
#include "LMCharacter.generated.h"

class UCameraComponent;
class USpotLightComponent;
class UStaticMeshComponent;
class UAudioComponent;
class ALMPlayerState;
class ALMGameState;
class ALMItem;

// One request to the rules.
USTRUCT()
struct FLMReq
{
	GENERATED_BODY()
	UPROPERTY() FName K;                       // pick, drop, use, sel, door, hide, unhide, seat, act, revive, torch, struggle, note, walkie, station, horn, lights
	UPROPERTY() FName Id;
	UPROPERTY() int32 I = 0;
	UPROPERTY() bool B = false;
	UPROPERTY() FVector_NetQuantize At;
	UPROPERTY() TObjectPtr<AActor> Obj;
};

// Something you can do right now, under the crosshair.
struct FLMCandidate
{
	FLMReq Req;
	FString Label;
	FVector At = FVector::ZeroVector;
	float Hold = 0.f;      // seconds to hold; 0 = a tap
	float Score = 0.f;
	FName Sound;           // a loop while holding
};

UCLASS()
class LASTMILE_API ALMCharacter : public ACharacter
{
	GENERATED_BODY()
public:
	ALMCharacter();
	virtual void BeginPlay() override;
	virtual void Tick(float Dt) override;
	virtual void OnRep_PlayerState() override;
	virtual void PossessedBy(AController* C) override;

	// ---- input (owner)
	void InMove(const FVector2D& V) { MoveIn = V; }
	void InLook(const FVector2D& V);
	void InSprint(bool b) { bWantSprint = b; }
	void InCrouch();
	void InJump();
	void InInteract(bool bDown);
	void InUse();
	void InDrop();
	void InSlot(int32 I);
	void InCycle(int32 Dir);
	void InTorch();
	void InStruggle();
	void InHorn();
	void InStation();
	void InLights();
	void InWalkie(bool bDown);

	// ---- state
	ALMPlayerState* PS() const;
	ALMGameState* GS() const;
	UCameraComponent* Cam() const { return Camera; }
	FVector EyePos() const;
	FRotator ViewRot() const;
	void OnHpChanged();
	const FLMCandidate* Focus() const { return FocusIdx >= 0 && FocusIdx < Cands.Num() ? &Cands[FocusIdx] : nullptr; }
	float HoldProgress() const { return HoldT > 0.f && HoldNeed > 0.f ? HoldT / HoldNeed : 0.f; }
	float Stamina = 9.f;
	float Fear = 0.f;           // 0..1 the creature is close and seen
	float Yaw = 180.f, Pitch = 0.f;
	bool bPhotoMode = false;
	FName ReadingNote;

	// ---- server
	UFUNCTION(Server, Reliable) void ServerReq(const FLMReq& R);
	UFUNCTION(Server, Unreliable) void ServerCar(const FLMCarRep& R);
	UFUNCTION(Client, Unreliable) void ClientSnap(FVector_NetQuantize At);
	void ServerSnapTo(const FVector& At);    // server: move this pawn (and its owner's copy) somewhere

	void Send(FName K, FName Id = NAME_None, int32 I = 0, bool B = false, AActor* Obj = nullptr, FVector At = FVector::ZeroVector);

private:
	UPROPERTY() TObjectPtr<UCameraComponent> Camera;
	UPROPERTY() TObjectPtr<USceneComponent> TorchPivot;
	UPROPERTY() TObjectPtr<USpotLightComponent> Torch;
	UPROPERTY() TObjectPtr<USpotLightComponent> TorchSpill;
	UPROPERTY() TObjectPtr<USceneComponent> Hands;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> HandsMesh;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> HeldMesh;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> TorchMesh;
	UPROPERTY() TObjectPtr<UAudioComponent> Steps;
	UPROPERTY() TObjectPtr<UAudioComponent> Breath;
	UPROPERTY() TObjectPtr<UAudioComponent> HoldLoop;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> RemoteTorchMesh;

	FVector2D MoveIn = FVector2D::ZeroVector;
	bool bWantSprint = false;
	bool bCrouchOn = false;
	bool bInteractDown = false;
	TArray<FLMCandidate> Cands;
	int32 FocusIdx = -1;
	float HoldT = 0.f, HoldNeed = 0.f;
	FLMReq HoldReq;
	float CandT = 0.f;
	float Bob = 0.f;
	float StepT = 0.f;
	FName StepSet;
	FName CharLoaded;
	ELMItem HeldShown = ELMItem::None;
	float TorchFlick = 0.f;
	float SnapT = 0.f;
	float CarSendT = 0.f;
	int32 LastSeat = -1;
	FName LastHide;
	float SprintLock = 0.f;
	float DownT = 0.f;

	void ApplyLook();
	void UpdateMovement(float Dt);
	void UpdateCamera(float Dt);
	void UpdateCandidates();
	void UpdateHold(float Dt);
	void UpdateHeld();
	void UpdateTorch(float Dt);
	void UpdateSteps(float Dt);
	void UpdateBody();
	void UpdateSeatAndHide();
	void UpdateFear(float Dt);
	void LoadBody();
	void BuildHands();
	void Add(FName K, FName Id, const FString& Label, const FVector& At, float R, float Hold = 0.f, int32 I = 0, AActor* Obj = nullptr, FName Sound = NAME_None);
	FName SurfaceUnder() const;
};
