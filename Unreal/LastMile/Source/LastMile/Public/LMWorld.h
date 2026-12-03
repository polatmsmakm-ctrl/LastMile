// LAST MILE — the map, built in code from a seed (identical on every PC of a session).
// The forest road at night with NightFall3D's sky and moon, its trees and forest floor, the
// abandoned house, the gas station, the maintenance tunnel and the barrier; the creature's
// navigation graph; doors, hiding places, item spots, notes and the interactable things.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "LMTypes.h"
#include "LMWorld.generated.h"

class UProceduralMeshComponent;
class UHierarchicalInstancedStaticMeshComponent;
class UStaticMeshComponent;
class UBoxComponent;
class UPointLightComponent;
class USpotLightComponent;
class UDirectionalLightComponent;
class USkyLightComponent;
class UExponentialHeightFogComponent;
class UPostProcessComponent;
class UMaterialInstanceDynamic;
class UTextRenderComponent;
class ALMDoor;
struct FLMMeshBuilder;

USTRUCT()
struct FLMInteract
{
	GENERATED_BODY()
	FName Id;
	FName Kind;      // door, hide, note, clue, generator, radio_set, pump, switch, lever, map
	FVector Pos = FVector::ZeroVector;
	FString Label;
	float R = 180.f;
	FName Data;
	int32 I = 0;
};

USTRUCT()
struct FLMHide
{
	GENERATED_BODY()
	FName Id;
	FVector Pos = FVector::ZeroVector;   // where you stand to get in (and come out)
	FVector Eye = FVector::ZeroVector;   // the camera inside
	float Yaw = 0.f;                     // the way you look out
	bool bCrouch = false;
	FString Label;
};

USTRUCT()
struct FLMNote
{
	GENERATED_BODY()
	FString Title;
	FString Text;
};

struct FLMNavNode
{
	FVector P;
	TArray<int32> Links;
	FName Door;      // a doorway: closed while that door is locked
	bool bOff = false;
};

struct FLMFlicker
{
	TWeakObjectPtr<class ULightComponent> Light;
	float Base = 1.f;
	float Speed = 3.f;
	float Phase = 0.f;
	TWeakObjectPtr<UMaterialInstanceDynamic> Glow;
};

UCLASS()
class LASTMILE_API ALMWorld : public AActor
{
	GENERATED_BODY()
public:
	ALMWorld();
	virtual void Tick(float Dt) override;

	void Build(int32 Seed, ELMNight Night, int32 Quality);
	bool IsBuilt() const { return bBuilt; }

	// ---- queries (metres in, centimetres out where noted)
	float HeightM(float X, float Y) const;                 // ground height at (x, y) metres -> metres
	FVector GroundAt(float XM, float YM, float LiftM = 0.f) const; // world position (cm) on the ground
	bool IsUnderground(const FVector& P) const;
	float Indoor(const FVector& P) const;                  // 0 outside .. 1 inside
	bool InHole(float X, float Y) const;

	// ---- navigation (the creature)
	int32 NearestNode(const FVector& P) const;
	TArray<FVector> Path(const FVector& From, const FVector& To) const;
	void RefreshNavDoors();
	FVector NodePos(int32 I) const { return Nodes.IsValidIndex(I) ? Nodes[I].P : FVector::ZeroVector; }
	int32 NumNodes() const { return Nodes.Num(); }
	bool NodeLinked(int32 I) const { return Nodes.IsValidIndex(I) && Nodes[I].Links.Num() > 0 && !Nodes[I].bOff; }

	// ---- things the rules turn on and off (every PC)
	void SetStationPower(bool bOn);
	void SetRadioOn(bool bOn);
	void SetSwitch(int32 I, bool bUp);
	void SetLever(bool bDown);
	void SetBarrierOpen(bool bOpen, bool bInstant = false);
	void SetTunnelPower(bool bOn);
	void SetClue(const FString& Bits);   // "1011": up/down of switches 1..4
	void SetBrightness(float B);
	void Lightning();                                       // a flash on the rain night
	void SetDawn(float K);                                  // the escape ending: the sky warms
	void KillHouseLights();

	// ---- registries
	UPROPERTY() TMap<FName, FLMInteract> Interactables;
	UPROPERTY() TMap<FName, FLMHide> Hides;
	UPROPERTY() TMap<FName, FLMNote> Notes;
	UPROPERTY() TMap<FName, TObjectPtr<ALMDoor>> Doors;
	TMap<FName, TArray<FVector>> Spots;
	TArray<FBox2D> Solids;

	FVector GeneratorPos;
	FVector RadioPos;
	TArray<FVector> PumpPos;
	FVector HitchPos;
	FVector LeverPos;
	FVector MapPos;
	ELMNight NightKind = ELMNight::Clear;
	int32 WorldSeed = 1;

	// layout rectangles (metres: Min x/y, Max x/y)
	static const FBox2D HouseRect;
	static const FBox2D ShopRect;
	static const FBox2D WorkshopRect;
	static const FBox2D CanopyRect;
	static const FBox2D LotRect;
	static const FBox2D TunnelRect;
	static const FBox2D RampA;
	static const FBox2D RampB;
	static const FBox2D CampRect;

private:
	bool bBuilt = false;
	FRandomStream Rng;
	int32 Quality = 1;
	TArray<FLMNavNode> Nodes;
	TMap<FIntPoint, TArray<FVector2D>> TreeHash;
	TArray<FLMFlicker> Flickers;

	UPROPERTY() TObjectPtr<USceneComponent> Root;
	UPROPERTY() TObjectPtr<UDirectionalLightComponent> Moon;
	UPROPERTY() TObjectPtr<USkyLightComponent> SkyLight;
	UPROPERTY() TObjectPtr<UExponentialHeightFogComponent> Fog;
	UPROPERTY() TObjectPtr<UPostProcessComponent> Post;
	UPROPERTY() TObjectPtr<UStaticMeshComponent> SkyDome;
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> SkyMat;
	UPROPERTY() TArray<TObjectPtr<UPointLightComponent>> StationLights;
	UPROPERTY() TArray<TObjectPtr<UMaterialInstanceDynamic>> StationGlows;
	UPROPERTY() TObjectPtr<UPointLightComponent> RadioLight;
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> RadioDial;
	UPROPERTY() TArray<TObjectPtr<USceneComponent>> SwitchHandles;
	UPROPERTY() TObjectPtr<USceneComponent> LeverHandle;
	UPROPERTY() TObjectPtr<UPointLightComponent> PanelLamp;
	UPROPERTY() TArray<TObjectPtr<UPointLightComponent>> TunnelLights;
	UPROPERTY() TObjectPtr<USceneComponent> BarrierGate;
	UPROPERTY() TObjectPtr<UPointLightComponent> BarrierLamp;
	UPROPERTY() TObjectPtr<UTextRenderComponent> ClueText;
	UPROPERTY() TObjectPtr<UMaterialInstanceDynamic> ClueMat;
	UPROPERTY() TArray<TObjectPtr<UPointLightComponent>> HouseLights;
	float BarrierOpen = 0.f;
	float BarrierTarget = 0.f;
	float Bolt = 0.f;
	float MoonBase = 0.4f;
	float SkyBase = 1.f;
	float Dawn = 0.f;

	// building
	void Environment();
	void Terrain();
	void Road();
	void House();
	void Station();
	void Tunnel();
	void Barrier();
	void Roadside();
	void Camp();
	void Forest();
	void Undergrowth();
	void Bounds();
	void Graph();

	// helpers (all sizes and positions in cm unless noted)
	UStaticMeshComponent* AddMesh(UStaticMesh* M, const FTransform& Xf, bool bShadow = true, float CullM = 0.f);
	UStaticMeshComponent* Prop(FName Name, const FVector& At, float YawDeg, float Scale = 1.f, const FVector& ColSize = FVector::ZeroVector, FName Surface = "metal");
	UBoxComponent* Collider(const FVector& Center, const FVector& Size, const FRotator& Rot, FName Surface, bool bTrees = false);
	void FinishBatch(FLMMeshBuilder& B, const TArray<class UMaterialInterface*>& Mats, bool bShadow = true, float CullM = 0.f);
	void Box(FLMMeshBuilder& B, int32 Slot, const FVector& Center, const FVector& Size, const FRotator& Rot = FRotator::ZeroRotator, FName Surface = NAME_None);
	void Wall(FLMMeshBuilder& B, int32 Slot, bool bAlongX, float Fixed, float A, float Bv, float Z0, float H, float Thick, const TArray<FVector4>& Openings, FName Surface);
	ALMDoor* AddDoor(FName Id, const FVector& Hinge, float YawDeg, float W, float H, class UMaterialInterface* Mat, float SwingDeg, ELMItem Key = ELMItem::None, bool bMetal = false);
	void AddHide(FName Id, const FVector& Pos, const FVector& Eye, float Yaw, const FString& Label, bool bCrouch = false);
	void AddNote(FName Id, const FVector& Pos, const FString& Title, const FString& Text);
	void AddIA(FName Id, FName Kind, const FVector& Pos, const FString& Label, float R = 180.f, FName Data = NAME_None, int32 I = 0);
	void AddSpot(FName Area, const FVector& P) { Spots.FindOrAdd(Area).Add(P); }
	UPointLightComponent* AddLight(const FVector& At, FLinearColor C, float Lumens, float RadiusM, bool bShadow = false, float FlickerSpeed = 0.f, bool bBulb = true);
	UTextRenderComponent* Text3D(const FString& S, const FVector& At, float YawDeg, float SizeCm, FColor C);
	void Photo(FLMMeshBuilder& B, const FVector& At, float YawDeg);
	bool Clear(float X, float Y) const;
	bool NearPoly(const FVector2D& V, const TArray<FVector2D>& Pts, float R) const;
	bool TreeNear(const FVector2D& P, float R) const;
	bool SegClear(const FVector& A, const FVector& B) const;
	int32 AddNode(const FVector& P, FName Door = NAME_None);
	void Link(int32 A, int32 B);
	void Tie(int32 Id, int32 N);
	void Sign(float Y, int32 Side, const FString& Tex, FLinearColor Col);
	void SignQuad(FName Tex, const FVector& Center, float YawDeg, const FVector2D& SizeCm);
	class UStaticMesh* TreeMesh(int32 Variant);
	class UStaticMesh* GrassMesh();
};
