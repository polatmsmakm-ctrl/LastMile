// LAST MILE — the car. Kinematic and driver-authoritative: the PC of whoever sits in the driver's
// seat simulates it and reports to the server, every other PC follows those reports smoothly.
// Seats, the hood, the parts, lights that die with the battery, the engine, the radio, the horn.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "LMTypes.h"
#include "LMCar.generated.h"

class UStaticMeshComponent;
class UBoxComponent;
class USpotLightComponent;
class UPointLightComponent;
class UAudioComponent;
class UMaterialInstanceDynamic;
class UTextRenderComponent;

USTRUCT()
struct FLMCarRep
{
	GENERATED_BODY()
	UPROPERTY() FVector_NetQuantize10 Pos;
	UPROPERTY() float Yaw = 0.f;
	UPROPERTY() float Speed = 0.f;
	UPROPERTY() float Steer = 0.f;
	UPROPERTY() uint8 Seq = 0;
};

UCLASS()
class LASTMILE_API ALMCar : public AActor
{
	GENERATED_BODY()
public:
	ALMCar();
	virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const override;
	virtual void BeginPlay() override;
	virtual void Tick(float Dt) override;

	// ---- replicated
	UPROPERTY(ReplicatedUsing = OnRep_Engine) ELMEngine Engine = ELMEngine::Running;
	UPROPERTY(Replicated) float Power = 1.f;
	UPROPERTY(ReplicatedUsing = OnRep_Hood) bool bHoodOpen = false;
	UPROPERTY(Replicated) bool bLights = true;
	UPROPERTY(Replicated) bool bInterior = false;
	UPROPERTY(ReplicatedUsing = OnRep_Station) int32 Station = 1;
	UPROPERTY(Replicated) float MaxSpeed = 17.f;
	UPROPERTY(Replicated) TObjectPtr<APlayerState> Driver;
	UPROPERTY(ReplicatedUsing = OnRep_Move) FLMCarRep Rep;

	// ---- the driver's PC
	void Drive(float Dt, float Throttle, float Brake, float SteerIn);
	bool IsLocallyDriven() const;
	void AcceptReport(const FLMCarRep& R);   // server: the driver's report (sent through the driver's pawn)
	FLMCarRep MakeReport();

	// ---- geometry (world, cm)
	FVector Fwd() const { return GetActorForwardVector(); }
	FVector SeatEye(int32 I) const;
	FVector SeatDoor(int32 I) const;
	FVector HoodPos() const;
	FVector FuelPos() const;
	FVector FusePos() const;
	USceneComponent* SeatAnchor(int32 I) const;

	// ---- effects (every PC)
	void SetInstalled(uint8 Mask);
	void Crank(bool bOk);
	void Horn();
	void OpenDoorFx();
	void NextStation();
	FString StationName() const;
	void ShowCabin(bool bShow);
	float Speed = 0.f;
	float Steer = 0.f;
	bool bAutoDrive = false;   // server: the ending drives it

	UFUNCTION() void OnRep_Engine();
	UFUNCTION() void OnRep_Hood();
	UFUNCTION() void OnRep_Station();
	UFUNCTION() void OnRep_Move();

private:
	UPROPERTY() TObjectPtr<USceneComponent> Root;
	UPROPERTY() TObjectPtr<USceneComponent> BodyPivot;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> Body;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> Cabin;      // seats, dash and wheel (inside view)
	UPROPERTY() TObjectPtr<USceneComponent> SteerWheel;
	UPROPERTY() TObjectPtr<USceneComponent> HoodHinge;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> PartsMesh;
	UPROPERTY() TObjectPtr<UBoxComponent> Collision;
	UPROPERTY() TArray<TObjectPtr<USpotLightComponent>> Heads;
	UPROPERTY() TObjectPtr<UPointLightComponent> Dome;
	UPROPERTY() TObjectPtr<UPointLightComponent> DashGlow;
	UPROPERTY() TObjectPtr<UPointLightComponent> TailGlow;
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> LampMat;
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> TailMat;
	UPROPERTY() TObjectPtr<UTextRenderComponent> DashText;
	UPROPERTY() TObjectPtr<UAudioComponent> EngineSnd;
	UPROPERTY() TObjectPtr<UAudioComponent> RadioSnd;
	UPROPERTY() TObjectPtr<UAudioComponent> StaticSnd;
	UPROPERTY() TObjectPtr<UAudioComponent> CrankSnd;
	UPROPERTY() TArray<TObjectPtr<USceneComponent>> Seats;

	float T = 0.f;
	float Flick = 0.f;
	float Bob = 0.f, BobV = 0.f, PrevSpeed = 0.f;
	FVector2D Lean = FVector2D::ZeroVector;
	float HoodAngle = 0.f;
	float ReportT = 0.f;
	uint8 Seq = 0;
	// following the reports
	FVector RxPos = FVector(FLT_MAX);
	FVector RxVel = FVector::ZeroVector;
	float RxYaw = 0.f;
	float RxAge = 0.f;
	bool bCabinShown = false;

	void BuildInterior();
	void Visuals(float Dt);
	void Follow(float Dt);
};
