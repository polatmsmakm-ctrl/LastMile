#include "LMCar.h"
#include "LMAssets.h"
#include "LMMeshBuilder.h"
#include "LMGameState.h"
#include "LMWorld.h"
#include "Components/StaticMeshComponent.h"
#include "Components/BoxComponent.h"
#include "Components/SpotLightComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/AudioComponent.h"
#include "Components/TextRenderComponent.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Engine/StaticMesh.h"
#include "GameFramework/PlayerState.h"
#include "GameFramework/PlayerController.h"
#include "Net/UnrealNetwork.h"
#include "Engine/World.h"

namespace
{
	constexpr float ACCEL = 4.2f, BRAKE = 11.f, COAST = 1.6f, TURN = 0.75f;   // m/s², rad
	// seats in the car's frame (cm; +X forward, +Y right). The car is left-hand drive.
	const FVector SeatEyes[4] = { FVector(-32, -42, 128), FVector(-32, 42, 128), FVector(-122, -42, 130), FVector(-122, 42, 130) };
	const FVector SeatDoors[4] = { FVector(-20, -165, 0), FVector(-20, 165, 0), FVector(-120, -165, 0), FVector(-120, 165, 0) };
	const FVector Hood(275, 0, 100), FuelCap(-150, 105, 100), FuseBox(55, -125, 90);
	struct FStation { const TCHAR* Name; const TCHAR* Sound; };
	const FStation Stations[5] = { { TEXT(""), TEXT("") }, { TEXT("FM 91.3"), TEXT("radio") }, { TEXT("FM 104.7"), TEXT("station_pad_loop") },
		{ TEXT("AM 612"), TEXT("station_talk_loop") }, { TEXT("FM 88.0"), TEXT("static_loop") } };
}

ALMCar::ALMCar()
{
	PrimaryActorTick.bCanEverTick = true;
	bReplicates = true;
	bAlwaysRelevant = true;
	SetNetUpdateFrequency(30.f);
	Root = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	RootComponent = Root;
	Collision = CreateDefaultSubobject<UBoxComponent>(TEXT("Collision"));
	Collision->SetupAttachment(Root);
	Collision->SetBoxExtent(FVector(225, 92, 70));
	Collision->SetRelativeLocation(FVector(0, 0, 80));
	Collision->SetCollisionProfileName(TEXT("BlockAll"));
	Collision->ComponentTags.Add("metal");
	BodyPivot = CreateDefaultSubobject<USceneComponent>(TEXT("BodyPivot"));
	BodyPivot->SetupAttachment(Root);
	Body = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Body"));
	Body->SetupAttachment(BodyPivot);
	Body->SetCollisionEnabled(ECollisionEnabled::QueryOnly);
	Body->SetCollisionResponseToAllChannels(ECR_Ignore);
	Body->SetCollisionResponseToChannel(ECC_Visibility, ECR_Block);
	Cabin = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Cabin"));
	Cabin->SetupAttachment(BodyPivot);
	Cabin->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	PartsMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Parts"));
	PartsMesh->SetupAttachment(BodyPivot);
	PartsMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	HoodHinge = CreateDefaultSubobject<USceneComponent>(TEXT("HoodHinge"));
	HoodHinge->SetupAttachment(BodyPivot);
	HoodHinge->SetRelativeLocation(FVector(150, 0, 112));
	SteerWheel = CreateDefaultSubobject<USceneComponent>(TEXT("Steer"));
	SteerWheel->SetupAttachment(BodyPivot);
	SteerWheel->SetRelativeLocation(FVector(12, -42, 108));
	SteerWheel->SetRelativeRotation(FRotator(-62, 0, 0));
	for (int32 i = 0; i < 4; ++i)
	{
		USceneComponent* S = CreateDefaultSubobject<USceneComponent>(*FString::Printf(TEXT("Seat%d"), i));
		S->SetupAttachment(BodyPivot);
		S->SetRelativeLocation(SeatEyes[i] - FVector(0, 0, 72));   // the pawn's capsule centre: its eye lands on the seat's eye
		Seats.Add(S);
	}
}

void ALMCar::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const
{
	Super::GetLifetimeReplicatedProps(Out);
	DOREPLIFETIME(ALMCar, Engine);
	DOREPLIFETIME(ALMCar, Power);
	DOREPLIFETIME(ALMCar, bHoodOpen);
	DOREPLIFETIME(ALMCar, bLights);
	DOREPLIFETIME(ALMCar, bInterior);
	DOREPLIFETIME(ALMCar, Station);
	DOREPLIFETIME(ALMCar, MaxSpeed);
	DOREPLIFETIME(ALMCar, Driver);
	DOREPLIFETIME(ALMCar, Rep);
}

void ALMCar::BeginPlay()
{
	Super::BeginPlay();
	if (UStaticMesh* M = LMA::Mesh("car_drive"))
	{
		Body->SetStaticMesh(M);
		Body->SetRelativeRotation(FRotator(0, LMA::CarYaw, 0));
	}
	BuildInterior();
	// headlights: two long soft cones with volumetric scatter (they cut through the fog)
	for (float Sy : { -62.f, 62.f })
	{
		USpotLightComponent* L = NewObject<USpotLightComponent>(this);
		L->SetupAttachment(BodyPivot);
		L->SetRelativeLocation(FVector(228, Sy, 72));
		L->SetRelativeRotation(FRotator(-4, 0, 0));
		L->SetIntensityUnits(ELightUnits::Lumens);
		L->SetIntensity(9000.f);
		L->SetLightColor(FLinearColor(1.f, 0.93f, 0.8f));
		L->SetAttenuationRadius(6500.f);
		L->SetInnerConeAngle(14.f);
		L->SetOuterConeAngle(32.f);
		L->SetCastShadows(Sy < 0.f);
		L->SetVolumetricScatteringIntensity(2.5f);
		L->RegisterComponent();
		Heads.Add(L);
	}
	auto Point = [&](FVector At, FLinearColor C, float Lm, float R)
	{
		UPointLightComponent* P = NewObject<UPointLightComponent>(this);
		P->SetupAttachment(BodyPivot);
		P->SetRelativeLocation(At);
		P->SetIntensityUnits(ELightUnits::Lumens);
		P->SetIntensity(Lm);
		P->SetLightColor(C);
		P->SetAttenuationRadius(R);
		P->SetCastShadows(false);
		P->RegisterComponent();
		return P;
	};
	Dome = Point(FVector(-60, 0, 135), FLinearColor(1.f, 0.85f, 0.6f), 0.f, 220.f);
	DashGlow = Point(FVector(15, -30, 105), FLinearColor(0.35f, 0.75f, 1.f), 8.f, 90.f);
	TailGlow = Point(FVector(-235, 0, 80), FLinearColor(1.f, 0.05f, 0.02f), 0.f, 500.f);
	// glowing lamp lenses
	LampMat = UMaterialInstanceDynamic::Create(LMA::Master("Glow"), this);
	TailMat = UMaterialInstanceDynamic::Create(LMA::Master("Glow"), this);
	if (LampMat) LampMat->SetVectorParameterValue("Color", FLinearColor(1.f, 0.95f, 0.85f));
	if (TailMat) TailMat->SetVectorParameterValue("Color", FLinearColor(1.f, 0.04f, 0.02f));
	{
		FLMMeshBuilder L(2);
		for (float Sy : { -62.f, 62.f }) L.AddBox(0, FTransform(FVector(229, Sy, 72)), FVector(2, 26, 12));
		for (float Sy : { -70.f, 70.f }) L.AddBox(1, FTransform(FVector(-231, Sy, 85)), FVector(2, 22, 10));
		UStaticMeshComponent* LC = NewObject<UStaticMeshComponent>(this);
		LC->SetStaticMesh(L.BuildStaticMesh(this, { LampMat, TailMat }));
		LC->SetupAttachment(BodyPivot);
		LC->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		LC->SetCastShadow(false);
		LC->RegisterComponent();
	}
	DashText = NewObject<UTextRenderComponent>(this);
	DashText->SetupAttachment(BodyPivot);
	DashText->SetRelativeLocation(FVector(30, -42, 104));
	DashText->SetRelativeRotation(FRotator(25, 180, 0));
	DashText->SetHorizontalAlignment(EHTA_Center);
	DashText->SetWorldSize(3.2f);
	DashText->SetTextRenderColor(FColor(110, 200, 255));
	DashText->RegisterComponent();
	EngineSnd = LMA::Loop(BodyPivot, "engine", 0.6f, 60.f);
	RadioSnd = LMA::Loop(BodyPivot, "radio", 0.35f, 14.f);
	StaticSnd = LMA::Loop(BodyPivot, "static_loop", 0.f, 14.f);
	if (EngineSnd) { EngineSnd->SetRelativeLocation(FVector(180, 0, 60)); EngineSnd->Play(); }
	if (StaticSnd) StaticSnd->Play();
	OnRep_Station();
	if (HasAuthority())
	{
		Rep.Pos = GetActorLocation();
		Rep.Yaw = GetActorRotation().Yaw;
	}
}

// The inside: seats, the dashboard, the steering wheel, the mirror — the model is only a shell.
void ALMCar::BuildInterior()
{
	FLMMeshBuilder B(4);
	const int32 Fabric = 0, Plastic = 1, Chrome = 2, Mirror = 3;
	for (int32 i = 0; i < 4; ++i)
	{
		const FVector S = SeatEyes[i] - FVector(0, 0, 128);
		B.AddBox(Fabric, FTransform(S + FVector(0, 0, 45)), FVector(52, 50, 14));
		B.AddBox(Fabric, FTransform(FRotator(-12, 0, 0), S + FVector(-30, 0, 80)), FVector(12, 50, 62));
		B.AddBox(Fabric, FTransform(S + FVector(-34, 0, 118)), FVector(10, 26, 18));
	}
	B.AddBox(Plastic, FTransform(FVector(40, 0, 92)), FVector(40, 150, 26));                    // dashboard
	B.AddBox(Plastic, FTransform(FRotator(30, 0, 0), FVector(60, 0, 106)), FVector(30, 150, 4));
	B.AddBox(Plastic, FTransform(FVector(-30, 0, 55)), FVector(110, 22, 22));                   // console
	B.AddBox(Plastic, FTransform(FVector(28, 0, 88)), FVector(4, 30, 16));                      // radio face
	B.AddBox(Chrome, FTransform(FVector(28, 0, 98)), FVector(5, 12, 3));
	B.AddBox(Mirror, FTransform(FVector(55, 0, 140)), FVector(3, 26, 8));                       // rear-view mirror
	B.AddBox(Plastic, FTransform(FVector(-60, 0, 151)), FVector(240, 140, 3));                  // headliner
	Cabin->SetStaticMesh(B.BuildStaticMesh(this, { LMA::Surface("Fabric", FLinearColor(0.35f, 0.33f, 0.3f)),
		LMA::Painted(FLinearColor(0.025f, 0.025f, 0.025f), 0.7f), LMA::Surface("Metal", FLinearColor(1.4f, 1.4f, 1.4f), 0.3f, 1.f),
		LMA::Painted(FLinearColor(0.2f, 0.22f, 0.25f), 0.05f, 1.f) }));
	Cabin->SetVisibility(false);
	FLMMeshBuilder W(1);
	for (int32 k = 0; k < 16; ++k)
	{
		const float A = k * 22.5f;
		W.AddBox(0, FTransform(FRotator(0, 0, A), FRotator(0, 0, A).RotateVector(FVector(0, 0, 19))), FVector(3, 7.5f, 3));
	}
	W.AddBox(0, FTransform(FVector::ZeroVector), FVector(3, 36, 3));
	W.AddCylinder(0, FTransform(FRotator(90, 0, 0), FVector(-1, 0, 0)), 4.f, 4.f, 10.f, 8);
	UStaticMeshComponent* WC = NewObject<UStaticMeshComponent>(this);
	WC->SetStaticMesh(W.BuildStaticMesh(this, { LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f), 0.5f) }));
	WC->SetupAttachment(SteerWheel);
	WC->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	WC->RegisterComponent();
	// the hood: a panel on a hinge at the windscreen
	FLMMeshBuilder Hd(1);
	Hd.AddBox(0, FTransform(FVector(60, 0, 2)), FVector(125, 165, 3));
	UStaticMeshComponent* HC = NewObject<UStaticMeshComponent>(this);
	HC->SetStaticMesh(Hd.BuildStaticMesh(this, { LMA::Painted(FLinearColor(0.12f, 0.14f, 0.16f), 0.35f, 0.6f) }));
	HC->SetupAttachment(HoodHinge);
	HC->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	HC->SetVisibility(false);
	HC->ComponentTags.Add("hoodpanel");
	HC->RegisterComponent();
	SetInstalled(0);
}

void ALMCar::SetInstalled(uint8 Mask)
{
	// what you can see under the open hood: the engine block, and each installed part
	FLMMeshBuilder P(3);
	P.AddBox(0, FTransform(FVector(185, 0, 70)), FVector(70, 80, 45));
	if (Mask & LMPart::CarBattery) { P.AddBox(1, FTransform(FVector(190, 55, 85)), FVector(30, 18, 22)); }
	if (Mask & LMPart::EnginePart) { P.AddCylinder(2, FTransform(FRotator(0, 0, 90), FVector(225, -30, 85)), 12.f, 12.f, 4.f, 14); }
	PartsMesh->SetStaticMesh(P.BuildStaticMesh(this, { LMA::Surface("Metal"), LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f)), LMA::Painted(FLinearColor(0.03f, 0.03f, 0.03f), 0.9f) }));
	PartsMesh->SetVisibility(bHoodOpen);
}

bool ALMCar::IsLocallyDriven() const
{
	if (!Driver) return false;
	const APlayerController* PC = Cast<APlayerController>(Driver->GetOwner());
	return PC && PC->IsLocalController();
}

void ALMCar::Drive(float Dt, float Throttle, float Brake, float SteerIn)
{
	const bool bCan = Engine == ELMEngine::Running || Engine == ELMEngine::Failing;
	float Top = MaxSpeed;
	if (Engine == ELMEngine::Failing) Top = FMath::Min(Top, FMath::Max(2.f, Speed));
	if (bCan && Throttle > 0.f) Speed = FMath::Min(Speed + ACCEL * Throttle * Dt, Top);
	else if (Brake > 0.f)
	{
		if (Speed > 0.1f) Speed = FMath::Max(0.f, Speed - BRAKE * Brake * Dt);
		else if (bCan) Speed = FMath::Max(Speed - 2.f * Dt, -4.f);
		else Speed = FMath::FInterpConstantTo(Speed, 0.f, Dt, BRAKE);
	}
	else Speed = FMath::FInterpConstantTo(Speed, 0.f, Dt, COAST * (bCan ? 1.f : 3.f));
	if (Engine == ELMEngine::Failing) Speed = FMath::FInterpConstantTo(Speed, 0.f, Dt, 2.4f);
	Steer = FMath::FInterpConstantTo(Steer, SteerIn, Dt, 2.f);
	const float Turn = Steer * TURN * FMath::Clamp(FMath::Abs(Speed) / 5.f, 0.f, 1.f) * (Speed < -0.05f ? -1.f : 1.f);
	FRotator R = GetActorRotation();
	R.Yaw += FMath::RadiansToDegrees(Turn * Dt * 1.6f);
	const FVector Step = R.Vector() * Speed * 100.f * Dt;
	FVector To = GetActorLocation() + Step;
	// follow the ground, pitch and roll with it
	const ALMGameState* GS = GetWorld()->GetGameState<ALMGameState>();
	if (ALMWorld* W = GS ? GS->World() : nullptr)
	{
		const float Xm = To.X / 100.f, Ym = To.Y / 100.f;
		To.Z = W->HeightM(Xm, Ym) * 100.f;
		const FVector F = R.Vector() * 1.4f, Rt = FRotationMatrix(R).GetScaledAxis(EAxis::Y) * 0.8f;
		const float Hf = W->HeightM(Xm + F.X, Ym + F.Y), Hb = W->HeightM(Xm - F.X, Ym - F.Y);
		const float Hr = W->HeightM(Xm + Rt.X, Ym + Rt.Y), Hl = W->HeightM(Xm - Rt.X, Ym - Rt.Y);
		R.Pitch = FMath::RadiansToDegrees(FMath::Atan2(Hf - Hb, 2.8f));
		R.Roll = -FMath::RadiansToDegrees(FMath::Atan2(Hr - Hl, 1.6f));
	}
	FHitResult Hit;
	SetActorLocationAndRotation(To, R, true, &Hit);
	if (Hit.bBlockingHit && FMath::Abs(Speed) > 3.f && FMath::Abs(Hit.ImpactNormal.Z) < 0.5f)
	{
		Speed *= 0.3f;
		LMA::Play3D(this, "impact", Hit.ImpactPoint, 1.f, 0.6f, 30.f);
	}
	else if (Hit.bBlockingHit) Speed *= 0.6f;
}

FLMCarRep ALMCar::MakeReport()
{
	FLMCarRep R;
	R.Pos = GetActorLocation();
	R.Yaw = GetActorRotation().Yaw;
	R.Speed = Speed;
	R.Steer = Steer;
	R.Seq = ++Seq;
	return R;
}

void ALMCar::AcceptReport(const FLMCarRep& R)
{
	Rep = R;
	if (!IsLocallyDriven() && !bAutoDrive) OnRep_Move();
}

void ALMCar::OnRep_Move()
{
	if (IsLocallyDriven()) return;
	const FVector P = Rep.Pos;
	if (RxPos.X != FLT_MAX && !P.Equals(RxPos, 0.1f)) RxVel = (P - RxPos) / FMath::Max(RxAge, 0.03f);
	RxPos = P;
	RxYaw = Rep.Yaw;
	RxAge = 0.f;
	Speed = Rep.Speed;
	Steer = Rep.Steer;
}

void ALMCar::Follow(float Dt)
{
	if (RxPos.X == FLT_MAX || IsLocallyDriven() || bAutoDrive) return;
	RxAge += Dt;
	const FVector Want = RxPos + RxVel * FMath::Min(RxAge, 0.25f);
	FVector P = GetActorLocation();
	P = FVector::Dist(P, Want) > 600.f ? Want : FMath::Lerp(P, Want, FMath::Min(1.f, Dt * 10.f));
	FRotator R = GetActorRotation();
	R.Yaw = FMath::RInterpTo(FRotator(0, R.Yaw, 0), FRotator(0, RxYaw, 0), Dt, 10.f).Yaw;
	if (const ALMGameState* GS = GetWorld()->GetGameState<ALMGameState>())
		if (ALMWorld* W = GS->World())
		{
			const FVector F = R.Vector() * 1.4f;
			const float Xm = P.X / 100.f, Ym = P.Y / 100.f;
			R.Pitch = FMath::RadiansToDegrees(FMath::Atan2(W->HeightM(Xm + F.X, Ym + F.Y) - W->HeightM(Xm - F.X, Ym - F.Y), 2.8f));
		}
	SetActorLocationAndRotation(P, R);
}

void ALMCar::Tick(float Dt)
{
	Super::Tick(Dt);
	T += Dt;
	Follow(Dt);
	Visuals(Dt);
}

void ALMCar::Visuals(float Dt)
{
	// suspension: a damped spring on the body, lean in turns, dip under braking
	const float Acc = (Speed - PrevSpeed) / FMath::Max(Dt, 0.001f);
	PrevSpeed = Speed;
	const FVector2D WantLean(FMath::Clamp(-Steer * FMath::Abs(Speed) * 0.35f, -3.f, 3.f), FMath::Clamp(-Acc * 0.23f, -3.f, 3.f));
	Lean = FMath::Lerp(Lean, WantLean, FMath::Min(1.f, Dt * 4.f));
	const FVector L = GetActorLocation() / 100.f;
	const float RoadN = FMath::Sin(L.Y * 0.9f) * 0.5f + FMath::Sin(L.Y * 2.3f + 1.f) * 0.5f;
	BobV += (-Bob * 90.f - BobV * 9.f + RoadN * FMath::Abs(Speed) * 0.08f) * Dt;
	Bob = FMath::Clamp(Bob + BobV * Dt, -0.06f, 0.06f);
	BodyPivot->SetRelativeLocationAndRotation(FVector(0, 0, Bob * 100.f), FRotator(Lean.Y, 0, Lean.X));
	SteerWheel->SetRelativeRotation(FRotator(-62, 0, Steer * 120.f));
	// hood
	HoodAngle = FMath::FInterpTo(HoodAngle, bHoodOpen ? 55.f : 0.f, Dt, 5.f);
	HoodHinge->SetRelativeRotation(FRotator(HoodAngle, 0, 0));
	// engine
	if (EngineSnd)
	{
		const bool bRun = Engine == ELMEngine::Running || Engine == ELMEngine::Failing;
		float Pitch = 0.75f + FMath::Abs(Speed) / 22.f * 0.9f;
		if (Engine == ELMEngine::Failing) Pitch *= 0.85f + 0.25f * FMath::Sin(T * 9.f) * FMath::Sin(T * 3.1f);
		EngineSnd->SetPitchMultiplier(Pitch);
		EngineSnd->SetVolumeMultiplier(bRun ? FMath::Clamp(0.5f + FMath::Abs(Speed) * 0.025f, 0.f, 1.f) : 0.f);
	}
	// lights flicker while it fails and die without power
	bool bLit = bLights && Power > 0.05f && Engine != ELMEngine::Dead;
	if (Engine == ELMEngine::Failing)
	{
		Flick -= Dt;
		if (Flick <= 0.f) Flick = FMath::FRandRange(0.04f, 0.3f);
		bLit = bLit && Flick > 0.08f;
	}
	const float Dim = (bLights && Power > 0.05f && Engine == ELMEngine::Dead) ? 0.07f * Power : 0.f;
	for (USpotLightComponent* H : Heads) H->SetIntensity(bLit ? 9000.f * Power : 9000.f * Dim);
	if (LampMat) LampMat->SetScalarParameterValue("Strength", bLit ? 40.f : Dim * 40.f);
	if (TailMat) TailMat->SetScalarParameterValue("Strength", bLit ? 12.f : 0.f);
	TailGlow->SetIntensity(bLit ? 60.f : 0.f);
	Dome->SetIntensity(bInterior ? 90.f * Power : 0.f);
	DashGlow->SetIntensity(Engine != ELMEngine::Dead ? 8.f * Power : 1.f * Power);
	if (Power > 0.2f && Engine != ELMEngine::Dead)
		DashText->SetText(FText::FromString(FString::Printf(TEXT("%d km/h%s"), FMath::RoundToInt(FMath::Abs(Speed) * 3.6f), Engine == ELMEngine::Failing ? TEXT("  !") : TEXT(""))));
	else DashText->SetText(FText::GetEmpty());
	// radio: static while it fails or the battery is weak
	const bool bRadio = Station > 0 && Power > 0.3f && Engine != ELMEngine::Dead;
	if (RadioSnd) RadioSnd->SetVolumeMultiplier(bRadio ? (Engine == ELMEngine::Failing ? FMath::FRandRange(0.03f, 0.35f) : 0.35f) : 0.f);
	if (StaticSnd) StaticSnd->SetVolumeMultiplier(bRadio ? (Engine == ELMEngine::Failing ? 0.6f : (Station == 4 ? 0.2f : 0.f)) : 0.f);
}

void ALMCar::OnRep_Station()
{
	if (!RadioSnd) return;
	const int32 S = FMath::Clamp(Station, 0, 4);
	RadioSnd->Stop();
	if (S > 0 && S < 4)
		if (USoundBase* Snd = LMA::Sound(Stations[S].Sound)) { RadioSnd->SetSound(Snd); RadioSnd->Play(FMath::FRandRange(0.f, 30.f)); }
}

void ALMCar::NextStation() { Station = (Station + 1) % 5; OnRep_Station(); }
FString ALMCar::StationName() const { return Stations[FMath::Clamp(Station, 0, 4)].Name; }

void ALMCar::OnRep_Engine()
{
	if (Engine != ELMEngine::Cranking && CrankSnd) { CrankSnd->Stop(); CrankSnd = nullptr; }
}

void ALMCar::OnRep_Hood()
{
	for (UActorComponent* C : GetComponentsByTag(UStaticMeshComponent::StaticClass(), "hoodpanel"))
		Cast<UStaticMeshComponent>(C)->SetVisibility(bHoodOpen);
	PartsMesh->SetVisibility(bHoodOpen);
	LMA::Play3D(this, "car_door", HoodPos(), 0.8f, 0.7f, 25.f);
}

void ALMCar::Crank(bool bOk)
{
	CrankSnd = LMA::Loop(BodyPivot, "crank_loop", 1.f, 40.f);
	if (CrankSnd) { CrankSnd->SetRelativeLocation(FVector(180, 0, 80)); CrankSnd->Play(); }
	FTimerHandle H;
	TWeakObjectPtr<ALMCar> Self(this);
	GetWorldTimerManager().SetTimer(H, [Self, bOk]()
	{
		if (!Self.IsValid()) return;
		if (Self->CrankSnd) { Self->CrankSnd->Stop(); Self->CrankSnd = nullptr; }
		if (bOk) LMA::Play3D(Self.Get(), "car_start", Self->GetActorLocation(), 1.f, 1.f, 60.f);
		else LMA::Play3D(Self.Get(), "sputter", Self->HoodPos(), 1.f, 1.f, 45.f);
	}, bOk ? 2.2f : 2.6f, false);
}

void ALMCar::Horn()
{
	if (Power > 0.2f) LMA::Play3D(this, "horn", HoodPos(), 1.f, 1.f, 120.f);
}

void ALMCar::OpenDoorFx()
{
	LMA::Play3D(this, "car_door", GetActorLocation() + FVector(0, 0, 100), 0.9f, FMath::FRandRange(0.95f, 1.05f), 25.f);
}

void ALMCar::ShowCabin(bool bShow)
{
	if (bCabinShown == bShow) return;
	bCabinShown = bShow;
	Cabin->SetVisibility(bShow);
}

FVector ALMCar::SeatEye(int32 I) const { return BodyPivot->GetComponentTransform().TransformPosition(SeatEyes[FMath::Clamp(I, 0, 3)]); }
FVector ALMCar::SeatDoor(int32 I) const { return GetActorTransform().TransformPosition(SeatDoors[FMath::Clamp(I, 0, 3)]); }
FVector ALMCar::HoodPos() const { return GetActorTransform().TransformPosition(Hood); }
FVector ALMCar::FuelPos() const { return GetActorTransform().TransformPosition(FuelCap); }
FVector ALMCar::FusePos() const { return GetActorTransform().TransformPosition(FuseBox); }
USceneComponent* ALMCar::SeatAnchor(int32 I) const { return Seats.IsValidIndex(I) ? Seats[I].Get() : nullptr; }
