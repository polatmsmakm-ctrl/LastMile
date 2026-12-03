#include "LMDoor.h"
#include "LMMeshBuilder.h"
#include "LMAssets.h"
#include "Components/StaticMeshComponent.h"
#include "Components/BoxComponent.h"
#include "Engine/StaticMesh.h"

ALMDoor::ALMDoor()
{
	PrimaryActorTick.bCanEverTick = true;
	bReplicates = false;
	Hinge = CreateDefaultSubobject<USceneComponent>(TEXT("Hinge"));
	RootComponent = Hinge;
	Panel = CreateDefaultSubobject<USceneComponent>(TEXT("Panel"));
	Panel->SetupAttachment(Hinge);
	Mesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Mesh"));
	Mesh->SetupAttachment(Panel);
	Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Blocker = CreateDefaultSubobject<UBoxComponent>(TEXT("Blocker"));
	Blocker->SetupAttachment(Panel);
	Blocker->SetCollisionProfileName(TEXT("BlockAll"));
}

void ALMDoor::Setup(FName InId, float W, float H, UMaterialInterface* Mat, float SwingDeg, ELMItem InKey, bool bInMetal)
{
	Id = InId;
	Width = W;
	Swing = SwingDeg;
	Key = InKey;
	bLocked = InKey != ELMItem::None;
	bMetal = bInMetal;
	// the panel runs along the actor's local +Y from the hinge (so a yaw of 90 makes it run along +X... see world)
	FLMMeshBuilder B(2);
	const float T = bMetal ? 6.f : 5.f;
	B.AddBox(0, FTransform(FVector(0, W * 0.5f, H * 0.5f)), FVector(T, W - 2.f, H - 2.f));
	// two panels' worth of moulding and a knob each side
	if (!bMetal)
		for (float Z : { H * 0.3f, H * 0.72f })
			for (float S : { -1.f, 1.f })
				B.AddBox(0, FTransform(FVector(S * (T * 0.5f + 0.6f), W * 0.5f, Z)), FVector(1.2f, W * 0.7f, H * 0.32f));
	for (float S : { -1.f, 1.f }) B.AddSphere(1, FTransform(FVector(S * (T * 0.5f + 3.f), W - 10.f, 100.f)), 3.2f, 5, 8);
	Mesh->SetStaticMesh(B.BuildStaticMesh(this, { Mat, LMA::Surface("Metal") }));
	Blocker->SetBoxExtent(FVector(FMath::Max(T, 8.f) * 0.5f, W * 0.5f, H * 0.5f));
	Blocker->SetRelativeLocation(FVector(0, W * 0.5f, H * 0.5f));
	Blocker->ComponentTags.Add(bMetal ? FName("metal") : FName("wood"));
}

void ALMDoor::SetOpen(bool bInOpen, bool bInstant, float Speed)
{
	bOpen = bInOpen;
	Target = bOpen ? Swing : 0.f;
	SpeedDeg = Speed;
	if (bInstant) { Angle = Target; Panel->SetRelativeRotation(FRotator(0, Angle, 0)); }
}

void ALMDoor::Tick(float Dt)
{
	Super::Tick(Dt);
	if (!FMath::IsNearlyEqual(Angle, Target, 0.05f))
	{
		Angle = FMath::FInterpConstantTo(Angle, Target, Dt, SpeedDeg);
		Panel->SetRelativeRotation(FRotator(0, Angle, 0));
	}
}

FVector ALMDoor::Center() const
{
	return GetActorTransform().TransformPosition(FVector(0, Width * 0.5f, 100.f));
}
