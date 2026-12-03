#include "LMCreature.h"
#include "LMGameMode.h"
#include "LMGameState.h"
#include "LMPlayerState.h"
#include "LMCharacter.h"
#include "LMWorld.h"
#include "LMDoor.h"
#include "LMCar.h"
#include "LMAssets.h"
#include "LMAnimInstance.h"
#include "Components/CapsuleComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/AudioComponent.h"
#include "GameFramework/CharacterMovementComponent.h"
#include "GameFramework/PlayerController.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Engine/SkeletalMesh.h"
#include "Net/UnrealNetwork.h"
#include "Engine/World.h"

namespace { constexpr float MM = 100.f; }   // metres -> cm

ALMCreature::ALMCreature()
{
	PrimaryActorTick.bCanEverTick = true;
	bReplicates = true;
	bAlwaysRelevant = true;
	SetNetUpdateFrequency(20.f);
	GetCapsuleComponent()->InitCapsuleSize(35.f, 135.f);
	// it walks through the trees and the fences as if they were not there
	GetCapsuleComponent()->SetCollisionResponseToChannel(ECC_GameTraceChannel1, ECR_Ignore);
	GetCapsuleComponent()->SetCollisionResponseToChannel(ECC_Pawn, ECR_Overlap);
	UCharacterMovementComponent* CM = GetCharacterMovement();
	CM->bRunPhysicsWithNoController = true;
	CM->bOrientRotationToMovement = true;
	CM->RotationRate = FRotator(0, 300, 0);
	CM->MaxWalkSpeed = 400.f;
	CM->MaxAcceleration = 1400.f;
	CM->BrakingDecelerationWalking = 1600.f;
	CM->MaxStepHeight = 60.f;
	bUseControllerRotationYaw = false;
	AutoPossessAI = EAutoPossessAI::Disabled;
	USkeletalMeshComponent* B = GetMesh();
	B->SetRelativeLocation(FVector(0, 0, -135.f));
	B->SetRelativeRotation(FRotator(0, LMA::CharYaw, 0));
	B->SetRelativeScale3D(FVector(1.12f, 1.12f, 1.27f));
	B->SetAnimInstanceClass(ULMAnimInstance::StaticClass());
	B->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	B->VisibilityBasedAnimTickOption = EVisibilityBasedAnimTickOption::AlwaysTickPose;
}

void ALMCreature::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const
{
	Super::GetLifetimeReplicatedProps(Out);
	DOREPLIFETIME(ALMCreature, State);
	DOREPLIFETIME(ALMCreature, bShown);
	DOREPLIFETIME(ALMCreature, bShowAll);
	DOREPLIFETIME(ALMCreature, ShownTo);
	DOREPLIFETIME(ALMCreature, Anim);
	DOREPLIFETIME(ALMCreature, AnimRate);
	DOREPLIFETIME(ALMCreature, Tilt);
	DOREPLIFETIME(ALMCreature, Holding);
}

void ALMCreature::BeginPlay()
{
	Super::BeginPlay();
	if (USkeletalMesh* SK = LMA::Character("survivor3"))
	{
		GetMesh()->SetSkeletalMesh(SK);
		GetMesh()->SetAnimInstanceClass(ULMAnimInstance::StaticClass());
	}
	SkinMat = UMaterialInstanceDynamic::Create(LMA::Master("Skin"), this);
	if (SkinMat)
	{
		SkinMat->SetVectorParameterValue("Tint", FLinearColor(0.62f, 0.6f, 0.56f));
		SkinMat->SetScalarParameterValue("Fade", 0.f);
		for (int32 i = 0; i < GetMesh()->GetNumMaterials(); ++i) GetMesh()->SetMaterial(i, SkinMat);
	}
	if (ULMAnimInstance* A = Cast<ULMAnimInstance>(GetMesh()->GetAnimInstance())) A->bCreature = true;
	BreathSnd = LMA::Loop(GetCapsuleComponent(), "breath", 0.f, 22.f);
	if (BreathSnd) { BreathSnd->SetRelativeLocation(FVector(0, 0, 110)); BreathSnd->SetPitchMultiplier(0.6f); BreathSnd->Play(); }
	GetMesh()->SetVisibility(false);
}

// ======================================================================= what every PC sees
bool ALMCreature::IsShownTo(const APlayerState* P) const
{
	if (!bShown && Fade < 0.02f) return false;
	if (bShowAll) return true;
	for (const TObjectPtr<APlayerState>& S : ShownTo) if (S == P) return true;
	return false;
}

FVector ALMCreature::HoldPoint() const
{
	return GetActorLocation() + GetActorForwardVector() * 70.f - FVector(0, 0, 80.f);
}

void ALMCreature::Tick(float Dt)
{
	Super::Tick(Dt);
	UpdateLook(Dt);
}

void ALMCreature::UpdateLook(float Dt)
{
	Fade = FMath::FInterpConstantTo(Fade, bShown ? 1.f : 0.f, Dt, bShown ? 2.2f : 0.9f);
	// the local survivor: may I see it?
	const APlayerController* PC = GetWorld()->GetFirstPlayerController();
	const APlayerState* Me = PC ? PC->PlayerState : nullptr;
	bool bVisible = Fade > 0.01f && (bShowAll || ShownTo.Contains(Me));
	if (Me && Cast<ALMPlayerState>(Me) && Cast<ALMPlayerState>(Me)->bConn == false) bVisible = false;
	GetMesh()->SetVisibility(bVisible);
	if (SkinMat) SkinMat->SetScalarParameterValue("Fade", Fade);
	if (ULMAnimInstance* A = Cast<ULMAnimInstance>(GetMesh()->GetAnimInstance()))
	{
		A->bCreature = true;
		A->Play(Anim, AnimRate, 0.3f);
		A->Tilt = Tilt;
		A->Agitated = (State == ELMCreatureState::Hunting || State == ELMCreatureState::Attacking || State == ELMCreatureState::Dragging || State == ELMCreatureState::Manifesting) ? 1.f : 0.f;
	}
	// its breath and steps: only for those it shows itself to
	const bool bHunt = State == ELMCreatureState::Hunting || State == ELMCreatureState::Attacking || State == ELMCreatureState::Dragging;
	if (BreathSnd) BreathSnd->SetVolumeMultiplier(FMath::Max(0.001f, bVisible ? Fade * (bHunt ? 1.f : 0.4f) : 0.f));
	const float V = GetVelocity().Size2D();
	if (bVisible && V > 40.f)
	{
		StepT += Dt * V / 180.f;
		if (StepT > 1.f)
		{
			StepT = 0.f;
			LMA::Play3D(this, bHunt ? FName("steps_beast") : FName("steps_killer"), GetActorLocation() - FVector(0, 0, 120), bHunt ? 1.f : 0.5f, FMath::FRandRange(0.75f, 0.9f), 35.f);
		}
	}
}

// ======================================================================= setup and cues
void ALMCreature::Init(ALMGameMode* InMode, int32 Seed, ELMDifficulty D)
{
	Mode = InMode;
	Rng.Initialize(Seed * 7 + 13);
	Diff = D;
	// a different temper every night
	const float R = Rng.FRand();
	Temper = R < 0.34f ? ELMTemper::Patient : (R < 0.67f ? ELMTemper::Aggressive : ELMTemper::Trickster);
	Cooldown = Temper == ELMTemper::Aggressive ? 18.f : 28.f;
	Place(FVector(0, 0, -5000));
	Enter(ELMCreatureState::Dormant);
}

void ALMCreature::Cue(FName Kind, const FVector& At)
{
	if (CuesDone.Contains(Kind)) return;
	CuesDone.Add(Kind);
	ALMWorld* W = M() ? M()->W() : nullptr;
	if (Kind == "hitch")
	{
		// standing by the roadside in the headlights, facing the road, then gone
		Place(At);
		LookToward(FVector(LM::RoadX(At.Y / MM) * MM, At.Y - 3000.f, At.Z));
		Enter(ELMCreatureState::Observing);
		ActT = 7.f;
		ShowEveryone();
	}
	else if (Kind == "breakdown")
	{
		FVector P = At;
		if (W) P.Z = W->HeightM(P.X / MM, P.Y / MM) * MM;
		Place(P);
		LookToward(P + FVector(0, 1000, 0));
		Enter(ELMCreatureState::Observing);
		ActT = 4.5f;
		ShowEveryone();
		Cooldown = 30.f;
	}
	else if (Kind == "knock_house") Sound("knock", At);
}

void ALMCreature::OnPhase(int32 P)
{
	Phase = P;
	if (P >= 5) Cooldown = FMath::Min(Cooldown, 6.f);
}

void ALMCreature::SawHide(ALMPlayerState* P, FName Hide)
{
	HideUses.FindOrAdd(Hide)++;
	if (Fade > 0.5f && IsShownTo(P) && CanSee(PosOf(P) + FVector(0, 0, 100), 30.f * MM)) HiddenSeen.Add(P, Hide);
}

void ALMCreature::Blinded(ALMPlayerState* P)
{
	if (!P) return;
	P->Blinds++;
	P->Stats.Torch += 1.f;
}

// ======================================================================= helpers
TArray<ALMPlayerState*> ALMCreature::Players() const
{
	TArray<ALMPlayerState*> Out;
	if (!M()) return Out;
	for (ALMPlayerState* P : M()->G()->Survivors()) if (P->Alive() && P->Hp != ELMHealth::Grabbed && P->Body()) Out.Add(P);
	return Out;
}

FVector ALMCreature::PosOf(const ALMPlayerState* P) const
{
	const ALMCharacter* B = P ? P->Body() : nullptr;
	return B ? B->GetActorLocation() - FVector(0, 0, 90) : FVector::ZeroVector;   // the feet
}

FRotator ALMCreature::ViewOf(const ALMPlayerState* P) const
{
	const ALMCharacter* B = P ? P->Body() : nullptr;
	return B ? B->GetBaseAimRotation() : FRotator::ZeroRotator;
}

float ALMCreature::Aggression() const
{
	static const float A[6] = { 0.f, 0.f, 0.25f, 0.5f, 0.7f, 0.95f };
	float K = A[FMath::Clamp(Phase, 0, 5)];
	if (Temper == ELMTemper::Aggressive) K += 0.1f;
	if (Temper == ELMTemper::Patient) K -= 0.05f;
	if (Diff == ELMDifficulty::Hard) K += 0.1f;
	return FMath::Clamp(K, 0.f, 1.f);
}

void ALMCreature::Enter(ELMCreatureState S)
{
	State = S;
	StT = 0.f;
	PathPts.Reset();
	PathI = 0;
}

void ALMCreature::Place(const FVector& P)
{
	SetActorLocation(P + FVector(0, 0, 140.f), false, nullptr, ETeleportType::TeleportPhysics);
	GetCharacterMovement()->StopMovementImmediately();
	PathPts.Reset();
}

void ALMCreature::LookToward(const FVector& P)
{
	const FVector D = (P - GetActorLocation()) * FVector(1, 1, 0);
	if (D.SizeSquared() > 1.f) SetActorRotation(D.Rotation());
}

void ALMCreature::Show(bool bOn, ALMPlayerState* Only)
{
	bShown = bOn;
	if (!bOn) return;
	ShownTo.Reset();
	bShowAll = Only == nullptr;
	if (Only) ShownTo.Add(Only);
	if (!bShowAll) return;
}

void ALMCreature::ShowEveryone()
{
	bShown = true;
	bShowAll = true;
	ShownTo.Reset();
}

bool ALMCreature::CanSee(const FVector& P, float MaxD) const
{
	const FVector E = Eye();
	if (FVector::Dist(E, P) > MaxD) return false;
	FHitResult Hit;
	FCollisionQueryParams Q;
	Q.AddIgnoredActor(this);
	for (ALMPlayerState* O : M() ? M()->G()->Survivors() : TArray<ALMPlayerState*>()) if (O->Body()) Q.AddIgnoredActor(O->Body());
	FCollisionObjectQueryParams Obj;
	Obj.AddObjectTypesToQuery(ECC_WorldStatic);
	Obj.AddObjectTypesToQuery(ECC_WorldDynamic);
	Obj.AddObjectTypesToQuery(ECC_GameTraceChannel1);   // the trees hide you from it
	return !GetWorld()->LineTraceSingleByObjectType(Hit, E, P, Obj, Q);
}

bool ALMCreature::SeenBy(const ALMPlayerState* P, float MinDot) const
{
	const ALMCharacter* B = P ? P->Body() : nullptr;
	if (!B || !IsShownTo(P)) return false;
	const FVector E = B->GetActorLocation() + FVector(0, 0, 70);
	const FVector To = GetActorLocation() + FVector(0, 0, 60) - E;
	if (To.Size() > 50.f * MM) return false;
	return FVector::DotProduct(ViewOf(P).Vector(), To.GetSafeNormal()) > MinDot;
}

bool ALMCreature::SeenByAny() const
{
	for (const ALMPlayerState* P : Players()) if (SeenBy(P)) return true;
	return false;
}

bool ALMCreature::TorchOnMe(ALMPlayerState** Who) const
{
	for (ALMPlayerState* P : Players())
	{
		if (!P->bLight || P->Battery <= 0.f) continue;
		const ALMCharacter* B = P->Body();
		const FVector E = B->GetActorLocation() + FVector(0, 0, 60);
		const FVector To = GetActorLocation() + FVector(0, 0, 70) - E;
		if (To.Size() < 18.f * MM && FVector::DotProduct(ViewOf(P).Vector(), To.GetSafeNormal()) > 0.93f)
		{
			if (Who) *Who = P;
			return true;
		}
	}
	return false;
}

float ALMCreature::MinPlayerDist(const FVector& P) const
{
	float Best = 1e9f;
	for (const ALMPlayerState* O : Players()) Best = FMath::Min(Best, FVector::Dist(PosOf(O), P));
	return Best;
}

void ALMCreature::Sound(FName S, const FVector& At, const ALMPlayerState* About, bool bOnlyWhoSees, const ALMPlayerState* Except)
{
	if (!M()) return;
	FLMEvent E;
	E.Kind = ELMEv::CSound;
	E.S = S.ToString();
	E.At = At;
	E.Who = About ? About->Nick() : FString();
	if (bOnlyWhoSees && !bShowAll)
		for (const TObjectPtr<APlayerState>& P : ShownTo) if (P) E.Audience.Add(P->GetPlayerName());
	if (Except)
		for (const ALMPlayerState* P : M()->G()->Survivors()) if (P != Except) E.Audience.AddUnique(P->Nick());
	M()->Ev(E);
}

// ======================================================================= moving
void ALMCreature::Go(const FVector& To)
{
	ALMWorld* W = M() ? M()->W() : nullptr;
	if (!W) return;
	const FVector Feet = GetActorLocation() - FVector(0, 0, 135);
	PathPts = W->Path(Feet, To);
	PathI = 0;
	// do not walk back to the node behind: start from the first one that leads on
	while (PathI + 1 < PathPts.Num())
	{
		const FVector A = PathPts[PathI], B = PathPts[PathI + 1];
		if (FVector::Dist2D(Feet, B) <= FVector::Dist2D(A, B) + 50.f) PathI++;
		else break;
	}
}

void ALMCreature::MoveDir(const FVector& Dir, float SpeedMs)
{
	GetCharacterMovement()->MaxWalkSpeed = SpeedMs * MM * SpeedK();
	AddMovementInput(Dir.GetSafeNormal2D(), 1.f);
}

bool ALMCreature::Follow(float Dt, float SpeedMs, FName A, float Rate)
{
	const FVector Feet = GetActorLocation() - FVector(0, 0, 135);
	while (PathI < PathPts.Num() && FVector::Dist2D(PathPts[PathI], Feet) < 80.f) PathI++;
	if (PathI >= PathPts.Num()) { PlayAnim("idle", 0.7f); return true; }
	MoveDir(PathPts[PathI] - Feet, SpeedMs);
	PlayAnim(A, Rate * SpeedK());
	DoorCheck();
	// stuck: it is not of this world — when nobody watches, it simply is further along
	StuckT += Dt;
	if (StuckT > 2.f)
	{
		if (FVector::Dist(GetActorLocation(), StuckAt) < 50.f && !SeenByAny()) Place(PathPts[PathI]);
		StuckAt = GetActorLocation();
		StuckT = 0.f;
	}
	if (GetActorLocation().Z < -3000.f && PathPts.IsValidIndex(PathI)) Place(PathPts[PathI]);
	return false;
}

void ALMCreature::DoorCheck()
{
	ALMWorld* W = M() ? M()->W() : nullptr;
	if (!W) return;
	for (const TPair<FName, TObjectPtr<ALMDoor>>& KV : W->Doors)
	{
		const ALMDoor* D = KV.Value;
		if (!D || M()->G()->DoorOpen(KV.Key) || M()->G()->DoorLocked(KV.Key)) continue;
		if (FVector::Dist(D->Center(), GetActorLocation() - FVector(0, 0, 35)) < 170.f)
		{
			M()->SetDoor(KV.Key, true, TEXT("#creature"));
			M()->Noise(D->Center(), 4.f);
		}
	}
}

// Somewhere out of sight of everyone, about Dist metres around Near (behind Of, if asked).
bool ALMCreature::AppearNear(const FVector& Near, float Dist, bool bBehind, const ALMPlayerState* Of)
{
	ALMWorld* W = M() ? M()->W() : nullptr;
	if (!W) return false;
	for (int32 i = 0; i < 16; ++i)
	{
		float A = Rng.FRand() * 2.f * PI;
		if (bBehind && Of)
		{
			const float Back = FMath::DegreesToRadians(ViewOf(Of).Yaw + 180.f);
			A = Back + Rng.FRandRange(-0.7f, 0.7f);
		}
		const FVector C = Near + FVector(FMath::Cos(A), FMath::Sin(A), 0) * Dist * MM * Rng.FRandRange(0.8f, 1.2f);
		const int32 Id = W->NearestNode(C);
		if (Id < 0 || !W->NodeLinked(Id)) continue;
		const FVector P = W->NodePos(Id);
		if (MinPlayerDist(P) < 12.f * MM) continue;
		bool bWatched = false;
		for (const ALMPlayerState* Pl : Players())
		{
			const FVector To = P - PosOf(Pl);
			if (FVector::DotProduct(ViewOf(Pl).Vector().GetSafeNormal2D(), To.GetSafeNormal2D()) > 0.4f && To.Size() < 45.f * MM) bWatched = true;
		}
		if (bWatched) continue;
		Place(P);
		return true;
	}
	return false;
}

void ALMCreature::Hunt(ALMPlayerState* P)
{
	Target = P;
	Enter(ELMCreatureState::Hunting);
	ShowEveryone();
	Sound("growl", GetActorLocation() + FVector(0, 0, 80));
	LitOn = 0.f;
	LostT = 0.f;
}

void ALMCreature::Retreat()
{
	Enter(ELMCreatureState::Retreating);
	Target = nullptr;
	Sound("shriek", GetActorLocation() + FVector(0, 0, 80));
	ALMWorld* W = M() ? M()->W() : nullptr;
	if (!W || W->NumNodes() == 0) return;
	FVector Away = GetActorLocation();
	float BestD = 0.f;
	for (int32 i = 0; i < 10; ++i)
	{
		const FVector C = W->NodePos(Rng.RandRange(0, W->NumNodes() - 1));
		const float D = MinPlayerDist(C);
		if (D > BestD && D < 120.f * MM) { BestD = D; Away = C; }
	}
	Go(Away);
}

void ALMCreature::Vanish()
{
	bShown = false;
	Enter(ELMCreatureState::Disappearing);
	Sound("click", GetActorLocation() + FVector(0, 0, 80), nullptr, true);
	float Cd = FMath::Lerp(55.f, 14.f, Aggression()) * Rng.FRandRange(0.8f, 1.3f);
	if (Temper == ELMTemper::Patient) Cd *= 1.15f;
	if (Diff == ELMDifficulty::Hard) Cd *= 0.7f;
	Cooldown = Cd;
}

// The scare director: a shape crossing the road in the headlights, gone before you are sure.
void ALMCreature::ShadowCross(const FVector& From, const FVector& To)
{
	if (State != ELMCreatureState::Dormant) return;
	Place(From);
	CrossTo = To;
	LookToward(To);
	ShowEveryone();
	Enter(ELMCreatureState::Retreating);
	PathPts = { From, To };
	PathI = 1;
}

// ======================================================================= the brain
void ALMCreature::Brain(float Dt)
{
	if (!M()) return;
	StT += Dt;
	Cooldown = FMath::Max(0.f, Cooldown - Dt);
	AttackCd = FMath::Max(0.f, AttackCd - Dt);
	PerceptT -= Dt;
	if (PerceptT <= 0.f) { PerceptT = 0.2f; Perceive(0.2f); }
	// flares drive it off
	for (const FLMFlare& F : M()->G()->Flares)
	{
		const bool bActive = State == ELMCreatureState::Hunting || State == ELMCreatureState::Attacking || State == ELMCreatureState::Stalking
			|| State == ELMCreatureState::Investigating || State == ELMCreatureState::Dragging || State == ELMCreatureState::Flanking || State == ELMCreatureState::Ambushing;
		if (bActive && FVector::Dist(F.At, GetActorLocation()) < 7.f * MM)
		{
			if (State == ELMCreatureState::Dragging && Target.IsValid()) M()->ReleasePlayer(Target.Get(), TEXT("flare"));
			Retreat();
			break;
		}
	}
	Tilt = State == ELMCreatureState::Observing ? 1.f : 0.f;
	switch (State)
	{
	case ELMCreatureState::Dormant: SDormant(Dt); break;
	case ELMCreatureState::Observing: SObserving(Dt); break;
	case ELMCreatureState::Stalking: SStalking(Dt); break;
	case ELMCreatureState::Investigating: SInvestigating(Dt); break;
	case ELMCreatureState::Hunting: SHunting(Dt); break;
	case ELMCreatureState::Attacking: SAttacking(Dt); break;
	case ELMCreatureState::Searching: SSearching(Dt); break;
	case ELMCreatureState::Retreating: SRetreating(Dt); break;
	case ELMCreatureState::Disappearing: SDisappearing(Dt); break;
	case ELMCreatureState::Circling: SCircling(Dt); break;
	case ELMCreatureState::Dragging: SDragging(Dt); break;
	case ELMCreatureState::Ambushing: SAmbushing(Dt); break;
	case ELMCreatureState::Flanking: SFlanking(Dt); break;
	case ELMCreatureState::Manifesting: SManifesting(Dt); break;
	}
	AmbientSounds(Dt);
	Holding = (State == ELMCreatureState::Dragging && Target.IsValid()) ? Target.Get() : nullptr;
}

void ALMCreature::Perceive(float Dt)
{
	if (State == ELMCreatureState::Dormant || State == ELMCreatureState::Disappearing || State == ELMCreatureState::Retreating
		|| State == ELMCreatureState::Manifesting || Phase < 2) return;
	ALMWorld* W = M()->W();
	const bool bRain = M()->G()->Night == ELMNight::Rain;
	const float Sense = (Diff == ELMDifficulty::Hard ? 1.2f : 1.f);
	ALMPlayerState* Best = nullptr;
	float BestA = 0.f;
	for (ALMPlayerState* P : Players())
	{
		if (P->Seat >= 0 || P->HideId != NAME_None) continue;
		const FVector Pos = PosOf(P);
		const float D = FVector::Dist(Pos, GetActorLocation() - FVector(0, 0, 135));
		const ALMCharacter* B = P->Body();
		const bool bCrouch = B && B->bIsCrouched;
		const float Spd = B ? B->GetVelocity().Size2D() / MM : 0.f;
		float Range = (P->bLight ? 42.f : (bCrouch ? 8.f : 14.f)) * Sense;
		if (Spd > 3.f) Range *= 1.25f;
		if (P->Hp == ELMHealth::Downed) Range *= 0.6f;
		if (bRain) Range *= 0.85f;
		if (W && W->Indoor(Pos) > 0.5f && W->Indoor(GetActorLocation()) < 0.5f) Range *= 0.5f;
		float& A = Aware.FindOrAdd(P);
		if (D > Range * MM) { A = FMath::Max(0.f, A - Dt * 0.3f); continue; }
		const FVector To = (Pos - GetActorLocation()) * FVector(1, 1, 0);
		const float Ang = FMath::RadiansToDegrees(FMath::Acos(FMath::Clamp(FVector::DotProduct(GetActorForwardVector(), To.GetSafeNormal()), -1.f, 1.f)));
		if (D > 3.f * MM && Ang > 75.f) continue;
		if (!CanSee(Pos + FVector(0, 0, (P->Hp == ELMHealth::Downed || bCrouch) ? 50.f : 130.f), (Range + 2.f) * MM)) continue;
		const float Rate = (P->bLight ? 1.6f : 0.9f) * (1.f - D / ((Range + 1.f) * MM)) + 0.25f + Aggression() * 0.6f;
		A = FMath::Min(1.5f, A + Rate * Dt * 2.f);
		if (A > BestA) { BestA = A; Best = P; }
	}
	if (Best && BestA >= 1.f && State != ELMCreatureState::Attacking && State != ELMCreatureState::Dragging && State != ELMCreatureState::Ambushing)
	{
		if (State == ELMCreatureState::Observing && Phase <= 2 && Rng.FRand() < 0.6f) return;   // early on it mostly just watches
		if ((State != ELMCreatureState::Hunting && State != ELMCreatureState::Flanking) || Target.Get() != Best) Hunt(Best);
		TargetPos = PosOf(Best);
		LostT = 0.f;
	}
	// hearing
	const bool bListens = State == ELMCreatureState::Stalking || State == ELMCreatureState::Observing || State == ELMCreatureState::Searching
		|| State == ELMCreatureState::Investigating || State == ELMCreatureState::Circling;
	if (!bListens) return;
	float Loud = -1.f;
	FVector At = FVector::ZeroVector;
	for (const TPair<FVector, float>& N : Noises)
	{
		const float Heard = N.Value * (1.f + Aggression() * 0.6f) * (bRain ? 0.75f : 1.f) * Sense - FVector::Dist(N.Key, GetActorLocation()) / MM;
		if (Heard > Loud && Heard > 0.f) { Loud = Heard; At = N.Key; }
	}
	if (Loud > 0.f && (State != ELMCreatureState::Investigating || FVector::Dist(At, TargetPos) > 6.f * MM) && (Cooldown <= 0.f || Loud > 10.f))
	{
		TargetPos = At;
		Enter(ELMCreatureState::Investigating);
		if (!bShown) AppearNear(At, 25.f);
	}
}

void ALMCreature::SDormant(float Dt)
{
	PlayAnim("idle");
	if (Phase >= 2 && Cooldown <= 0.f) Decide();
}

void ALMCreature::SObserving(float Dt)
{
	PlayAnim("idle", 0.6f);
	ActT -= Dt;
	ALMPlayerState* Near = nullptr;
	float Nd = 1e9f;
	for (ALMPlayerState* P : Players())
	{
		const float D = FVector::Dist(PosOf(P), GetActorLocation());
		if (D < Nd) { Nd = D; Near = P; }
	}
	if (Near) LookToward(PosOf(Near));
	// looked at directly: it is not there any more (only those who can see it count)
	for (ALMPlayerState* P : Players())
	{
		if (!IsShownTo(P)) continue;
		FVector E = PosOf(P) + FVector(0, 0, 160);
		if (P->Seat >= 0) if (ALMCar* C = M()->Car()) E = C->SeatEye(P->Seat);
		const FVector To = GetActorLocation() + FVector(0, 0, 45) - E;
		const float D = To.Size() / MM;
		if (D < 60.f && FVector::DotProduct(ViewOf(P).Vector(), To.GetSafeNormal()) > (D > 15.f ? 0.985f : 0.94f)) LookT += Dt;
		if (D < 9.f) LookT += Dt * 2.f;
	}
	if (LookT > 0.45f || ActT <= 0.f || (Nd < 6.f * MM && Phase >= 3))
	{
		LookT = 0.f;
		if (Nd < 6.f * MM && Phase >= 3 && AttackCd <= 0.f && Near) Hunt(Near);
		else Vanish();
	}
}

void ALMCreature::SStalking(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (!T || !T->Alive() || !T->Body()) { Vanish(); return; }
	const FVector Tp = PosOf(T);
	// shown to one of them only: it may go for one who cannot see it at all
	if (!bShowAll && StT > 6.f && Rng.FRand() < Dt * 0.08f)
	{
		ALMPlayerState* Blind = nullptr;
		float Bd = 1e9f;
		for (ALMPlayerState* O : Players())
		{
			if (O == T || IsShownTo(O) || O->Seat >= 0 || O->HideId != NAME_None) continue;
			const float D = FVector::Dist(PosOf(O), GetActorLocation());
			if (D < Bd && D < 45.f * MM) { Bd = D; Blind = O; }
		}
		if (Blind && Phase >= 3)
		{
			// gone for the one who saw it; it walks, unseen and unheard, up to the other
			bShown = false;
			Target = Blind;
			Enter(ELMCreatureState::Manifesting);
			WindupT = -1.f;
			return;
		}
	}
	// keep 18-28 m behind the target, out of the beam
	if (PathPts.Num() == 0 || (StT > 4.f && FMath::Fmod(StT, 4.f) < Dt)) Go(Tp - ViewOf(T).Vector().GetSafeNormal2D() * 22.f * MM);
	Follow(Dt, 2.f + Aggression(), "walk", 0.9f);
	if (FVector::Dist(GetActorLocation(), Tp) < 9.f * MM && Aggression() >= 0.5f && AttackCd <= 0.f && T->HideId == NAME_None) Hunt(T);
	else if (StT > Rng.FRandRange(18.f, 30.f))
	{
		if (Aggression() >= 0.5f && Rng.FRand() < 0.5f) Hunt(T);
		else Vanish();
	}
}

// Invisible to its victim, it closes in; at arm's length it appears to everyone and strikes.
void ALMCreature::SManifesting(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (!T || !T->Alive() || T->Seat >= 0 || T->HideId != NAME_None) { Vanish(); return; }
	const FVector Tp = PosOf(T);
	const float D = FVector::Dist2D(Tp, GetActorLocation());
	if (WindupT < 0.f)
	{
		if (D > 2.4f * MM)
		{
			if (PathPts.Num() == 0 || FMath::Fmod(StT, 1.f) < Dt) Go(Tp);
			if (D < 12.f * MM && CanSee(Tp + FVector(0, 0, 100), 14.f * MM)) MoveDir(Tp - GetActorLocation(), 3.2f);
			else Follow(Dt, 3.6f, "run", 1.f);
			PlayAnim("walk", 1.2f);
			if (StT > 25.f) Vanish();
			return;
		}
		// there: everyone sees it, at once, right behind them
		WindupT = 0.f;
		ShowEveryone();
		LookToward(Tp);
		PlayAnim("attack", 1.3f);
		Sound("scare", Tp + FVector(0, 0, 150), T);
		Sound("shriek", GetActorLocation() + FVector(0, 0, 80));
		return;
	}
	WindupT += Dt;
	LookToward(Tp);
	if (WindupT > 0.35f)
	{
		AttackCd = 0.f;
		Enter(ELMCreatureState::Attacking);
		StT = 0.5f;   // the strike lands now
	}
}

void ALMCreature::SInvestigating(float Dt)
{
	if (PathPts.Num() == 0 && StT < 0.3f) Go(TargetPos);
	const bool bArrived = Follow(Dt, 1.8f + Aggression() * 1.4f, Aggression() < 0.5f ? FName("walk") : FName("injured_walk"), 1.1f);
	if (bArrived || StT > 25.f)
	{
		Enter(ELMCreatureState::Searching);
		ActT = Rng.FRandRange(5.f, 9.f);
	}
}

void ALMCreature::SHunting(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (!T) { Vanish(); return; }
	if (!T->Alive() || T->Seat >= 0 || T->Hp == ELMHealth::Grabbed || !T->Body())
	{
		if (T->Seat >= 0 && M()->Car() && M()->Car()->Engine != ELMEngine::Running) { Enter(ELMCreatureState::Circling); return; }
		Enter(ELMCreatureState::Searching);
		ActT = 6.f;
		return;
	}
	if (T->HideId != NAME_None)
	{
		const FName* Seen = HiddenSeen.Find(T);
		if (Seen && *Seen == T->HideId)
			if (const FLMHide* H = M()->W()->Hides.Find(T->HideId))
			{
				TargetPos = H->Pos;
				Enter(ELMCreatureState::Searching);
				Go(TargetPos);
				ActT = 10.f;
				return;
			}
		Enter(ELMCreatureState::Searching);
		ActT = 8.f;
		return;
	}
	const FVector Tp = PosOf(T);
	const float D = FVector::Dist2D(Tp, GetActorLocation());
	const bool bSees = CanSee(Tp + FVector(0, 0, 100), 50.f * MM);
	if (bSees) { TargetPos = Tp; LostT = 0.f; }
	else
	{
		LostT += Dt;
		if (LostT > 3.5f) { Enter(ELMCreatureState::Searching); ActT = 10.f; return; }
	}
	// the torch in its face: it flinches; enough and it backs off — but it learns
	ALMPlayerState* Blinder = nullptr;
	const bool bLit = TorchOnMe(&Blinder);
	LitOn = bLit ? LitOn + Dt : FMath::Max(0.f, LitOn - Dt * 0.5f);
	const float Tolerance = 2.2f + 0.8f * FMath::Min(Blinder ? Blinder->Blinds : 0, 3) + (Diff == ELMDifficulty::Hard ? 0.6f : 0.f);
	if (LitOn > Tolerance)
	{
		Blinded(Blinder);
		Retreat();
		return;
	}
	// it hates the light: if they keep it in the beam from afar, it goes round
	if (bLit && D > 8.f * MM && Blinder && Blinder->Blinds >= 1 && Rng.FRand() < Dt * 0.8f)
	{
		Target = Blinder;
		Enter(ELMCreatureState::Flanking);
		const FVector Side = FVector::CrossProduct(ViewOf(Blinder).Vector().GetSafeNormal2D(), FVector::UpVector) * (Rng.FRand() < 0.5f ? 1.f : -1.f);
		Go(PosOf(Blinder) + Side * 10.f * MM - ViewOf(Blinder).Vector().GetSafeNormal2D() * 6.f * MM);
		return;
	}
	const float Spd = FMath::Lerp(4.3f, 5.4f, Aggression()) * (bLit ? 0.55f : 1.f);
	if (D < 1.6f * MM && AttackCd <= 0.f)
	{
		Enter(ELMCreatureState::Attacking);
		PlayAnim("attack", 1.2f);
		Sound("shriek", GetActorLocation() + FVector(0, 0, 80));
		return;
	}
	if (bSees && D < 30.f * MM)
	{
		MoveDir(Tp - GetActorLocation(), Spd);
		PlayAnim(Spd > 4.5f ? FName("sprint") : FName("run"), 1.f);
		DoorCheck();
	}
	else
	{
		if (PathPts.Num() == 0 || FMath::Fmod(StT, 1.f) < Dt) Go(TargetPos);
		Follow(Dt, Spd, "run", 1.f);
	}
}

void ALMCreature::SFlanking(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (!T || !T->Alive() || T->Seat >= 0) { Vanish(); return; }
	// out of the light, quick and low through the trees
	const bool bDone = Follow(Dt, 5.f, "sprint", 1.1f);
	if (bDone || StT > 7.f || FVector::Dist2D(PosOf(T), GetActorLocation()) < 5.f * MM) Hunt(T);
}

void ALMCreature::SAttacking(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (StT > 0.55f && StT - Dt <= 0.55f && T)
	{
		if (FVector::Dist2D(PosOf(T), GetActorLocation()) < 2.3f * MM && T->Seat < 0)
		{
			const ELMHealth Was = T->Hp;
			M()->HitPlayer(T);
			Sound("hit", PosOf(T) + FVector(0, 0, 100), T);
			AttackCd = (4.5f - Aggression() * 1.5f) * (Diff == ELMDifficulty::Hard ? 0.8f : 1.f);
			if (Was == ELMHealth::Injured && T->Hp == ELMHealth::Downed && M()->GrabPlayer(T))
			{
				Enter(ELMCreatureState::Dragging);
				Go(DragPoint());
				return;
			}
		}
	}
	if (StT > 1.1f)
	{
		if (T && T->Hp == ELMHealth::Downed && M()->GrabPlayer(T)) { Enter(ELMCreatureState::Dragging); Go(DragPoint()); return; }
		if (Aggression() < 0.6f || Rng.FRand() < 0.4f) Retreat();
		else if (T) Hunt(T);
		else Vanish();
	}
}

FVector ALMCreature::DragPoint() const
{
	ALMWorld* W = M()->W();
	FVector Best = GetActorLocation();
	float Bd = 0.f;
	FRandomStream R(Rng.GetCurrentSeed() + 3);
	for (int32 i = 0; i < 10; ++i)
	{
		const FVector C = GetActorLocation() + FVector(R.FRandRange(-40.f, 40.f), R.FRandRange(-40.f, 40.f), 0) * MM;
		const int32 Id = W->NearestNode(C);
		if (Id < 0) continue;
		const FVector P = W->NodePos(Id);
		const float D = MinPlayerDist(P);
		if (D > Bd) { Bd = D; Best = P; }
	}
	return Best;
}

void ALMCreature::SDragging(float Dt)
{
	ALMPlayerState* T = Target.Get();
	if (!T || T->Hp != ELMHealth::Grabbed) { Retreat(); return; }
	// light on it long enough sets the victim free
	if (TorchOnMe())
	{
		T->Rescue += Dt;
		if (T->Rescue > 1.6f) { M()->ReleasePlayer(T, TEXT("light")); Retreat(); return; }
	}
	// a teammate right next to it pulls them free
	for (ALMPlayerState* O : Players())
		if (O != T && FVector::Dist2D(PosOf(O), GetActorLocation()) < 2.2f * MM)
		{
			T->Rescue += Dt * 0.9f;
			if (T->Rescue > 1.6f) { M()->ReleasePlayer(T, TEXT("pulled")); Retreat(); return; }
		}
	Follow(Dt, 1.4f, "walk", 0.7f);
}

void ALMCreature::SSearching(float Dt)
{
	ActT -= Dt;
	ALMWorld* W = M()->W();
	// a hiding place it saw someone use
	for (auto It = HiddenSeen.CreateIterator(); It; ++It)
	{
		const FLMHide* H = W->Hides.Find(It.Value());
		if (!H) { It.RemoveCurrent(); continue; }
		if (FVector::Dist2D(H->Pos, GetActorLocation()) < 1.8f * MM)
		{
			const FName Hid = It.Value();
			It.RemoveCurrent();
			ALMPlayerState* Who = nullptr;
			for (ALMPlayerState* P : M()->G()->Survivors()) if (P->HideId == Hid) Who = P;
			if (Who)
			{
				Sound("rip", H->Pos + FVector(0, 0, 100), Who);
				M()->PullFromHide(Who);
				Target = Who;
				ShowEveryone();
				Enter(ELMCreatureState::Hunting);
				AttackCd = 1.5f;
			}
			return;
		}
		if (PathI >= PathPts.Num()) Go(H->Pos);
		break;
	}
	if (PathI >= PathPts.Num())
	{
		// follow the trail the last target left
		FVector Next = TargetPos + FVector(Rng.FRandRange(-8.f, 8.f), Rng.FRandRange(-8.f, 8.f), 0) * MM;
		if (const TArray<FVector>* Trail = M()->Crumbs.Find(Target))
			for (int32 i = 0; i + 1 < Trail->Num(); ++i)
				if (FVector::Dist2D((*Trail)[i], GetActorLocation()) < 4.f * MM) Next = (*Trail)[i + 1];
		// a quick look in a nearby hiding place — the favourite ones first
		if (Rng.FRand() < 0.3f)
		{
			FName BestH; int32 BestUses = -1;
			for (const TPair<FName, FLMHide>& KV : W->Hides)
				if (FVector::Dist2D(KV.Value.Pos, GetActorLocation()) < 12.f * MM)
				{
					const int32 U = HideUses.FindRef(KV.Key);
					if (U > BestUses) { BestUses = U; BestH = KV.Key; }
				}
			if (BestH != NAME_None)
			{
				Next = W->Hides[BestH].Pos;
				for (ALMPlayerState* P : M()->G()->Survivors())
					if (P->HideId == BestH && Rng.FRand() < 0.4f + 0.15f * BestUses) HiddenSeen.Add(P, BestH);
			}
		}
		Go(Next);
	}
	Follow(Dt, 1.6f + Aggression(), "walk", 0.9f);
	if (ActT <= 0.f) Vanish();
}

void ALMCreature::SRetreating(float Dt)
{
	const bool bDone = Follow(Dt, 5.f, "sprint", 1.f);
	if (bDone || StT > 6.f || (!SeenByAny() && StT > 2.f)) Vanish();
}

void ALMCreature::SDisappearing(float Dt)
{
	PlayAnim("idle", 0.5f);
	if (Fade < 0.02f && StT > 1.f)
	{
		Place(FVector(0, 0, -5000));
		Enter(ELMCreatureState::Dormant);
	}
}

void ALMCreature::SCircling(float Dt)
{
	// someone shut themselves in the car: it walks slowly round it and knocks on the glass
	ALMCar* Car = M()->Car();
	if (!Car) { Vanish(); return; }
	const FVector C = Car->GetActorLocation();
	if (StT < 0.1f)
	{
		CircleA = FMath::Atan2(GetActorLocation().Y - C.Y, GetActorLocation().X - C.X);
		if (FVector::Dist2D(GetActorLocation(), C) > 12.f * MM)
		{
			Place(C + FVector(FMath::Cos(CircleA), FMath::Sin(CircleA), 0) * 6.f * MM);
			ShowEveryone();
		}
	}
	CircleA += Dt * 0.18f;
	const FVector Goal = C + FVector(FMath::Cos(CircleA), FMath::Sin(CircleA), 0) * 4.2f * MM;
	const FVector To = (Goal - GetActorLocation()) * FVector(1, 1, 0);
	MoveDir(To, FMath::Min(1.2f, To.Size() / MM * 2.f));
	PlayAnim("injured_walk", 0.7f);
	KnockT -= Dt;
	if (KnockT <= 0.f) { KnockT = Rng.FRandRange(4.f, 7.f); Sound("knock_metal", C + FVector(0, 0, 120)); }
	bool bAnyoneIn = false;
	for (const ALMPlayerState* P : Players()) if (P->Seat >= 0) bAnyoneIn = true;
	if (!bAnyoneIn || StT > 24.f || Car->Engine == ELMEngine::Running) Vanish();
}

// Where will they have to go next? It waits there, unseen, and steps out when they arrive.
bool ALMCreature::PlanAmbush()
{
	ALMGameState* G = M()->G();
	ALMWorld* W = M()->W();
	FVector Goal;
	if (Phase == 3 && !G->bGenerator) Goal = W->GeneratorPos;
	else if (Phase == 4 && !G->bBarrier) Goal = W->LeverPos;
	else if (Phase >= 4 && M()->Car()) Goal = M()->Car()->HoodPos();
	else return false;
	if (MinPlayerDist(Goal) < 20.f * MM) return false;
	// a node near the goal that is not in the open
	for (int32 i = 0; i < 12; ++i)
	{
		const FVector C = Goal + FVector(Rng.FRandRange(-9.f, 9.f), Rng.FRandRange(-9.f, 9.f), 0) * MM;
		const int32 Id = W->NearestNode(C);
		if (Id < 0 || !W->NodeLinked(Id)) continue;
		const FVector P = W->NodePos(Id);
		if (FVector::Dist2D(P, Goal) < 3.f * MM || MinPlayerDist(P) < 20.f * MM) continue;
		Place(P);
		AmbushAt = Goal;
		bShown = false;
		LookToward(Goal);
		Enter(ELMCreatureState::Ambushing);
		return true;
	}
	return false;
}

void ALMCreature::SAmbushing(float Dt)
{
	PlayAnim("idle", 0.4f);
	LookToward(AmbushAt);
	for (ALMPlayerState* P : Players())
	{
		if (P->Seat >= 0 || P->HideId != NAME_None) continue;
		const FVector Pp = PosOf(P);
		const float D = FVector::Dist2D(Pp, GetActorLocation());
		const bool bBackTurned = FVector::DotProduct(ViewOf(P).Vector().GetSafeNormal2D(), (GetActorLocation() - Pp).GetSafeNormal2D()) < 0.f;
		if ((D < 7.f * MM && bBackTurned) || D < 4.f * MM)
		{
			Target = P;
			Enter(ELMCreatureState::Manifesting);
			WindupT = -1.f;
			return;
		}
	}
	if (StT > 45.f) Vanish();
}

// ======================================================================= what to do after a silence
void ALMCreature::Decide()
{
	TArray<ALMPlayerState*> Ps = Players();
	if (Ps.Num() == 0) return;
	ALMWorld* W = M()->W();
	// prefer whoever is alone (it tries to split them up); and whoever hurt it most
	ALMPlayerState* Lone = nullptr;
	float LoneScore = -1.f, LoneD = 0.f;
	for (ALMPlayerState* P : Ps)
	{
		float Nearest = 1e9f;
		for (ALMPlayerState* O : Ps) if (O != P) Nearest = FMath::Min(Nearest, FVector::Dist(PosOf(O), PosOf(P)));
		if (Ps.Num() == 1) Nearest = 50.f * MM;
		const float S = Nearest / MM + P->Blinds * 6.f;
		if (S > LoneScore) { LoneScore = S; Lone = P; LoneD = Nearest; }
	}
	const FVector Tp = PosOf(Lone);
	if (Lone->Seat >= 0 && M()->Car() && M()->Car()->Engine != ELMEngine::Running) { Target = Lone; Enter(ELMCreatureState::Circling); return; }
	const float Ag = Aggression();
	const float R = Rng.FRand();
	const float Trick = Temper == ELMTemper::Trickster ? 0.15f : 0.f;
	if (W->Indoor(Tp) > 0.5f && R < 0.3f + Trick) { KnockNear(Tp); Cooldown = Rng.FRandRange(12.f, 22.f); return; }
	if (Ps.Num() > 1 && LoneD < 10.f * MM && R < 0.3f + Trick) { Mimic(Tp); Cooldown = Rng.FRandRange(15.f, 28.f); return; }
	// lie in wait where they must go next
	const float AmbushK = Temper == ELMTemper::Patient ? 0.3f : 0.18f;
	if (Phase >= 3 && Rng.FRand() < AmbushK && PlanAmbush()) return;
	// it shows itself to one of them only (more often when there are several)
	ALMPlayerState* Only = nullptr;
	if (Ps.Num() > 1 && Rng.FRand() < (Temper == ELMTemper::Trickster ? 0.7f : 0.4f)) Only = Lone;
	if (R < 0.55f - Ag * 0.35f)
	{
		// watch from between the trees, in front of them, far
		const FVector Look = ViewOf(Lone).Vector().GetSafeNormal2D();
		const FVector Spot = Tp + Look * Rng.FRandRange(22.f, 38.f) * MM + FVector::CrossProduct(Look, FVector::UpVector) * Rng.FRandRange(-10.f, 10.f) * MM;
		const int32 Id = W->NearestNode(Spot);
		if (Id >= 0 && FVector::Dist(W->NodePos(Id), Tp) > 14.f * MM)
		{
			Place(W->NodePos(Id));
			LookToward(Tp);
			Target = Lone;
			Enter(ELMCreatureState::Observing);
			ActT = Rng.FRandRange(6.f, 14.f);
			Show(true, Only);
			return;
		}
	}
	Target = Lone;
	AppearNear(Tp, FMath::Lerp(34.f, 22.f, Ag));
	Show(true, Only);
	if (Ag >= 0.5f && Rng.FRand() < Ag * 0.6f) { Enter(ELMCreatureState::Investigating); TargetPos = Tp; }
	else Enter(ELMCreatureState::Stalking);
}

void ALMCreature::KnockNear(const FVector& P)
{
	ALMWorld* W = M()->W();
	const ALMDoor* Best = nullptr;
	float Bd = 1e9f;
	for (const TPair<FName, TObjectPtr<ALMDoor>>& KV : W->Doors)
	{
		if (!KV.Value || M()->G()->DoorOpen(KV.Key)) continue;
		const float D = FVector::Dist(KV.Value->Center(), P);
		if (D < Bd) { Bd = D; Best = KV.Value; }
	}
	if (!Best || Bd > 25.f * MM) { Sound("knock", P + FVector(Rng.FRandRange(-300.f, 300.f), Rng.FRandRange(-300.f, 300.f), 100.f)); return; }
	Sound(Best->bMetal ? FName("knock_metal") : FName("knock"), Best->Center());
}

// A friend's voice from the dark — heard by everyone except the friend it imitates.
void ALMCreature::Mimic(const FVector& Near)
{
	TArray<ALMPlayerState*> Ps = Players();
	if (Ps.Num() < 2) { Sound("whisper", Near + FVector(Rng.FRandRange(-2000.f, 2000.f), Rng.FRandRange(-2000.f, 2000.f), 150.f)); return; }
	ALMPlayerState* Who = Ps[Rng.RandRange(0, Ps.Num() - 1)];
	const FVector Dir = FVector(Rng.FRandRange(-1.f, 1.f), Rng.FRandRange(-1.f, 1.f), 0).GetSafeNormal();
	FVector At = Near + Dir * Rng.FRandRange(18.f, 28.f) * MM;
	if (ALMWorld* W = M()->W()) At.Z = W->HeightM(At.X / MM, At.Y / MM) * MM + 150.f;
	Sound("mimic", At, Who, false, Who);
	M()->Noise(At, 0.1f);
}

void ALMCreature::AmbientSounds(float Dt)
{
	if (Phase < 2) return;
	SoundT -= Dt;
	if (SoundT > 0.f) return;
	SoundT = Rng.FRandRange(25.f, 50.f) * (Diff == ELMDifficulty::Hard ? 0.8f : 1.f);
	TArray<ALMPlayerState*> Ps = Players();
	if (Ps.Num() == 0) return;
	ALMPlayerState* P = Ps[Rng.RandRange(0, Ps.Num() - 1)];
	const float A = Rng.FRand() * 2.f * PI;
	FVector At = PosOf(P) + FVector(FMath::Cos(A), FMath::Sin(A), 0) * Rng.FRandRange(15.f, 35.f) * MM;
	if (ALMWorld* W = M()->W()) At.Z = W->HeightM(At.X / MM, At.Y / MM) * MM + 150.f;
	const float R = Rng.FRand();
	FName Kind = "whisper";
	if (R < 0.2f) Kind = "click";
	else if (R < 0.45f) Kind = "creak";
	else if (R < 0.6f) Kind = "distant";
	else if (R < 0.72f && State == ELMCreatureState::Dormant && Phase >= 3) { Mimic(PosOf(P)); return; }
	// some of these only one of them hears
	if (Ps.Num() > 1 && Rng.FRand() < 0.35f)
	{
		FLMEvent E;
		E.Kind = ELMEv::CSound; E.S = Kind.ToString(); E.At = At; E.Audience.Add(P->Nick());
		M()->Ev(E);
		return;
	}
	Sound(Kind, At);
}
