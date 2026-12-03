// LAST MILE — a hinged door. Built identically on every PC by the world; its open/locked state
// comes from the match (GameState), every PC animates the swing itself.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "LMTypes.h"
#include "LMDoor.generated.h"

class UStaticMeshComponent;
class UBoxComponent;
class UMaterialInterface;

UCLASS()
class LASTMILE_API ALMDoor : public AActor
{
	GENERATED_BODY()
public:
	ALMDoor();
	virtual void Tick(float Dt) override;
	void Setup(FName InId, float WidthCm, float HeightCm, UMaterialInterface* Mat, float SwingDeg, ELMItem InKey, bool bInMetal);
	void SetOpen(bool bOpen, bool bInstant = false, float Speed = 120.f);
	FVector Center() const;

	FName Id;
	bool bOpen = false;
	bool bLocked = false;
	bool bMetal = false;
	ELMItem Key = ELMItem::None;
	float Width = 90.f;
	float Swing = 95.f;

private:
	UPROPERTY() TObjectPtr<USceneComponent> Hinge;
	UPROPERTY() TObjectPtr<USceneComponent> Panel;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> Mesh;
	UPROPERTY() TObjectPtr<UBoxComponent> Blocker;
	float Angle = 0.f;
	float Target = 0.f;
	float SpeedDeg = 120.f;
};
