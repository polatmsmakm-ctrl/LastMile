// LAST MILE — a thing you can pick up. Spawned by the server, replicated: where it lies, who holds it.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "LMTypes.h"
#include "LMItem.generated.h"

class UStaticMeshComponent;
class UStaticMesh;
class APlayerState;

UCLASS()
class LASTMILE_API ALMItem : public AActor
{
	GENERATED_BODY()
public:
	ALMItem();
	virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const override;
	virtual void BeginPlay() override;

	UPROPERTY(ReplicatedUsing = OnRep_Kind) ELMItem Kind = ELMItem::None;
	UPROPERTY(ReplicatedUsing = OnRep_State) TObjectPtr<APlayerState> Holder;
	UPROPERTY(ReplicatedUsing = OnRep_State) bool bGone = false;      // used up / collected
	UPROPERTY(ReplicatedUsing = OnRep_State) bool bAtCar = false;     // the toolbox left by the car
	UPROPERTY(Replicated) bool bFull = false;                          // the fuel can
	UPROPERTY() FName Id;

	void ServerPlace(const FVector& At);   // server: drop it here
	bool OnGround() const { return !Holder && !bGone; }

	static UStaticMesh* MeshFor(UObject* Outer, ELMItem K);
	static float HandScale(ELMItem K);

	UFUNCTION() void OnRep_Kind();
	UFUNCTION() void OnRep_State();

private:
	UPROPERTY() TObjectPtr<UStaticMeshComponent> Mesh;
	void Refresh();
};
