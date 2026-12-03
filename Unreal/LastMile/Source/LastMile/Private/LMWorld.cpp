#include "LMWorld.h"
#include "LMAssets.h"
#include "LMMeshBuilder.h"
#include "LMDoor.h"
#include "ProceduralMeshComponent.h"
#include "Components/HierarchicalInstancedStaticMeshComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/BoxComponent.h"
#include "Components/CapsuleComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SpotLightComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/SkyLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/PostProcessComponent.h"
#include "Components/TextRenderComponent.h"
#include "Engine/StaticMesh.h"
#include "PhysicsEngine/BodySetup.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "Camera/PlayerCameraManager.h"

const FBox2D ALMWorld::HouseRect(FVector2D(34, -26), FVector2D(50, -14));
const FBox2D ALMWorld::ShopRect(FVector2D(-41, -145), FVector2D(-27, -135));
const FBox2D ALMWorld::WorkshopRect(FVector2D(-41, -156), FVector2D(-31, -145));
const FBox2D ALMWorld::CanopyRect(FVector2D(-20, -147), FVector2D(-10, -133));
const FBox2D ALMWorld::LotRect(FVector2D(-47, -162), FVector2D(-6, -124));
const FBox2D ALMWorld::TunnelRect(FVector2D(28, -316), FVector2D(54, -224));
const FBox2D ALMWorld::RampA(FVector2D(37, -241), FVector2D(43, -225));
const FBox2D ALMWorld::RampB(FVector2D(37, -315), FVector2D(43, -299));
const FBox2D ALMWorld::CampRect(FVector2D(-70, -70), FVector2D(-52, -52));

static const float X0 = -160.f, X1 = 160.f, Y0 = -520.f, Y1 = 1140.f, CELL = 5.f;
static FVector M3(float X, float Y, float Z) { return FVector(X, Y, Z) * 100.f; }

// a deterministic value noise (FastNoiseLite-like smoothness, no dependency)
static float Hash2(int32 X, int32 Y, int32 S)
{
	uint32 H = uint32(X) * 374761393u + uint32(Y) * 668265263u + uint32(S) * 2246822519u;
	H = (H ^ (H >> 13)) * 1274126177u;
	return float(H & 0xFFFFFF) / float(0xFFFFFF) * 2.f - 1.f;
}
static float VNoise(float X, float Y, int32 S)
{
	const int32 Xi = FMath::FloorToInt(X), Yi = FMath::FloorToInt(Y);
	const float Fx = X - Xi, Fy = Y - Yi;
	const float U = Fx * Fx * (3 - 2 * Fx), V = Fy * Fy * (3 - 2 * Fy);
	const float A = Hash2(Xi, Yi, S), B = Hash2(Xi + 1, Yi, S), C = Hash2(Xi, Yi + 1, S), D = Hash2(Xi + 1, Yi + 1, S);
	return FMath::Lerp(FMath::Lerp(A, B, U), FMath::Lerp(C, D, U), V);
}
static float Fbm(float X, float Y, int32 S)
{
	float Sum = 0, Amp = 0.6f, F = 1.f;
	for (int32 o = 0; o < 4; ++o) { Sum += VNoise(X * F, Y * F, S + o * 31) * Amp; Amp *= 0.5f; F *= 2.03f; }
	return Sum;
}
static float FlatK(float X, float Y, const FBox2D& R, float Margin)
{
	const float Dx = FMath::Max3(R.Min.X - X, X - R.Max.X, 0.f);
	const float Dy = FMath::Max3(R.Min.Y - Y, Y - R.Max.Y, 0.f);
	return 1.f - FMath::SmoothStep(0.f, Margin, FMath::Sqrt(Dx * Dx + Dy * Dy));
}

ALMWorld::ALMWorld()
{
	PrimaryActorTick.bCanEverTick = true;
	bReplicates = false;
	Root = CreateDefaultSubobject<USceneComponent>(TEXT("Root"));
	RootComponent = Root;
}

// ===================================================================== heights
float ALMWorld::HeightM(float X, float Y) const
{
	float H = Fbm(X * 0.012f, Y * 0.012f, 9137) * 3.2f + VNoise(X * 0.04f + 100.f, Y * 0.04f, 77) * 0.45f;
	if (Y > LM::RoadEndY - 30.f && Y < LM::RoadStartY + 60.f)
	{
		const float D = FMath::Abs(X - LM::RoadX(Y));
		const float K = FMath::SmoothStep(6.5f, 24.f, D);
		H = FMath::Lerp(-0.06f, H, K);
		H -= 0.45f * FMath::Exp(-FMath::Square((D - 6.4f) / 0.9f)); // the drainage ditch
	}
	const FBox2D Flats[] = { HouseRect, LotRect, TunnelRect, FBox2D(FVector2D(-12, -350), FVector2D(12, -310)), CampRect };
	const float Margins[] = { 14.f, 10.f, 12.f, 10.f, 8.f };
	for (int32 i = 0; i < 5; ++i)
	{
		const float K = FlatK(X, Y, Flats[i], Margins[i]);
		if (K > 0.f) H = FMath::Lerp(H, 0.f, K);
	}
	return H;
}

FVector ALMWorld::GroundAt(float XM, float YM, float LiftM) const
{
	return M3(XM, YM, HeightM(XM, YM) + LiftM);
}

bool ALMWorld::InHole(float X, float Y) const
{
	return RampA.IsInside(FVector2D(X, Y)) || RampB.IsInside(FVector2D(X, Y));
}

bool ALMWorld::IsUnderground(const FVector& P) const
{
	return P.Z < -200.f && TunnelRect.ExpandBy(4.f).IsInside(FVector2D(P.X, P.Y) / 100.f);
}

float ALMWorld::Indoor(const FVector& P) const
{
	if (IsUnderground(P)) return 1.f;
	const FVector2D V(P.X / 100.f, P.Y / 100.f);
	if (HouseRect.IsInside(V) || ShopRect.IsInside(V) || WorkshopRect.IsInside(V)) return 0.75f;
	return 0.f;
}

// ===================================================================== build
void ALMWorld::Build(int32 Seed, ELMNight Night, int32 InQuality)
{
	if (bBuilt) return;
	WorldSeed = Seed;
	NightKind = Night;
	Quality = InQuality;
	Rng.Initialize(Seed);
	Solids = { HouseRect.ExpandBy(0.2f), ShopRect.ExpandBy(0.2f), WorkshopRect.ExpandBy(0.2f) };
	Environment();
	Terrain();
	Road();
	House();
	Station();
	Tunnel();
	Barrier();
	Roadside();
	Camp();
	Forest();
	Undergrowth();
	Bounds();
	Graph();
	{
		const float Y = 640.f;
		const FVector2D D = LM::RoadDir(Y);
		const FVector2D Left(-D.Y, D.X);
		const FVector2D H = FVector2D(LM::RoadX(Y), Y) - Left * 6.f;
		HitchPos = GroundAt(H.X, H.Y);
	}
	bBuilt = true;
}

// ===================================================================== helpers
UStaticMeshComponent* ALMWorld::AddMesh(UStaticMesh* M, const FTransform& Xf, bool bShadow, float CullM)
{
	if (!M) return nullptr;
	UStaticMeshComponent* C = NewObject<UStaticMeshComponent>(this);
	C->SetStaticMesh(M);
	C->SetMobility(EComponentMobility::Static);
	C->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	C->SetCastShadow(bShadow);
	if (CullM > 0.f) C->SetCullDistance(CullM * 100.f);
	C->SetupAttachment(Root);
	C->SetWorldTransform(Xf);
	C->RegisterComponent();
	return C;
}

UBoxComponent* ALMWorld::Collider(const FVector& Center, const FVector& Size, const FRotator& Rot, FName Surface, bool bTrees)
{
	UBoxComponent* B = NewObject<UBoxComponent>(this);
	B->SetBoxExtent(Size * 0.5f, false);
	B->SetMobility(EComponentMobility::Static);
	B->SetCollisionProfileName(TEXT("BlockAll"));
	if (bTrees) B->SetCollisionObjectType(ECC_GameTraceChannel1);
	B->SetHiddenInGame(true);
	B->SetCanEverAffectNavigation(false);
	if (Surface != NAME_None) B->ComponentTags.Add(Surface);
	B->SetupAttachment(Root);
	B->SetWorldLocationAndRotation(Center, Rot);
	B->RegisterComponent();
	return B;
}

void ALMWorld::Box(FLMMeshBuilder& B, int32 Slot, const FVector& Center, const FVector& Size, const FRotator& Rot, FName Surface)
{
	B.AddBox(Slot, FTransform(Rot, Center), Size);
	if (Surface != NAME_None) Collider(Center, Size, Rot, Surface);
}

void ALMWorld::FinishBatch(FLMMeshBuilder& B, const TArray<UMaterialInterface*>& Mats, bool bShadow, float CullM)
{
	if (B.IsEmpty()) return;
	UStaticMesh* SM = B.BuildStaticMesh(this, Mats);
	AddMesh(SM, FTransform::Identity, bShadow, CullM);
}

// A wall along X (bAlongX: from A to Bv at y = Fixed) or along Y, with openings (centre, width, top, bottom).
void ALMWorld::Wall(FLMMeshBuilder& B, int32 Slot, bool bAlongX, float Fixed, float A, float Bv, float Z0, float H, float Thick,
	const TArray<FVector4>& Openings, FName Surface)
{
	TArray<FVector4> Cuts = Openings;
	Cuts.Sort([](const FVector4& P, const FVector4& Q) { return P.X < Q.X; });
	auto Piece = [&](float From, float To, float Zb, float Hh)
	{
		if (To - From < 0.01f || Hh < 0.01f) return;
		const float Mid = (From + To) * 0.5f, Len = To - From;
		if (bAlongX) Box(B, Slot, M3(Mid, Fixed, Zb + Hh * 0.5f), M3(Len, Thick, Hh), FRotator::ZeroRotator, Surface);
		else Box(B, Slot, M3(Fixed, Mid, Zb + Hh * 0.5f), M3(Thick, Len, Hh), FRotator::ZeroRotator, Surface);
	};
	float Cur = FMath::Min(A, Bv);
	const float Hi = FMath::Max(A, Bv);
	for (const FVector4& O : Cuts)
	{
		const float S0 = O.X - O.Y * 0.5f, S1 = O.X + O.Y * 0.5f;
		const float Top = O.Z > 0.f ? O.Z : 2.1f;
		const float Bottom = O.W;
		Piece(Cur, S0, Z0, H);
		Piece(S0, S1, Z0 + Top, H - Top);
		Piece(S0, S1, Z0, Bottom);
		Cur = S1;
	}
	Piece(Cur, Hi, Z0, H);
}

void ALMWorld::AddIA(FName Id, FName Kind, const FVector& Pos, const FString& Label, float R, FName Data, int32 I)
{
	FLMInteract X;
	X.Id = Id; X.Kind = Kind; X.Pos = Pos; X.Label = Label; X.R = R; X.Data = Data; X.I = I;
	Interactables.Add(Id, X);
}

void ALMWorld::AddHide(FName Id, const FVector& Pos, const FVector& Eye, float Yaw, const FString& Label, bool bCrouch)
{
	FLMHide H;
	H.Id = Id; H.Pos = Pos; H.Eye = Eye; H.Yaw = Yaw; H.Label = Label; H.bCrouch = bCrouch;
	Hides.Add(Id, H);
	AddIA(FName(*(TEXT("hide:") + Id.ToString())), "hide", Pos + FVector(0, 0, 80), Label, 190.f, Id);
}

void ALMWorld::AddNote(FName Id, const FVector& Pos, const FString& Title, const FString& Text)
{
	FLMNote N;
	N.Title = Title; N.Text = Text;
	Notes.Add(Id, N);
	FLMMeshBuilder B(1);
	B.AddBox(0, FTransform(FRotator(0, Rng.FRandRange(0, 360), 0), Pos + FVector(0, 0, 0.3f)), FVector(21, 29, 0.4f));
	FinishBatch(B, { LMA::Surface("Plaster", FLinearColor(1.5f, 1.4f, 1.15f)) }, false, 40.f);
	AddIA(FName(*(TEXT("note:") + Id.ToString())), "note", Pos, FString(TEXT("اقرأ: ")) + Title, 170.f, Id);
}

ALMDoor* ALMWorld::AddDoor(FName Id, const FVector& Hinge, float YawDeg, float W, float H, UMaterialInterface* Mat, float SwingDeg, ELMItem Key, bool bMetal)
{
	FActorSpawnParameters P;
	P.Owner = this;
	ALMDoor* D = GetWorld()->SpawnActor<ALMDoor>(ALMDoor::StaticClass(), Hinge, FRotator(0, YawDeg, 0), P);
	if (!D) return nullptr;
	D->Setup(Id, W * 100.f, H * 100.f, Mat, SwingDeg, Key, bMetal);
	Doors.Add(Id, D);
	AddIA(FName(*(TEXT("door:") + Id.ToString())), "door", D->Center(), TEXT("باب"), 200.f, Id);
	return D;
}

UPointLightComponent* ALMWorld::AddLight(const FVector& At, FLinearColor C, float Lumens, float RadiusM, bool bShadow, float FlickerSpeed, bool bBulb)
{
	UPointLightComponent* L = NewObject<UPointLightComponent>(this);
	L->SetMobility(EComponentMobility::Movable);
	L->SetIntensityUnits(ELightUnits::Lumens);
	L->SetIntensity(Lumens);
	L->SetLightColor(C);
	L->SetAttenuationRadius(RadiusM * 100.f);
	L->SetCastShadows(bShadow);
	L->SetVolumetricScatteringIntensity(1.5f);
	L->SetSourceRadius(4.f);
	L->SetupAttachment(Root);
	L->SetWorldLocation(At);
	L->RegisterComponent();
	UMaterialInstanceDynamic* Glow = nullptr;
	if (bBulb)
	{
		FLMMeshBuilder B(1);
		B.AddSphere(0, FTransform(At), 5.f, 5, 8);
		Glow = UMaterialInstanceDynamic::Create(LMA::Master("Glow"), this);
		if (Glow) { Glow->SetVectorParameterValue("Color", C); Glow->SetScalarParameterValue("Strength", Lumens > 1.f ? 12.f : 0.f); }
		FinishBatch(B, { Glow }, false, 80.f);
	}
	if (FlickerSpeed > 0.f)
	{
		FLMFlicker F;
		F.Light = L; F.Base = Lumens; F.Speed = FlickerSpeed; F.Phase = Rng.FRandRange(0, 10); F.Glow = Glow;
		Flickers.Add(F);
	}
	return L;
}

UTextRenderComponent* ALMWorld::Text3D(const FString& S, const FVector& At, float YawDeg, float SizeCm, FColor C)
{
	UTextRenderComponent* T = NewObject<UTextRenderComponent>(this);
	T->SetText(FText::FromString(S));
	T->SetWorldSize(SizeCm);
	T->SetTextRenderColor(C);
	T->SetHorizontalAlignment(EHTA_Center);
	T->SetVerticalAlignment(EVRTA_TextCenter);
	T->SetupAttachment(Root);
	T->SetWorldLocationAndRotation(At, FRotator(0, YawDeg, 0));
	T->RegisterComponent();
	return T;
}

UStaticMeshComponent* ALMWorld::Prop(FName Name, const FVector& At, float YawDeg, float Scale, const FVector& ColSize, FName Surface)
{
	UStaticMeshComponent* C = AddMesh(LMA::Mesh(Name), FTransform(FRotator(0, YawDeg, 0), At, FVector(Scale)), true, 120.f);
	if (!ColSize.IsZero())
		Collider(At + FRotator(0, YawDeg, 0).RotateVector(FVector(0, 0, ColSize.Z * 0.5f)), ColSize, FRotator(0, YawDeg, 0), Surface);
	return C;
}

// ===================================================================== environment: NightFall's sky, the moon, fog
void ALMWorld::Environment()
{
	const bool bRain = NightKind == ELMNight::Rain;
	// NightFall3D's moon direction: high in the east-south-east, behind the house
	const FVector MoonDir = FVector(0.55f, -0.35f, 0.42f).GetSafeNormal();
	// the sky dome: NightFall's sky (Milky Way photograph, the owner's moon, slow clouds)
	{
		FLMMeshBuilder B(1);
		B.AddSphere(0, FTransform(FRotator::ZeroRotator, FVector::ZeroVector, FVector(-1, 1, 1)), 4000000.f, 24, 48);
		SkyMat = UMaterialInstanceDynamic::Create(LMA::Master("Sky"), this);
		if (SkyMat)
		{
			if (UTexture2D* T = LMA::Tex("T_Milkyway")) SkyMat->SetTextureParameterValue("NightTex", T);
			if (UTexture2D* T = LMA::Tex("T_Moon")) SkyMat->SetTextureParameterValue("MoonTex", T);
			SkyMat->SetVectorParameterValue("MoonDir", FLinearColor(MoonDir.X, MoonDir.Y, MoonDir.Z, 0));
			SkyMat->SetScalarParameterValue("Clouds", bRain ? 1.f : 0.35f);
			SkyMat->SetScalarParameterValue("MoonVis", bRain ? 0.08f : 1.f);
			SkyMat->SetScalarParameterValue("Dawn", 0.f);
			SkyMat->SetScalarParameterValue("Flash", 0.f);
		}
		UStaticMesh* SM = B.BuildStaticMesh(this, { SkyMat });
		SkyDome = AddMesh(SM, FTransform::Identity, false, 0.f);
		if (SkyDome) { SkyDome->SetMobility(EComponentMobility::Movable); SkyDome->bVisibleInRayTracing = false; SkyDome->SetAffectDistanceFieldLighting(false); }
	}
	Moon = NewObject<UDirectionalLightComponent>(this);
	Moon->SetMobility(EComponentMobility::Movable);
	Moon->SetupAttachment(Root);
	Moon->SetWorldRotation((-MoonDir).Rotation());
	MoonBase = bRain ? 0.08f : 0.32f;
	Moon->SetIntensity(MoonBase);                 // lux
	Moon->SetLightColor(FLinearColor(0.55f, 0.64f, 0.86f));
	Moon->SetCastShadows(true);
	Moon->SetVolumetricScatteringIntensity(1.4f);
	Moon->SetAtmosphereSunLight(false);
	Moon->DynamicShadowDistanceMovableLight = 6000.f;
	Moon->RegisterComponent();
	SkyLight = NewObject<USkyLightComponent>(this);
	SkyLight->SetMobility(EComponentMobility::Movable);
	SkyLight->SetupAttachment(Root);
	SkyLight->bRealTimeCapture = true;
	SkyBase = bRain ? 0.6f : 0.85f;
	SkyLight->SetIntensity(SkyBase);
	SkyLight->SetLightColor(FLinearColor(0.45f, 0.55f, 0.85f));
	SkyLight->bLowerHemisphereIsBlack = false;
	SkyLight->SetLowerHemisphereColor(FLinearColor(0.02f, 0.025f, 0.03f));
	SkyLight->RegisterComponent();
	Fog = NewObject<UExponentialHeightFogComponent>(this);
	Fog->SetupAttachment(Root);
	Fog->SetFogDensity(bRain ? 0.06f : 0.035f);
	Fog->SetFogHeightFalloff(0.12f);
	Fog->SetFogInscatteringColor(FLinearColor(0.012f, 0.016f, 0.026f));
	Fog->SetVolumetricFog(Quality >= 1);
	Fog->SetVolumetricFogScatteringDistribution(0.55f);
	Fog->SetVolumetricFogAlbedo(FColor(140, 150, 165));
	Fog->SetVolumetricFogExtinctionScale(bRain ? 2.2f : 1.4f);
	Fog->SetVolumetricFogDistance(6000.f);
	Fog->RegisterComponent();
	Post = NewObject<UPostProcessComponent>(this);
	Post->SetupAttachment(Root);
	Post->bUnbound = true;
	FPostProcessSettings& S = Post->Settings;
	S.bOverride_AutoExposureMethod = true; S.AutoExposureMethod = EAutoExposureMethod::AEM_Manual;
	S.bOverride_AutoExposureBias = true; S.AutoExposureBias = 9.5f;
	S.bOverride_BloomIntensity = true; S.BloomIntensity = 0.45f;
	S.bOverride_VignetteIntensity = true; S.VignetteIntensity = 0.55f;
	S.bOverride_FilmGrainIntensity = true; S.FilmGrainIntensity = 0.12f;
	S.bOverride_ColorSaturation = true; S.ColorSaturation = FVector4(0.82f, 0.85f, 0.92f, 1.f);
	S.bOverride_ColorContrast = true; S.ColorContrast = FVector4(1.08f, 1.08f, 1.08f, 1.f);
	S.bOverride_SceneFringeIntensity = true; S.SceneFringeIntensity = 0.25f;
	S.bOverride_MotionBlurAmount = true; S.MotionBlurAmount = 0.f;
	S.bOverride_LumenSceneLightingQuality = true; S.LumenSceneLightingQuality = Quality >= 2 ? 2.f : 1.f;
	Post->RegisterComponent();
	SetBrightness(1.f);
	if (bRain) LMA::SetWet(1.f); else LMA::SetWet(0.f);
}

void ALMWorld::SetBrightness(float B)
{
	if (Post) { Post->Settings.AutoExposureBias = 9.5f + FMath::Log2(FMath::Max(B, 0.1f)) * 1.5f; }
}

void ALMWorld::SetDawn(float K)
{
	Dawn = K;
	if (SkyMat) SkyMat->SetScalarParameterValue("Dawn", K);
	if (Moon) { Moon->SetIntensity(FMath::Lerp(MoonBase, 3.f, K)); Moon->SetLightColor(FMath::Lerp(FLinearColor(0.55f, 0.64f, 0.86f), FLinearColor(1.f, 0.68f, 0.45f), K)); }
	if (Fog) Fog->SetFogInscatteringColor(FMath::Lerp(FLinearColor(0.012f, 0.016f, 0.026f), FLinearColor(0.35f, 0.22f, 0.14f), K));
}

void ALMWorld::Lightning() { Bolt = 1.f; }

// ===================================================================== terrain (the forest floor: NightFall's leaf litter and soil)
void ALMWorld::Terrain()
{
	const int32 NX = int32((X1 - X0) / CELL), NY = int32((Y1 - Y0) / CELL);
	TArray<float> H;
	TArray<uint8> Soil;
	H.SetNum((NX + 1) * (NY + 1));
	Soil.SetNum((NX + 1) * (NY + 1));
	for (int32 j = 0; j <= NY; ++j)
		for (int32 i = 0; i <= NX; ++i)
		{
			const float X = X0 + i * CELL, Y = Y0 + j * CELL;
			H[j * (NX + 1) + i] = HeightM(X, Y);
			// bare soil near the road shoulders, the clearings and the trails; leaf litter elsewhere
			float S = 0.f;
			const float D = FMath::Abs(X - LM::RoadX(Y));
			S = FMath::Max(S, 1.f - FMath::SmoothStep(5.f, 11.f, D));
			if (!Clear(X, Y) && Fbm(X * 0.05f, Y * 0.05f, 5) > 0.35f) S = FMath::Max(S, 0.6f);
			if (NearPoly(FVector2D(X, Y), { FVector2D(44, -26), FVector2D(47, -90), FVector2D(43, -160), FVector2D(40, -224) }, 3.5f)) S = 1.f;
			for (const FBox2D& R : { HouseRect.ExpandBy(4.f), CampRect, TunnelRect.ExpandBy(3.f) })
				if (R.IsInside(FVector2D(X, Y))) S = FMath::Max(S, 0.85f);
			Soil[j * (NX + 1) + i] = (uint8)FMath::Clamp(S * 255.f, 0.f, 255.f);
		}
	const int32 CH = 16;
	UMaterialInterface* Ground = LMA::Ground();
	for (int32 cj = 0; cj < NY; cj += CH)
		for (int32 ci = 0; ci < NX; ci += CH)
		{
			FLMMeshBuilder B(1);
			B.Tile[0] = 3.f;
			for (int32 j = cj; j < FMath::Min(cj + CH, NY); ++j)
				for (int32 i = ci; i < FMath::Min(ci + CH, NX); ++i)
				{
					const float Xa = X0 + i * CELL, Ya = Y0 + j * CELL;
					if (InHole(Xa + CELL * 0.5f, Ya + CELL * 0.5f)) continue;
					auto Vx = [&](int32 ii, int32 jj) {
						FLMMeshVert V;
						V.P = M3(X0 + ii * CELL, Y0 + jj * CELL, H[jj * (NX + 1) + ii]);
						// normal from neighbours
						const float Hl = H[jj * (NX + 1) + FMath::Max(ii - 1, 0)], Hr = H[jj * (NX + 1) + FMath::Min(ii + 1, NX)];
						const float Hd = H[FMath::Max(jj - 1, 0) * (NX + 1) + ii], Hu = H[FMath::Min(jj + 1, NY) * (NX + 1) + ii];
						V.N = FVector(Hl - Hr, Hd - Hu, 2.f * CELL).GetSafeNormal();
						V.T = FVector(1, 0, 0);
						V.UV = FVector2D(V.P.X, V.P.Y) / 300.f;
						V.C = FColor(Soil[jj * (NX + 1) + ii], 0, 0, 255);
						return V;
					};
					const FLMMeshVert A = Vx(i, j), Bv = Vx(i + 1, j), C = Vx(i, j + 1), D = Vx(i + 1, j + 1);
					B.AddTri(0, A, Bv, D, FVector::UpVector);
					B.AddTri(0, A, D, C, FVector::UpVector);
				}
			if (B.IsEmpty()) continue;
			UProceduralMeshComponent* P = NewObject<UProceduralMeshComponent>(this);
			P->SetupAttachment(Root);
			P->bUseComplexAsSimpleCollision = true;
			P->SetCollisionProfileName(TEXT("BlockAll"));
			P->ComponentTags.Add("grass");
			P->SetCastShadow(false);
			P->RegisterComponent();
			B.BuildInto(P, { Ground }, true);
		}
	// fill the gaps between the cell-sized holes and the ramp walls
	for (const FBox2D& R : { RampA, RampB })
	{
		const float Cx0 = FMath::FloorToFloat((R.Min.X - X0) / CELL) * CELL + X0, Cx1 = FMath::CeilToFloat((R.Max.X - X0) / CELL) * CELL + X0;
		const float Cy0 = FMath::FloorToFloat((R.Min.Y - Y0) / CELL) * CELL + Y0, Cy1 = FMath::CeilToFloat((R.Max.Y - Y0) / CELL) * CELL + Y0;
		FLMMeshBuilder B(1);
		B.Tile[0] = 3.f;
		Box(B, 0, M3((Cx0 + R.Min.X) * 0.5f, (Cy0 + Cy1) * 0.5f, -0.15f), M3(R.Min.X - Cx0, Cy1 - Cy0, 0.3f), FRotator::ZeroRotator, "grass");
		Box(B, 0, M3((Cx1 + R.Max.X) * 0.5f, (Cy0 + Cy1) * 0.5f, -0.15f), M3(Cx1 - R.Max.X, Cy1 - Cy0, 0.3f), FRotator::ZeroRotator, "grass");
		Box(B, 0, M3(R.GetCenter().X, (Cy0 + R.Min.Y) * 0.5f, -0.15f), M3(R.GetSize().X, R.Min.Y - Cy0, 0.3f), FRotator::ZeroRotator, "grass");
		Box(B, 0, M3(R.GetCenter().X, (Cy1 + R.Max.Y) * 0.5f, -0.15f), M3(R.GetSize().X, Cy1 - R.Max.Y, 0.3f), FRotator::ZeroRotator, "grass");
		FinishBatch(B, { LMA::Surface("Soil") }, false);
	}
}

// ===================================================================== road (asphalt, gravel shoulders, worn paint)
void ALMWorld::Road()
{
	FLMMeshBuilder B(3);
	B.Tile[0] = 4.f; B.Tile[1] = 3.f; B.Tile[2] = 1.f;
	const float W = LM::RoadHalf, Sh = 1.4f, Step = 4.f;
	FVector PrevL, PrevR, PrevSL, PrevSR;
	bool bFirst = true;
	float Along = 0.f;
	int32 Seg = 0;
	for (float Y = LM::RoadStartY + 40.f; Y >= LM::RoadEndY - 0.01f; Y -= Step, Along += Step, ++Seg)
	{
		const float Cx = LM::RoadX(Y);
		const FVector2D D = LM::RoadDir(Y);
		const FVector Side(-D.Y, D.X, 0);
		const FVector C = M3(Cx, Y, 0.03f);
		const FVector L = C - Side * W * 100.f, R = C + Side * W * 100.f;
		const FVector SL = C - Side * (W + Sh) * 100.f - FVector(0, 0, 4), SR = C + Side * (W + Sh) * 100.f - FVector(0, 0, 4);
		if (!bFirst)
		{
			B.AddQuad(0, PrevL, PrevR, R, L, FVector::UpVector);
			B.AddQuad(1, PrevSL, PrevL, L, SL, FVector::UpVector);
			B.AddQuad(1, PrevR, PrevSR, SR, R, FVector::UpVector);
			// the dashed centre line and the edge lines, worn away here and there
			const FVector Pc = (PrevL + PrevR) * 0.5f + FVector(0, 0, 0.6f), Cc = (L + R) * 0.5f + FVector(0, 0, 0.6f);
			const FVector Pside = (PrevR - PrevL).GetSafeNormal();
			if (Seg % 3 != 0 && Hash2(Seg, 3, 9) > -0.6f)
				B.AddQuad(2, Pc - Pside * 7.f, Pc + Pside * 7.f, Cc + Pside * 7.f, Cc - Pside * 7.f, FVector::UpVector, FColor(150, 115, 30), false);
			for (float Sg : { -1.f, 1.f })
			{
				if (Hash2(Seg, Sg > 0 ? 5 : 6, 11) < -0.5f) continue;
				const FVector Pe = (Sg < 0 ? PrevL : PrevR) - Pside * Sg * 30.f + FVector(0, 0, 0.6f);
				const FVector Ce = (Sg < 0 ? L : R) - Pside * Sg * 30.f + FVector(0, 0, 0.6f);
				B.AddQuad(2, Pe - Pside * 6.f, Pe + Pside * 6.f, Ce + Pside * 6.f, Ce - Pside * 6.f, FVector::UpVector, FColor(170, 170, 165), false);
			}
		}
		bFirst = false;
		PrevL = L; PrevR = R; PrevSL = SL; PrevSR = SR;
	}
	UProceduralMeshComponent* P = NewObject<UProceduralMeshComponent>(this);
	P->SetupAttachment(Root);
	P->bUseComplexAsSimpleCollision = true;
	P->SetCollisionProfileName(TEXT("BlockAll"));
	P->ComponentTags.Add("asphalt");
	P->SetCastShadow(false);
	P->RegisterComponent();
	B.BuildInto(P, { LMA::Surface("Asphalt"), LMA::Surface("Soil", FLinearColor(0.8f, 0.78f, 0.75f)), LMA::Painted(FLinearColor(0.7f, 0.7f, 0.65f), 0.7f) }, true);
	// the fallen tree behind the start: there is no going back
	FLMMeshBuilder T(1);
	T.Tile[0] = 2.f;
	const FVector At = GroundAt(LM::RoadX(LM::RoadStartY + 30.f), LM::RoadStartY + 30.f, 0.5f);
	T.AddCylinder(0, FTransform(FRotator(-90, 15, 0), At - FRotator(0, 15, 0).RotateVector(FVector(800, 0, 0))), 50.f, 40.f, 1600.f, 10);
	FinishBatch(T, { LMA::Surface("Bark") });
	Collider(At, FVector(1600, 120, 160), FRotator(0, 15, 0), "wood");
}

// ===================================================================== forest: NightFall3D's trees (procedural pines, dead trees), its giant tree
UStaticMesh* ALMWorld::TreeMesh(int32 Variant)
{
	FRandomStream R(100 + Variant);
	const float Hgt = R.FRandRange(13.f, 19.f) * 100.f;
	FLMMeshBuilder B(2);
	B.Tile[0] = 1.5f;
	B.AddCylinder(0, FTransform(FVector(0, 0, -30)), 32.f, 7.f, Hgt, 9, false);
	if (Variant == 2)
	{
		for (int32 i = 0; i < 9; ++i)
		{
			const float Len = R.FRandRange(180.f, 360.f);
			const float Z = R.FRandRange(Hgt * 0.35f, Hgt * 0.9f);
			const FRotator Rot(R.FRandRange(35.f, 70.f), R.FRandRange(0.f, 360.f), 0);
			B.AddCylinder(0, FTransform(Rot, FVector(0, 0, Z)), 7.f, 1.f, Len, 4, false);
		}
	}
	else
	{
		const int32 Layers = 8;
		for (int32 i = 0; i < Layers; ++i)
		{
			const float F = float(i) / (Layers - 1);
			const float Rb = FMath::Lerp(290.f, 60.f, F) * R.FRandRange(0.8f, 1.1f);
			const float Hh = FMath::Lerp(340.f, 160.f, F);
			const FVector C(R.FRandRange(-15.f, 15.f), R.FRandRange(-15.f, 15.f), FMath::Lerp(Hgt * 0.38f, Hgt - 70.f, F));
			// vertex colour red = how much the branch sways (more at the tips)
			B.AddCylinder(1, FTransform(FRotator(R.FRandRange(-5.f, 5.f), R.FRandRange(0.f, 360.f), 0), C), Rb, 0.f, Hh, 9, false, FColor(0, 0, 0), 0.f);
		}
	}
	UMaterialInterface* Leaves = LMA::Foliage(Variant == 3 ? FLinearColor(0.9f, 0.75f, 0.55f) : FLinearColor(1.f, 1.f, 1.f));
	UStaticMesh* SM = B.BuildStaticMesh(this, { LMA::Surface("Bark"), Leaves });
	if (SM)
	{
		// a trunk you bump into (the creature walks through: it ignores the forest channel)
		SM->CreateBodySetup();
		if (UBodySetup* BS = SM->GetBodySetup())
		{
			FKSphylElem E(32.f, 500.f);
			E.Center = FVector(0, 0, 330.f);
			BS->AggGeom.SphylElems.Add(E);
			BS->CollisionTraceFlag = CTF_UseSimpleAsComplex;
			BS->CreatePhysicsMeshes();
		}
	}
	return SM;
}

bool ALMWorld::NearPoly(const FVector2D& V, const TArray<FVector2D>& Pts, float R) const
{
	for (int32 i = 0; i + 1 < Pts.Num(); ++i)
	{
		const FVector2D A = Pts[i], Ab = Pts[i + 1] - Pts[i];
		const float T = FMath::Clamp(FVector2D::DotProduct(V - A, Ab) / FMath::Max(Ab.SizeSquared(), 0.001f), 0.f, 1.f);
		if (FVector2D::Distance(V, A + Ab * T) < R) return true;
	}
	return false;
}

bool ALMWorld::Clear(float X, float Y) const
{
	if (FMath::Abs(X - LM::RoadX(Y)) < 9.5f && Y > LM::RoadEndY - 20.f) return true;
	const FVector2D V(X, Y);
	for (const FBox2D& R : { HouseRect.ExpandBy(5.f), LotRect.ExpandBy(3.f), TunnelRect.ExpandBy(2.f),
		FBox2D(FVector2D(0, -26), FVector2D(34, -17)), FBox2D(FVector2D(-13, -345), FVector2D(13, -315)), CampRect.ExpandBy(2.f) })
		if (R.IsInside(V)) return true;
	if (NearPoly(V, { FVector2D(44, -26), FVector2D(47, -90), FVector2D(43, -160), FVector2D(40, -224) }, 2.6f)) return true;
	if (NearPoly(V, { FVector2D(40, -316), FVector2D(30, -322), FVector2D(8, -326) }, 2.6f)) return true;
	if (NearPoly(V, { FVector2D(-8, -60), FVector2D(-35, -62), FVector2D(-55, -60) }, 2.2f)) return true; // the path to the camp
	return false;
}

bool ALMWorld::TreeNear(const FVector2D& P, float R) const
{
	const int32 Cx = FMath::FloorToInt(P.X / 8.f), Cy = FMath::FloorToInt(P.Y / 8.f);
	for (int32 dy = -1; dy <= 1; ++dy)
		for (int32 dx = -1; dx <= 1; ++dx)
			if (const TArray<FVector2D>* L = TreeHash.Find(FIntPoint(Cx + dx, Cy + dy)))
				for (const FVector2D& T : *L)
					if (FVector2D::Distance(T, P) < R) return true;
	return false;
}

void ALMWorld::Forest()
{
	UStaticMesh* Meshes[4] = { TreeMesh(0), TreeMesh(1), TreeMesh(2), TreeMesh(3) };
	UHierarchicalInstancedStaticMeshComponent* H[4];
	for (int32 v = 0; v < 4; ++v)
	{
		H[v] = NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
		H[v]->SetStaticMesh(Meshes[v]);
		H[v]->SetupAttachment(Root);
		H[v]->SetCollisionProfileName(TEXT("BlockAll"));
		H[v]->SetCollisionObjectType(ECC_GameTraceChannel1);
		H[v]->ComponentTags.Add("grass");
		H[v]->SetCullDistances(0, Quality >= 1 ? 14000 : 9000);
		H[v]->SetCastShadow(true);
		H[v]->bAffectDistanceFieldLighting = false;
		H[v]->RegisterComponent();
	}
	const float Sp = 6.6f;
	for (float Y = Y0 + 4.f; Y < Y1; Y += Sp)
		for (float X = X0 + 4.f; X < X1; X += Sp)
		{
			const float x = X + Rng.FRandRange(-2.4f, 2.4f), y = Y + Rng.FRandRange(-2.4f, 2.4f);
			if (x < X0 + 2.f || x > X1 - 2.f || Clear(x, y)) continue;
			if (y > 170.f && FMath::Abs(x - LM::RoadX(y)) > 85.f) continue;
			if (Fbm(x * 0.02f, y * 0.02f, 77) < -0.45f && Rng.FRand() < 0.7f) continue; // small clearings
			int32 V = Rng.FRand() < 0.45f ? 0 : 1;
			if (Rng.FRand() < 0.08f) V = 2; else if (Rng.FRand() < 0.1f) V = 3;
			const float Sc = Rng.FRandRange(0.75f, 1.25f);
			H[V]->AddInstance(FTransform(FRotator(0, Rng.FRandRange(0, 360), 0), GroundAt(x, y, -0.15f), FVector(Sc)), true);
			TreeHash.FindOrAdd(FIntPoint(FMath::FloorToInt(x / 8.f), FMath::FloorToInt(y / 8.f))).Add(FVector2D(x, y));
		}
	// NightFall3D's giant tree, a few of them in the deep forest: landmarks you can find your way by
	const FVector2D Giants[] = { FVector2D(-95, 40), FVector2D(92, -120), FVector2D(-110, -260), FVector2D(85, 160), FVector2D(-60, -400) };
	for (const FVector2D& G : Giants)
	{
		if (UStaticMeshComponent* C = AddMesh(LMA::Mesh("world_tree"), FTransform(FRotator(0, Rng.FRandRange(0, 360), 0), GroundAt(G.X, G.Y, -0.3f), FVector(1.f)), true, 0.f))
			C->SetMobility(EComponentMobility::Static);
		Collider(GroundAt(G.X, G.Y, 6.f), FVector(500, 500, 1200), FRotator::ZeroRotator, "wood", true);
		TreeHash.FindOrAdd(FIntPoint(FMath::FloorToInt(G.X / 8.f), FMath::FloorToInt(G.Y / 8.f))).Add(G);
	}
}

UStaticMesh* ALMWorld::GrassMesh()
{
	// a few crossed cards cut from NightFall's fern / grass atlas (top-left grass blades)
	FLMMeshBuilder B(1);
	for (int32 k = 0; k < 3; ++k)
	{
		const float A = k * 60.f;
		const FVector Dir = FRotator(0, A, 0).RotateVector(FVector(1, 0, 0));
		const FVector N = FVector::CrossProduct(Dir, FVector::UpVector);
		const FVector P0 = -Dir * 35.f, P1 = Dir * 35.f, P2 = Dir * 35.f + FVector(0, 0, 60), P3 = -Dir * 35.f + FVector(0, 0, 60);
		FLMMeshVert V[4];
		const FVector Ps[4] = { P0, P1, P2, P3 };
		const FVector2D U[4] = { FVector2D(0.0, 0.48), FVector2D(0.5, 0.48), FVector2D(0.5, 0.02), FVector2D(0.0, 0.02) };
		for (int32 i = 0; i < 4; ++i) { V[i].P = Ps[i]; V[i].N = FVector::UpVector; V[i].T = Dir; V[i].UV = U[i]; V[i].C = FColor(i >= 2 ? 255 : 0, 0, 0); }
		B.AddTri(0, V[0], V[1], V[2], N);
		B.AddTri(0, V[0], V[2], V[3], N);
	}
	return B.BuildStaticMesh(this, { LMA::Master("Fern") });
}

void ALMWorld::Undergrowth()
{
	// NightFall3D's forest-floor patches (ferns, a mossy log, stones, litter) along the walked areas
	UHierarchicalInstancedStaticMeshComponent* Floor = NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
	Floor->SetStaticMesh(LMA::Mesh("forest_floor"));
	Floor->SetupAttachment(Root);
	Floor->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Floor->SetCullDistances(0, 5000);
	Floor->SetCastShadow(Quality >= 2);
	Floor->RegisterComponent();
	UHierarchicalInstancedStaticMeshComponent* Grass = NewObject<UHierarchicalInstancedStaticMeshComponent>(this);
	Grass->SetStaticMesh(GrassMesh());
	Grass->SetupAttachment(Root);
	Grass->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Grass->SetCullDistances(0, 3500);
	Grass->SetCastShadow(false);
	Grass->RegisterComponent();
	FRandomStream R(WorldSeed + 5);
	for (float Y = -480.f; Y < 260.f; Y += 32.f)
		for (float X = -140.f; X < 140.f; X += 32.f)
		{
			for (int32 i = 0; i < 2; ++i)
			{
				const float x = X + R.FRand() * 32.f, y = Y + R.FRand() * 32.f;
				if (Clear(x, y)) continue;
				Floor->AddInstance(FTransform(FRotator(0, R.FRandRange(0, 360), 0), GroundAt(x, y, -0.05f), FVector(R.FRandRange(0.8f, 1.2f))), true);
			}
			for (int32 i = 0; i < (Quality >= 1 ? 90 : 40); ++i)
			{
				const float x = X + R.FRand() * 32.f, y = Y + R.FRand() * 32.f;
				if (FMath::Abs(x - LM::RoadX(y)) < 5.4f) continue;
				const FVector2D V(x, y);
				if (HouseRect.ExpandBy(0.5f).IsInside(V) || LotRect.IsInside(V) || TunnelRect.IsInside(V)) continue;
				Grass->AddInstance(FTransform(FRotator(0, R.FRandRange(0, 360), 0), GroundAt(x, y), FVector(R.FRandRange(0.7f, 1.5f))), true);
			}
		}
	// fallen logs and stones you walk round
	for (int32 i = 0; i < 45; ++i)
	{
		const float x = R.FRandRange(-130.f, 130.f), y = R.FRandRange(-470.f, 200.f);
		if (Clear(x, y)) continue;
		FLMMeshBuilder B(1);
		B.Tile[0] = 2.f;
		const float Len = R.FRandRange(300.f, 600.f), Yaw = R.FRandRange(0.f, 360.f);
		const FVector At = GroundAt(x, y, 0.25f);
		B.AddCylinder(0, FTransform(FRotator(-90, Yaw, 0), At - FRotator(0, Yaw, 0).RotateVector(FVector(Len * 0.5f, 0, 0))), 32.f, 25.f, Len, 8);
		FinishBatch(B, { LMA::Surface("Bark") }, true, 90.f);
		Collider(At, FVector(Len, 60, 60), FRotator(0, Yaw, 0), "wood", true);
	}
}

void ALMWorld::Bounds()
{
	const FVector Ctr((X0 + X1) * 50.f, (Y0 + Y1) * 50.f, 2000.f);
	Collider(M3(X0 + 6, (Y0 + Y1) * 0.5f, 20), M3(1, Y1 - Y0, 60), FRotator::ZeroRotator, "grass");
	Collider(M3(X1 - 6, (Y0 + Y1) * 0.5f, 20), M3(1, Y1 - Y0, 60), FRotator::ZeroRotator, "grass");
	Collider(M3(0, Y0 + 6, 20), M3(X1 - X0, 1, 60), FRotator::ZeroRotator, "grass");
	Collider(M3(0, Y1 - 6, 20), M3(X1 - X0, 1, 60), FRotator::ZeroRotator, "grass");
	(void)Ctr;
}

// ===================================================================== navigation graph
int32 ALMWorld::AddNode(const FVector& P, FName Door)
{
	FLMNavNode N;
	N.P = P;
	N.Door = Door;
	return Nodes.Add(N);
}

void ALMWorld::Link(int32 A, int32 B)
{
	if (A == B || !Nodes.IsValidIndex(A) || !Nodes.IsValidIndex(B)) return;
	Nodes[A].Links.AddUnique(B);
	Nodes[B].Links.AddUnique(A);
}

bool ALMWorld::SegClear(const FVector& A, const FVector& B) const
{
	const int32 N = int32(FVector::Dist(A, B) / 100.f) + 1;
	for (int32 i = 0; i <= N; ++i)
	{
		const FVector P = FMath::Lerp(A, B, float(i) / N);
		const FVector2D V(P.X / 100.f, P.Y / 100.f);
		if (P.Z > -100.f)
		{
			for (const FBox2D& S : Solids) if (S.IsInside(V)) return false;
			if (TreeNear(V, 0.75f)) return false;
			if (InHole(V.X, V.Y) && P.Z > -50.f) return false;
		}
	}
	return true;
}

void ALMWorld::Tie(int32 Id, int32 N)
{
	const FVector P = Nodes[Id].P;
	TArray<TPair<float, int32>> Best;
	for (int32 o = 0; o < Nodes.Num(); ++o)
	{
		if (o == Id || Nodes[o].P.Z < -200.f) continue;
		const float D = FVector::Dist(P, Nodes[o].P);
		if (D < 3000.f && D > 50.f) Best.Add(TPair<float, int32>(D, o));
	}
	Best.Sort([](const TPair<float, int32>& A, const TPair<float, int32>& B) { return A.Key < B.Key; });
	int32 Made = 0;
	for (const auto& B : Best)
	{
		if (Made >= N) break;
		if (SegClear(P + FVector(0, 0, 50), Nodes[B.Value].P + FVector(0, 0, 50)) || B.Key < 600.f) { Link(Id, B.Value); ++Made; }
	}
	if (Made == 0 && Best.Num() > 0) Link(Id, Best[0].Value);
}

void ALMWorld::Graph()
{
	Nodes.Reset();
	const float S = 14.f;
	TMap<FIntPoint, int32> Grid;
	for (float Gx = -140.f; Gx <= 140.f; Gx += S)
		for (float Gy = -470.f; Gy <= 260.f; Gy += S)
		{
			const FVector2D V(Gx, Gy);
			bool Bad = InHole(Gx, Gy) || TreeNear(V, 1.2f);
			for (const FBox2D& Sb : Solids) if (Sb.ExpandBy(1.f).IsInside(V)) Bad = true;
			if (!Bad) Grid.Add(FIntPoint(int32(Gx), int32(Gy)), AddNode(GroundAt(Gx, Gy)));
		}
	for (const auto& KV : Grid)
		for (const FIntPoint D : { FIntPoint(int32(S), 0), FIntPoint(0, int32(S)), FIntPoint(int32(S), int32(S)), FIntPoint(int32(S), -int32(S)) })
			if (const int32* O = Grid.Find(KV.Key + D))
				if (SegClear(Nodes[KV.Value].P, Nodes[*O].P)) Link(KV.Value, *O);
	// both road shoulders
	int32 Prev[2] = { -1, -1 };
	for (float Y = 260.f; Y >= -480.f; Y -= 12.f)
	{
		int32 Ids[2];
		for (int32 s = 0; s < 2; ++s) Ids[s] = AddNode(GroundAt(LM::RoadX(Y) + (s ? 5.f : -5.f), Y));
		Link(Ids[0], Ids[1]);
		if (Prev[0] >= 0) { Link(Prev[0], Ids[0]); Link(Prev[1], Ids[1]); }
		Prev[0] = Ids[0]; Prev[1] = Ids[1];
	}
	// the house
	const float Fy = 0.45f;
	TMap<FName, int32> Hp;
	const TPair<FName, FVector> HouseN[] = {
		{ "porch", M3(32, -21, 0.3f) }, { "front", M3(33, -22.5f, Fy) }, { "living", M3(38, -22.5f, Fy) }, { "kitchen", M3(38, -16.5f, Fy) },
		{ "hall_s", M3(43, -23, Fy) }, { "hall_m", M3(43, -19.5f, Fy) }, { "hall_n", M3(43, -16, Fy) },
		{ "bed1", M3(47, -23.5f, Fy) }, { "bath", M3(46.5f, -19.5f, Fy) }, { "bed2", M3(47, -16, Fy) }, { "back", M3(38, -12.8f, Fy) } };
	for (const auto& E : HouseN) Hp.Add(E.Key, AddNode(E.Value));
	Nodes[Hp["front"]].Door = "h_front";
	Nodes[Hp["back"]].Door = "h_back";
	auto L = [&](FName A, FName B, FName Door) { Link(Hp[A], Hp[B]); if (Door != NAME_None) Nodes[Hp[B]].Door = Door; };
	L("porch", "front", NAME_None); L("front", "living", NAME_None); L("living", "kitchen", NAME_None); L("living", "hall_s", NAME_None);
	L("kitchen", "hall_n", NAME_None); L("hall_s", "hall_m", NAME_None); L("hall_m", "hall_n", NAME_None);
	L("hall_s", "bed1", "h_bed1"); L("hall_m", "bath", "h_bath"); L("hall_n", "bed2", "h_bed2"); L("kitchen", "back", NAME_None);
	// the gas station
	const int32 SFront = AddNode(M3(-25.5f, -140, 0.15f)), SShop = AddNode(M3(-32, -140, 0.15f), "s_front"),
		SOffice = AddNode(M3(-38.5f, -137.5f, 0.15f), "s_office"), SWsDoor = AddNode(M3(-33.5f, -144, 0.15f)), SWs = AddNode(M3(-36, -150, 0.15f), "s_workshop");
	Link(SFront, SShop); Link(SShop, SOffice); Link(SShop, SWsDoor); Link(SWsDoor, SWs);
	// the tunnel
	const float Ty = LM::TunnelZ;
	const int32 ATop = AddNode(M3(40, -223, 0)), ABot = AddNode(M3(40, -242, Ty)), C1 = AddNode(M3(40, -257, Ty)), C2 = AddNode(M3(40, -271, Ty)),
		C3 = AddNode(M3(40, -288, Ty)), BBot = AddNode(M3(40, -298, Ty)), BTop = AddNode(M3(40, -317, 0)),
		TSt = AddNode(M3(45.5f, -257, Ty), "t_storage"), TMt = AddNode(M3(34, -271, Ty), "t_maint"), TCt = AddNode(M3(46.5f, -288, Ty), "t_control");
	Link(ATop, ABot); Link(ABot, C1); Link(C1, C2); Link(C2, C3); Link(C3, BBot); Link(BBot, BTop); Link(C1, TSt); Link(C2, TMt); Link(C3, TCt);
	// the camp
	const int32 Camp = AddNode(GroundAt(-60, -61));
	for (int32 Id : { Hp["porch"], Hp["back"], SFront, ATop, BTop, Camp }) Tie(Id, 3);
}

void ALMWorld::RefreshNavDoors()
{
	for (FLMNavNode& N : Nodes)
	{
		N.bOff = false;
		if (N.Door != NAME_None)
			if (TObjectPtr<ALMDoor>* D = Doors.Find(N.Door))
				N.bOff = *D && (*D)->bLocked;
	}
}

int32 ALMWorld::NearestNode(const FVector& P) const
{
	int32 Best = -1;
	float Bd = TNumericLimits<float>::Max();
	for (int32 i = 0; i < Nodes.Num(); ++i)
	{
		if (Nodes[i].bOff || Nodes[i].Links.Num() == 0) continue;
		const float D = FVector::DistSquared(P, Nodes[i].P);
		if (D < Bd) { Bd = D; Best = i; }
	}
	return Best;
}

TArray<FVector> ALMWorld::Path(const FVector& From, const FVector& To) const
{
	TArray<FVector> Out;
	const int32 A = NearestNode(From), B = NearestNode(To);
	if (A < 0 || B < 0) { Out.Add(To); return Out; }
	// A*
	TArray<float> G; G.Init(TNumericLimits<float>::Max(), Nodes.Num());
	TArray<int32> Came; Came.Init(-1, Nodes.Num());
	TArray<bool> Closed; Closed.Init(false, Nodes.Num());
	TArray<TPair<float, int32>> Open;
	G[A] = 0.f;
	Open.HeapPush(TPair<float, int32>(FVector::Dist(Nodes[A].P, Nodes[B].P), A), [](const TPair<float, int32>& X, const TPair<float, int32>& Y) { return X.Key < Y.Key; });
	while (Open.Num() > 0)
	{
		TPair<float, int32> Cur;
		Open.HeapPop(Cur, [](const TPair<float, int32>& X, const TPair<float, int32>& Y) { return X.Key < Y.Key; });
		const int32 C = Cur.Value;
		if (C == B) break;
		if (Closed[C]) continue;
		Closed[C] = true;
		for (int32 Nb : Nodes[C].Links)
		{
			if (Nodes[Nb].bOff || Closed[Nb]) continue;
			const float Ng = G[C] + FVector::Dist(Nodes[C].P, Nodes[Nb].P);
			if (Ng < G[Nb])
			{
				G[Nb] = Ng;
				Came[Nb] = C;
				Open.HeapPush(TPair<float, int32>(Ng + FVector::Dist(Nodes[Nb].P, Nodes[B].P), Nb), [](const TPair<float, int32>& X, const TPair<float, int32>& Y) { return X.Key < Y.Key; });
			}
		}
	}
	if (A != B && Came[B] < 0) { Out.Add(To); return Out; }
	for (int32 C = B; C >= 0; C = Came[C]) { Out.Insert(Nodes[C].P, 0); if (C == A) break; }
	Out.Add(To);
	return Out;
}

// ===================================================================== per frame
void ALMWorld::Tick(float Dt)
{
	Super::Tick(Dt);
	const float T = GetWorld() ? GetWorld()->GetTimeSeconds() : 0.f;
	for (FLMFlicker& F : Flickers)
	{
		ULightComponent* L = F.Light.Get();
		if (!L) continue;
		const float N = FMath::Sin(T * F.Speed + F.Phase) * 0.5f + FMath::Sin(T * F.Speed * 2.7f + F.Phase * 3.1f) * 0.35f + FMath::Sin(T * F.Speed * 7.3f) * 0.15f;
		const float On = N > -0.35f ? 1.f : 0.f;
		if (F.Base > 0.f) L->SetIntensity(F.Base * On * (0.75f + 0.25f * N));
		if (UMaterialInstanceDynamic* G = F.Glow.Get()) G->SetScalarParameterValue("Strength", 12.f * On * (F.Base > 0.f ? 1.f : 0.f));
	}
	if (!FMath::IsNearlyEqual(BarrierOpen, BarrierTarget))
	{
		BarrierOpen = FMath::FInterpConstantTo(BarrierOpen, BarrierTarget, Dt, 0.2f);
		if (BarrierGate) BarrierGate->SetRelativeLocation(FVector(BarrierOpen * 1060.f, 0, 0));
	}
	if (Bolt > 0.f)
	{
		Bolt = FMath::Max(Bolt - Dt * 2.6f, 0.f);
		const float K = Bolt * (0.6f + 0.4f * FMath::Abs(FMath::Sin(Bolt * 18.f)));
		if (Moon) Moon->SetIntensity(MoonBase * (1.f + K * 25.f));
		if (SkyLight) SkyLight->SetIntensity(SkyBase * (1.f + K * 4.f));
		if (SkyMat) SkyMat->SetScalarParameterValue("Flash", K);
	}
	if (SkyDome)
		if (APlayerCameraManager* Cam = GetWorld()->GetFirstPlayerController() ? GetWorld()->GetFirstPlayerController()->PlayerCameraManager : nullptr)
			SkyDome->SetWorldLocation(Cam->GetCameraLocation());
}

void ALMWorld::KillHouseLights()
{
	for (UPointLightComponent* L : HouseLights)
		if (L)
		{
			for (FLMFlicker& F : Flickers) if (F.Light.Get() == L) F.Base = 0.f;
			L->SetIntensity(0.f);
		}
}
