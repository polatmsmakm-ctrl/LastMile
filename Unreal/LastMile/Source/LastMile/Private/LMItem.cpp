#include "LMItem.h"
#include "LMMeshBuilder.h"
#include "LMAssets.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/StaticMesh.h"
#include "GameFramework/PlayerState.h"
#include "Net/UnrealNetwork.h"
#include "UObject/StrongObjectPtr.h"

ALMItem::ALMItem()
{
	bReplicates = true;
	SetReplicatingMovement(true);
	bAlwaysRelevant = true;
	Mesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Mesh"));
	RootComponent = Mesh;
	Mesh->SetCollisionEnabled(ECollisionEnabled::QueryOnly);
	Mesh->SetCollisionResponseToAllChannels(ECR_Ignore);
	Mesh->SetCollisionResponseToChannel(ECC_Visibility, ECR_Block);
	Mesh->SetCastShadow(true);
}

void ALMItem::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const
{
	Super::GetLifetimeReplicatedProps(Out);
	DOREPLIFETIME(ALMItem, Kind);
	DOREPLIFETIME(ALMItem, Holder);
	DOREPLIFETIME(ALMItem, bGone);
	DOREPLIFETIME(ALMItem, bAtCar);
	DOREPLIFETIME(ALMItem, bFull);
}

void ALMItem::BeginPlay()
{
	Super::BeginPlay();
	OnRep_Kind();
}

void ALMItem::OnRep_Kind()
{
	Mesh->SetStaticMesh(MeshFor(this, Kind));
	Refresh();
}

void ALMItem::OnRep_State() { Refresh(); }

void ALMItem::Refresh()
{
	const bool bShow = !bGone && (!Holder || bAtCar);
	SetActorHiddenInGame(!bShow);
	Mesh->SetCollisionEnabled(bShow ? ECollisionEnabled::QueryOnly : ECollisionEnabled::NoCollision);
}

void ALMItem::ServerPlace(const FVector& At)
{
	Holder = nullptr;
	SetActorLocation(At);
	Refresh();
}

float ALMItem::HandScale(ELMItem K)
{
	switch (K)
	{
	case ELMItem::Toolbox: case ELMItem::CarBattery: case ELMItem::FuelCan: return 0.45f;
	case ELMItem::Medkit: return 0.5f;
	default: return 0.9f;
	}
}

// Small meshes for every item, built once (cm, resting on z = 0).
UStaticMesh* ALMItem::MeshFor(UObject* Outer, ELMItem K)
{
	static TMap<uint8, TStrongObjectPtr<UStaticMesh>> Cache;
	if (TStrongObjectPtr<UStaticMesh>* F = Cache.Find(uint8(K))) return F->Get();
	if (K == ELMItem::Medkit)
		if (UStaticMesh* M = LMA::Mesh("medkit")) { Cache.Add(uint8(K), TStrongObjectPtr<UStaticMesh>(M)); return M; }
	FLMMeshBuilder B(4);
	TArray<UMaterialInterface*> Mats = { LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f), 0.5f), LMA::Painted(FLinearColor(0.38f, 0.05f, 0.04f), 0.6f),
		LMA::Surface("Metal"), LMA::Painted(FLinearColor(0.55f, 0.42f, 0.05f), 0.6f) };
	auto Bx = [&](int32 S, FVector C, FVector Sz, FRotator R = FRotator::ZeroRotator) { B.AddBox(S, FTransform(R, C), Sz); };
	auto Cy = [&](int32 S, FVector C, float R, float H, FRotator Rot = FRotator::ZeroRotator) { B.AddCylinder(S, FTransform(Rot, C), R, R, H, 10); };
	switch (K)
	{
	case ELMItem::Flashlight: Cy(0, FVector(-10, 0, 2.5f), 2.2f, 20.f, FRotator(-90, 0, 0)); Cy(2, FVector(10, 0, 2.5f), 2.6f, 1.f, FRotator(-90, 0, 0)); break;
	case ELMItem::Battery: Cy(3, FVector(0, -1.5f, 0), 1.2f, 5.f); Cy(3, FVector(0, 1.5f, 0), 1.2f, 5.f); break;
	case ELMItem::Walkie: Bx(0, FVector(0, 0, 6.5f), FVector(6, 3.5f, 13)); Cy(0, FVector(2, 0, 13), 0.5f, 10.f); break;
	case ELMItem::FuelCan: Bx(1, FVector(0, 0, 16), FVector(18, 26, 32)); Bx(1, FVector(0, 0, 35), FVector(4, 16, 5)); Cy(3, FVector(0, 10, 32), 2.f, 6.f); break;
	case ELMItem::Toolbox: Bx(1, FVector(0, 0, 10), FVector(45, 22, 20)); Bx(2, FVector(0, 0, 24), FVector(30, 3, 4)); break;
	case ELMItem::Medkit: Bx(2, FVector(0, 0, 6), FVector(28, 20, 12)); break;
	case ELMItem::Fuse: Cy(2, FVector(-3, 0, 1.2f), 1.2f, 6.f, FRotator(-90, 0, 0)); Bx(3, FVector(0, 0, 1), FVector(6, 9, 2)); break;
	case ELMItem::CarBattery: Bx(0, FVector(0, 0, 11), FVector(30, 18, 22)); Cy(1, FVector(10, 0, 22), 1.5f, 3.f); Cy(2, FVector(-10, 0, 22), 1.5f, 3.f); break;
	case ELMItem::EnginePart: for (int32 i = 0; i < 16; ++i) { const float A = i * 22.5f; Bx(0, FRotator(0, A, 0).RotateVector(FVector(13, 0, 1)), FVector(1.5f, 5.5f, 2.f), FRotator(0, A, 0)); } break;
	case ELMItem::Flare: Cy(1, FVector(-12, 0, 1.7f), 1.7f, 25.f, FRotator(-90, 0, 0)); break;
	case ELMItem::KeyWorkshop: case ELMItem::KeyControl:
		Bx(K == ELMItem::KeyWorkshop ? 3 : 2, FVector(1, 0, 0.4f), FVector(5, 1.2f, 0.6f)); Cy(K == ELMItem::KeyWorkshop ? 3 : 2, FVector(-3, 0, 0), 2.f, 0.6f); break;
	case ELMItem::EvPhotos: Bx(0, FVector(0, 0, 2.5f), FVector(24, 30, 5)); break;
	case ELMItem::EvTape: Bx(0, FVector(0, 0, 0.8f), FVector(11, 7, 1.5f)); Bx(3, FVector(0, 0, 1.7f), FVector(7, 3, 0.2f)); break;
	case ELMItem::EvBadge: Bx(3, FVector(0, 0, 0.2f), FVector(9, 6, 0.4f)); Bx(1, FVector(-2, 0, 0.5f), FVector(3, 3.5f, 0.2f)); break;
	case ELMItem::Map: Bx(3, FVector(0, 0, 0.3f), FVector(30, 21, 0.6f)); break;
	default: Bx(2, FVector(0, 0, 5), FVector(10, 10, 10)); break;
	}
	UStaticMesh* M = B.BuildStaticMesh(GetTransientPackage(), Mats);
	Cache.Add(uint8(K), TStrongObjectPtr<UStaticMesh>(M));
	return M;
}
