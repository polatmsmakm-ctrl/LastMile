#include "LMCharacter.h"
#include "LMPlayerState.h"
#include "LMGameState.h"
#include "LMGameMode.h"
#include "LMWorld.h"
#include "LMDoor.h"
#include "LMItem.h"
#include "LMCar.h"
#include "LMCreature.h"
#include "LMAssets.h"
#include "LMMeshBuilder.h"
#include "LMAnimInstance.h"
#include "LMGameInstance.h"
#include "Camera/CameraComponent.h"
#include "Components/CapsuleComponent.h"
#include "Components/SpotLightComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/AudioComponent.h"
#include "GameFramework/CharacterMovementComponent.h"
#include "GameFramework/PlayerController.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "EngineUtils.h"

namespace
{
	constexpr float EYE = 162.f, EYE_CROUCH = 105.f, EYE_DOWN = 42.f;
	constexpr float WALK = 175.f, RUN = 330.f, SPRINT = 520.f, CROUCH = 105.f, CRAWL = 55.f;
	constexpr float STAMINA = 9.f;
}

ALMCharacter::ALMCharacter()
{
	PrimaryActorTick.bCanEverTick = true;
	SetNetUpdateFrequency(30.f);
	GetCapsuleComponent()->InitCapsuleSize(32.f, 90.f);
	bUseControllerRotationYaw = true;
	UCharacterMovementComponent* M = GetCharacterMovement();
	M->MaxWalkSpeed = RUN;
	M->MaxWalkSpeedCrouched = CROUCH;
	M->GetNavAgentPropertiesRef().bCanCrouch = true;
	M->CrouchedHalfHeight = 58.f;
	M->JumpZVelocity = 400.f;
	M->GravityScale = 1.5f;
	M->BrakingDecelerationWalking = 1100.f;
	M->MaxAcceleration = 900.f;
	M->GroundFriction = 9.f;
	M->AirControl = 0.15f;
	M->MaxStepHeight = 45.f;
	M->SetWalkableFloorAngle(50.f);
	M->bCanWalkOffLedgesWhenCrouching = true;

	Camera = CreateDefaultSubobject<UCameraComponent>(TEXT("Camera"));
	Camera->SetupAttachment(GetCapsuleComponent());
	Camera->SetRelativeLocation(FVector(0, 0, EYE - 90.f));
	Camera->bUsePawnControlRotation = true;
	Camera->SetFieldOfView(80.f);

	TorchPivot = CreateDefaultSubobject<USceneComponent>(TEXT("TorchPivot"));
	TorchPivot->SetupAttachment(Camera);
	TorchPivot->SetRelativeLocation(FVector(10, -18, -16));
	Torch = CreateDefaultSubobject<USpotLightComponent>(TEXT("Torch"));
	Torch->SetupAttachment(TorchPivot);
	Torch->SetIntensityUnits(ELightUnits::Lumens);
	Torch->SetIntensity(0.f);
	Torch->SetLightColor(FLinearColor(1.f, 0.94f, 0.82f));
	Torch->SetInnerConeAngle(9.f);
	Torch->SetOuterConeAngle(24.f);
	Torch->SetAttenuationRadius(3200.f);
	Torch->SetCastShadows(true);
	Torch->SetVolumetricScatteringIntensity(3.f);
	Torch->SetSourceRadius(2.f);
	TorchSpill = CreateDefaultSubobject<USpotLightComponent>(TEXT("TorchSpill"));
	TorchSpill->SetupAttachment(TorchPivot);
	TorchSpill->SetIntensityUnits(ELightUnits::Lumens);
	TorchSpill->SetIntensity(0.f);
	TorchSpill->SetLightColor(FLinearColor(1.f, 0.9f, 0.78f));
	TorchSpill->SetOuterConeAngle(55.f);
	TorchSpill->SetAttenuationRadius(900.f);
	TorchSpill->SetCastShadows(false);

	Hands = CreateDefaultSubobject<USceneComponent>(TEXT("Hands"));
	Hands->SetupAttachment(Camera);
	HandsMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("HandsMesh"));
	HandsMesh->SetupAttachment(Hands);
	HandsMesh->SetOnlyOwnerSee(true);
	HandsMesh->SetCastShadow(false);
	HandsMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	HeldMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("HeldMesh"));
	HeldMesh->SetupAttachment(Hands);
	HeldMesh->SetOnlyOwnerSee(true);
	HeldMesh->SetCastShadow(false);
	HeldMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	HeldMesh->SetRelativeLocation(FVector(42, 18, -20));
	TorchMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("TorchMesh"));
	TorchMesh->SetupAttachment(Hands);
	TorchMesh->SetOnlyOwnerSee(true);
	TorchMesh->SetCastShadow(false);
	TorchMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	TorchMesh->SetRelativeLocation(FVector(30, -18, -18));

	USkeletalMeshComponent* Body = GetMesh();
	Body->SetRelativeLocation(FVector(0, 0, -90.f));
	Body->SetRelativeRotation(FRotator(0, LMA::CharYaw, 0));
	Body->SetOwnerNoSee(true);
	Body->bCastHiddenShadow = true;
	Body->SetAnimInstanceClass(ULMAnimInstance::StaticClass());
	Body->VisibilityBasedAnimTickOption = EVisibilityBasedAnimTickOption::OnlyTickPoseWhenRendered;
	Body->SetCollisionEnabled(ECollisionEnabled::QueryOnly);
	Body->SetCollisionResponseToAllChannels(ECR_Ignore);
	Body->SetCollisionResponseToChannel(ECC_Visibility, ECR_Block);
}

void ALMCharacter::BeginPlay()
{
	Super::BeginPlay();
	Steps = LMA::Loop(GetCapsuleComponent(), "steps_out", 0.f, 22.f);
	if (Steps) { Steps->SetRelativeLocation(FVector(0, 0, -85)); Steps->Play(); }
	BuildHands();
	TorchMesh->SetStaticMesh(ALMItem::MeshFor(this, ELMItem::Flashlight));
	TorchMesh->SetRelativeRotation(FRotator(0, 0, 0));
	LoadBody();
}

void ALMCharacter::PossessedBy(AController* C)
{
	Super::PossessedBy(C);
	LoadBody();
}

void ALMCharacter::OnRep_PlayerState()
{
	Super::OnRep_PlayerState();
	LoadBody();
}

ALMPlayerState* ALMCharacter::PS() const { return GetPlayerState<ALMPlayerState>(); }
ALMGameState* ALMCharacter::GS() const { return GetWorld() ? GetWorld()->GetGameState<ALMGameState>() : nullptr; }

void ALMCharacter::LoadBody()
{
	ALMPlayerState* P = PS();
	if (!P || P->Char == NAME_None || P->Char == CharLoaded) return;
	if (USkeletalMesh* SK = LMA::Character(P->Char))
	{
		GetMesh()->SetSkeletalMesh(SK);
		GetMesh()->SetAnimInstanceClass(ULMAnimInstance::StaticClass());
		CharLoaded = P->Char;
		BuildHands();
	}
	if (IsLocallyControlled())
	{
		Breath = LMA::Loop(Camera, LM::IsMale(P->Char) ? FName("breath_m") : FName("breath_f"), 0.f, 0.f, true);
		if (Breath) Breath->Play();
	}
}

void ALMCharacter::BuildHands()
{
	// two forearms in dark sleeves and the hands, skin toned per survivor
	const ALMPlayerState* P = PS();
	const FName C = P ? P->Char : NAME_None;
	const FLinearColor Skin = (C == "survivor3") ? FLinearColor(0.38f, 0.24f, 0.17f) : (C == "survivor8" ? FLinearColor(0.55f, 0.38f, 0.3f) : FLinearColor(0.5f, 0.34f, 0.25f));
	const FLinearColor Sleeve = (C == "survivor1") ? FLinearColor(0.12f, 0.08f, 0.1f) : (C == "survivor2" ? FLinearColor(0.06f, 0.08f, 0.1f) : FLinearColor(0.1f, 0.1f, 0.08f));
	FLMMeshBuilder B(2);
	for (float S : { -1.f, 1.f })
	{
		const FVector Wrist(34, S * 17, -22);
		B.AddBox(0, FTransform(FRotator(12, S * -10, 0), Wrist - FVector(18, S * -3, -4)), FVector(36, 9, 9));
		B.AddBox(1, FTransform(FRotator(12, S * -10, 0), Wrist + FVector(5, 0, 0)), FVector(9, 8, 4));
		for (int32 F = 0; F < 4; ++F) B.AddBox(1, FTransform(FRotator(40, S * -10, 0), Wrist + FVector(11, -3.f + F * 2.f, -2)), FVector(6, 1.6f, 1.6f));
		B.AddBox(1, FTransform(FRotator(0, S * 35, 0), Wrist + FVector(6, S * -5, 1)), FVector(5, 2, 2));
	}
	HandsMesh->SetStaticMesh(B.BuildStaticMesh(this, { LMA::Surface("Fabric", Sleeve * 3.f), LMA::Painted(Skin, 0.65f) }));
}

// ======================================================================= input
void ALMCharacter::InLook(const FVector2D& V)
{
	if (bPhotoMode) return;
	AddControllerYawInput(V.X);
	AddControllerPitchInput(V.Y);
	ApplyLook();
}

void ALMCharacter::ApplyLook()
{
	APlayerController* PC = Cast<APlayerController>(GetController());
	if (!PC) return;
	FRotator R = PC->GetControlRotation();
	R.Pitch = FRotator::NormalizeAxis(R.Pitch);
	// hidden: you can only look out the way the hiding place faces
	const ALMPlayerState* P = PS();
	if (P && P->HideId != NAME_None)
		if (const ALMGameState* G = GS())
			if (const ALMWorld* W = G->World())
				if (const FLMHide* H = W->Hides.Find(P->HideId))
				{
					const float D = FRotator::NormalizeAxis(R.Yaw - H->Yaw);
					R.Yaw = H->Yaw + FMath::Clamp(D, -55.f, 55.f);
					R.Pitch = FMath::Clamp(R.Pitch, -30.f, 25.f);
				}
	R.Pitch = FMath::Clamp(R.Pitch, -85.f, 85.f);
	PC->SetControlRotation(R);
	Yaw = R.Yaw;
	Pitch = R.Pitch;
}

void ALMCharacter::InCrouch()
{
	bCrouchOn = !bCrouchOn;
	if (bCrouchOn) Crouch(); else UnCrouch();
}

void ALMCharacter::InJump()
{
	const ALMPlayerState* P = PS();
	if (P && P->Able() && P->Seat < 0 && P->HideId == NAME_None && !bIsCrouched && Stamina > 1.f)
	{
		Jump();
		Stamina -= 1.f;
	}
}

void ALMCharacter::InInteract(bool bDown)
{
	bInteractDown = bDown;
	const ALMPlayerState* P = PS();
	if (!P) return;
	if (!bDown) { HoldT = 0.f; HoldNeed = 0.f; if (HoldLoop) { HoldLoop->Stop(); HoldLoop = nullptr; } return; }
	if (P->Hp == ELMHealth::Grabbed) { InStruggle(); return; }
	if (ReadingNote != NAME_None) { ReadingNote = NAME_None; return; }
	const FLMCandidate* F = Focus();
	if (!F) return;
	if (F->Req.K == "note")
	{
		ReadingNote = F->Req.Id;
		LMA::Play2D(this, "page", 0.8f);
		Send("note", F->Req.Id);
		return;
	}
	if (F->Req.K == "clue") { ReadingNote = "#clue"; LMA::Play2D(this, "page", 0.6f); return; }
	if (F->Hold > 0.f)
	{
		HoldReq = F->Req;
		HoldNeed = F->Hold;
		HoldT = 0.001f;
		if (F->Req.K == "revive") Send("revive", F->Req.Id, 0, false);
		if (F->Sound != NAME_None) { HoldLoop = LMA::Loop(Camera, F->Sound, 0.7f, 0.f, true); if (HoldLoop) HoldLoop->Play(); }
		return;
	}
	ServerReq(F->Req);
}

void ALMCharacter::InUse()
{
	const ALMPlayerState* P = PS();
	if (P && P->Inv.IsValidIndex(P->Sel)) Send("use", NAME_None, P->Sel);
}

void ALMCharacter::InDrop()
{
	const ALMPlayerState* P = PS();
	if (!P || !P->Inv.IsValidIndex(P->Sel)) return;
	FHitResult Hit;
	const FVector E = EyePos(), To = E + ViewRot().Vector() * 180.f;
	FCollisionQueryParams Q; Q.AddIgnoredActor(this);
	FVector At = To;
	if (GetWorld()->LineTraceSingleByChannel(Hit, E, To, ECC_Visibility, Q)) At = Hit.ImpactPoint - ViewRot().Vector() * 20.f;
	if (GetWorld()->LineTraceSingleByChannel(Hit, At + FVector(0, 0, 30), At - FVector(0, 0, 400), ECC_Visibility, Q)) At = Hit.ImpactPoint + FVector(0, 0, 1);
	Send("drop", NAME_None, P->Sel, false, nullptr, At);
}

void ALMCharacter::InSlot(int32 I) { Send("sel", NAME_None, I); LMA::Play2D(this, "ui_click", 0.3f); }

void ALMCharacter::InCycle(int32 Dir)
{
	const ALMPlayerState* P = PS();
	if (!P || P->Inv.Num() == 0) return;
	InSlot((P->Sel + Dir + P->Inv.Num()) % P->Inv.Num());
}

void ALMCharacter::InTorch()
{
	const ALMPlayerState* P = PS();
	if (!P || !P->bFlash) return;
	Send("torch", NAME_None, 0, !P->bLight);
	LMA::Play3D(this, P->bLight ? "torch_off" : "torch_on", EyePos(), 0.6f, 1.f, 8.f);
}

void ALMCharacter::InStruggle()
{
	Send("struggle");
	const ALMPlayerState* P = PS();
	const bool bMale = P && LM::IsMale(P->Char);
	LMA::Play3D(this, FName(*FString::Printf(TEXT("struggle_%s%d"), bMale ? TEXT("m") : TEXT("f"), FMath::RandRange(1, 3))), EyePos(), 0.9f, 1.f, 25.f);
}

void ALMCharacter::InHorn() { Send("horn"); }
void ALMCharacter::InStation() { Send("station"); }
void ALMCharacter::InLights() { Send("lights"); }
void ALMCharacter::InWalkie(bool bDown)
{
	const ALMPlayerState* P = PS();
	if (!P || !P->Has(ELMItem::Walkie)) return;
	Send("walkie", NAME_None, 0, bDown);
	LMA::Play2D(this, bDown ? "squelch_on" : "squelch_off", 0.5f);
}

void ALMCharacter::Send(FName K, FName Id, int32 I, bool B, AActor* Obj, FVector At)
{
	FLMReq R;
	R.K = K; R.Id = Id; R.I = I; R.B = B; R.Obj = Obj; R.At = At;
	ServerReq(R);
}

void ALMCharacter::ServerReq_Implementation(const FLMReq& R)
{
	if (ALMGameMode* GM = GetWorld()->GetAuthGameMode<ALMGameMode>())
		if (ALMPlayerState* P = PS()) GM->Request(P, R);
}

void ALMCharacter::ServerCar_Implementation(const FLMCarRep& R)
{
	const ALMPlayerState* P = PS();
	if (!P || P->Seat != 0) return;
	if (ALMGameState* G = GS()) if (ALMCar* C = G->Car()) C->AcceptReport(R);
}

void ALMCharacter::ServerSnapTo(const FVector& At)
{
	SetActorLocation(At, false, nullptr, ETeleportType::TeleportPhysics);
	if (!IsLocallyControlled()) ClientSnap(At);
}

void ALMCharacter::ClientSnap_Implementation(FVector_NetQuantize At)
{
	SetActorLocation(At, false, nullptr, ETeleportType::TeleportPhysics);
}

FVector ALMCharacter::EyePos() const { return Camera->GetComponentLocation(); }
FRotator ALMCharacter::ViewRot() const { return IsLocallyControlled() ? Camera->GetComponentRotation() : GetBaseAimRotation(); }

void ALMCharacter::OnHpChanged()
{
	const ALMPlayerState* P = PS();
	if (!P) return;
	if (P->Hp == ELMHealth::Downed || P->Hp == ELMHealth::Grabbed) { Crouch(); DownT = 0.f; }
	else if (!bCrouchOn) UnCrouch();
}

// ======================================================================= tick
void ALMCharacter::Tick(float Dt)
{
	Super::Tick(Dt);
	LoadBody();
	UpdateSeatAndHide();
	if (IsLocallyControlled())
	{
		UpdateMovement(Dt);
		UpdateCamera(Dt);
		CandT -= Dt;
		if (CandT <= 0.f) { CandT = 0.12f; UpdateCandidates(); }
		UpdateHold(Dt);
		UpdateHeld();
		UpdateFear(Dt);
	}
	UpdateTorch(Dt);
	UpdateSteps(Dt);
	UpdateBody();
}

void ALMCharacter::UpdateSeatAndHide()
{
	const ALMPlayerState* P = PS();
	const ALMGameState* G = GS();
	if (!P || !G) return;
	UCharacterMovementComponent* M = GetCharacterMovement();
	const bool bHidden = P->HideId != NAME_None;
	const bool bSeated = P->Seat >= 0;
	const bool bHeld = P->Hp == ELMHealth::Grabbed || P->Hp == ELMHealth::Taken || P->Hp == ELMHealth::Escaped;
	const bool bFrozen = bHidden || bSeated || bHeld;
	if (bFrozen && M->MovementMode != MOVE_None) M->SetMovementMode(MOVE_None);
	if (!bFrozen && M->MovementMode == MOVE_None) M->SetMovementMode(MOVE_Walking);
	GetCapsuleComponent()->SetCollisionEnabled(bFrozen ? ECollisionEnabled::NoCollision : ECollisionEnabled::QueryAndPhysics);
	GetMesh()->SetHiddenInGame(bHidden || P->Hp == ELMHealth::Taken);
	bUseControllerRotationYaw = !bSeated;
	// in the car: sit on the seat, and see the cabin from inside
	if (P->Seat != LastSeat)
	{
		ALMCar* Car = G->Car();
		if (Car && bSeated)
		{
			if (USceneComponent* A = Car->SeatAnchor(P->Seat)) AttachToComponent(A, FAttachmentTransformRules::SnapToTargetNotIncludingScale);
			Car->OpenDoorFx();
		}
		else if (LastSeat >= 0)
		{
			DetachFromActor(FDetachmentTransformRules::KeepWorldTransform);
			SetActorRotation(FRotator(0, GetActorRotation().Yaw, 0));
			if (Car) Car->OpenDoorFx();
		}
		LastSeat = P->Seat;
	}
	if (IsLocallyControlled())
		if (ALMCar* Car = G->Car()) Car->ShowCabin(bSeated);
	if (P->HideId != LastHide)
	{
		if (P->HideId != NAME_None)
		{
			LMA::Play3D(this, "locker", GetActorLocation(), 0.8f, 1.f, 15.f);
			if (const ALMWorld* W = G->World())
				if (const FLMHide* H = W->Hides.Find(P->HideId))
					if (APlayerController* PC = Cast<APlayerController>(GetController())) if (PC->IsLocalController()) PC->SetControlRotation(FRotator(0, H->Yaw, 0));
		}
		LastHide = P->HideId;
	}
}

void ALMCharacter::UpdateMovement(float Dt)
{
	const ALMPlayerState* P = PS();
	if (!P) return;
	UCharacterMovementComponent* M = GetCharacterMovement();
	ALMGameState* G = GS();
	// driving
	if (P->Seat == 0 && G)
		if (ALMCar* Car = G->Car())
		{
			Car->Drive(Dt, FMath::Max(0.f, MoveIn.Y), FMath::Max(0.f, -MoveIn.Y), MoveIn.X);
			CarSendT -= Dt;
			if (CarSendT <= 0.f)
			{
				CarSendT = 1.f / 30.f;
				const FLMCarRep R = Car->MakeReport();
				if (HasAuthority()) Car->AcceptReport(R); else ServerCar(R);
			}
			return;
		}
	if (P->Seat >= 0 || P->HideId != NAME_None || !P->Able() && P->Hp != ELMHealth::Downed) return;
	// speed: walk / run / sprint (stamina), crouched, crawling when downed, slower when hurt
	const bool bMoving = MoveIn.SizeSquared() > 0.04f;
	const bool bSprint = bWantSprint && bMoving && MoveIn.Y > 0.3f && Stamina > 0.f && SprintLock <= 0.f && !bIsCrouched;
	float Speed = RUN;
	if (bSprint) Speed = SPRINT;
	if (P->Hp == ELMHealth::Injured) Speed *= 0.8f;
	if (P->Hp == ELMHealth::Downed) Speed = CRAWL;
	M->MaxWalkSpeed = Speed;
	M->MaxWalkSpeedCrouched = P->Hp == ELMHealth::Downed ? CRAWL : CROUCH;
	if (bSprint) Stamina = FMath::Max(0.f, Stamina - Dt);
	else Stamina = FMath::Min(STAMINA, Stamina + Dt * (bMoving ? 0.6f : 1.2f));
	if (Stamina <= 0.f) SprintLock = 2.5f;
	SprintLock -= Dt;
	// walking pace on "walk" (gamepad: a light push of the stick)
	const float K = FMath::Clamp(MoveIn.Size(), 0.f, 1.f);
	const FRotator YawRot(0, GetControlRotation().Yaw, 0);
	const FVector2D Dir = MoveIn.GetSafeNormal() * (K < 0.6f && !bSprint ? K * (WALK / RUN) / 0.6f : 1.f);
	AddMovementInput(FRotationMatrix(YawRot).GetUnitAxis(EAxis::X), Dir.Y);
	AddMovementInput(FRotationMatrix(YawRot).GetUnitAxis(EAxis::Y), Dir.X);
}

void ALMCharacter::UpdateCamera(float Dt)
{
	const ALMPlayerState* P = PS();
	if (!P) return;
	float Eye = bIsCrouched ? EYE_CROUCH : EYE;
	if (P->Hp == ELMHealth::Downed || P->Hp == ELMHealth::Grabbed) Eye = EYE_DOWN;
	const float Half = GetCapsuleComponent()->GetScaledCapsuleHalfHeight();
	// head bob from the pace
	const float V = GetVelocity().Size2D();
	if (V > 20.f && GetCharacterMovement()->IsMovingOnGround()) Bob += Dt * V / 55.f;
	const float BobAmp = FMath::Clamp(V / SPRINT, 0.f, 1.f) * (P->Hp == ELMHealth::Injured ? 4.f : 2.2f);
	float Z = Eye - Half;
	FVector Want(0, FMath::Cos(Bob) * BobAmp * 0.6f, Z + FMath::Abs(FMath::Sin(Bob)) * BobAmp);
	if (P->Seat >= 0) Want = FVector(0, 0, EYE - 90.f);
	if (P->HideId != NAME_None)
		if (const ALMGameState* G = GS()) if (const ALMWorld* W = G->World())
			if (const FLMHide* H = W->Hides.Find(P->HideId))
				Want = GetActorTransform().InverseTransformPosition(H->Eye) + FVector(0, 0, FMath::Sin(GetWorld()->GetTimeSeconds() * 1.3f) * 0.6f);
	Camera->SetRelativeLocation(FMath::VInterpTo(Camera->GetRelativeLocation(), Want, Dt, P->HideId != NAME_None ? 30.f : 12.f));
	if (P->Hp == ELMHealth::Grabbed)
		if (const ALMGameState* G = GS()) if (ALMCreature* C = G->Creature())
		{
			// you are being dragged: you see it
			if (APlayerController* PC = Cast<APlayerController>(GetController()))
				PC->SetControlRotation(FMath::RInterpTo(PC->GetControlRotation(), (C->GetActorLocation() + FVector(0, 0, 220) - EyePos()).Rotation(), Dt, 3.f));
		}
	// hands sway with the view
	const FRotator Sway(FMath::Sin(Bob * 0.5f) * BobAmp * 0.4f, FMath::Cos(Bob) * BobAmp * 0.3f, 0);
	Hands->SetRelativeRotation(FMath::RInterpTo(Hands->GetRelativeRotation(), Sway, Dt, 8.f));
	const bool bHands = P->Seat < 0 && P->HideId == NAME_None && P->Able() && !bPhotoMode;
	Hands->SetVisibility(bHands, true);
	ApplyLook();
}

void ALMCharacter::UpdateTorch(float Dt)
{
	const ALMPlayerState* P = PS();
	bool bOn = P && P->bFlash && P->bLight && P->Battery > 0.f && P->Hp != ELMHealth::Taken;
	float Power = P ? FMath::Clamp(P->Battery * 3.f, 0.f, 1.f) : 0.f;
	// a dying battery flickers
	if (bOn && P->Battery < 0.15f)
	{
		TorchFlick -= Dt;
		if (TorchFlick <= 0.f) TorchFlick = FMath::FRandRange(0.05f, 0.6f);
		if (TorchFlick < 0.09f) Power *= 0.1f;
	}
	Torch->SetIntensity(bOn ? 2600.f * Power : 0.f);
	TorchSpill->SetIntensity(bOn ? 260.f * Power : 0.f);
	// it lags a little behind the view
	if (IsLocallyControlled())
		TorchPivot->SetWorldRotation(FMath::RInterpTo(TorchPivot->GetComponentRotation(), Camera->GetComponentRotation(), Dt, 14.f));
	else
		TorchPivot->SetWorldRotation(GetBaseAimRotation());
	TorchMesh->SetVisibility(P && P->bFlash && Hands->IsVisible());
}

void ALMCharacter::UpdateHeld()
{
	const ALMPlayerState* P = PS();
	const ALMItem* I = P ? P->Held() : nullptr;
	const ELMItem K = I ? I->Kind : ELMItem::None;
	if (K == HeldShown) return;
	HeldShown = K;
	HeldMesh->SetStaticMesh(K != ELMItem::None ? ALMItem::MeshFor(this, K) : nullptr);
	HeldMesh->SetRelativeScale3D(FVector(ALMItem::HandScale(K)));
}

FName ALMCharacter::SurfaceUnder() const
{
	FHitResult Hit;
	FCollisionQueryParams Q; Q.AddIgnoredActor(this);
	const FVector S = GetActorLocation();
	if (GetWorld()->LineTraceSingleByChannel(Hit, S, S - FVector(0, 0, 160), ECC_Visibility, Q) && Hit.GetComponent())
		for (const FName& T : Hit.GetComponent()->ComponentTags) return T;
	return "grass";
}

void ALMCharacter::UpdateSteps(float Dt)
{
	if (!Steps) return;
	const ALMPlayerState* P = PS();
	const float V = GetVelocity().Size2D();
	const bool bGround = GetCharacterMovement()->IsMovingOnGround() && P && P->Seat < 0 && P->HideId == NAME_None;
	StepT -= Dt;
	if (StepT <= 0.f && bGround)
	{
		StepT = 0.3f;
		const FName Surf = SurfaceUnder();
		FName Set = (Surf == "wood" || Surf == "concrete" || Surf == "metal" || Surf == "tiles") ? FName("steps_in") : FName("steps_out");
		if (P->Hp == ELMHealth::Injured || P->Hp == ELMHealth::Downed) Set = "steps_hurt";
		if (Set != StepSet)
		{
			StepSet = Set;
			if (USoundBase* S = LMA::Sound(Set)) { Steps->SetSound(S); Steps->Play(FMath::FRandRange(0.f, 2.f)); }
		}
	}
	const float K = bGround ? FMath::Clamp(V / RUN, 0.f, 1.6f) : 0.f;
	const float Vol = bIsCrouched && P && P->Hp != ELMHealth::Downed ? K * 0.25f : K * 0.7f;
	// the rain night hides footsteps a little
	const ALMGameState* G = GS();
	Steps->SetVolumeMultiplier(FMath::Max(0.001f, Vol * (G && G->Night == ELMNight::Rain ? 0.75f : 1.f) * (IsLocallyControlled() ? 0.7f : 1.f)));
	Steps->SetPitchMultiplier(FMath::Clamp(0.75f + K * 0.35f, 0.7f, 1.4f));
}

void ALMCharacter::UpdateBody()
{
	ULMAnimInstance* A = Cast<ULMAnimInstance>(GetMesh()->GetAnimInstance());
	const ALMPlayerState* P = PS();
	if (!A || !P) return;
	const float V = GetVelocity().Size2D();
	FName Anim = "idle";
	float Rate = 1.f;
	if (P->Hp == ELMHealth::Grabbed) Anim = "struggle";
	else if (P->Hp == ELMHealth::Downed) { Anim = V > 10.f ? FName("crawl") : FName("dying"); Rate = V > 10.f ? 1.f : 0.f; }
	else if (P->Seat >= 0) Anim = "hide";
	else if (P->HideId != NAME_None) Anim = "hide";
	else if (bIsCrouched) { Anim = V > 10.f ? FName("crouchwalk") : FName("hide"); Rate = FMath::Max(0.6f, V / CROUCH); }
	else if (V > 400.f) { Anim = "sprint"; Rate = V / SPRINT; }
	else if (V > 220.f) { Anim = P->Hp == ELMHealth::Injured ? FName("injured_walk") : FName("run"); Rate = V / RUN; }
	else if (V > 15.f) { Anim = P->Hp == ELMHealth::Injured ? FName("injured_walk") : FName("walk"); Rate = FMath::Max(0.5f, V / WALK); }
	else if (P->Hp == ELMHealth::Injured) Anim = "injured";
	if (HoldT > 0.f && HoldReq.K == "act") Anim = "repair";
	if (HoldT > 0.f && HoldReq.K == "revive") Anim = "reach_help";
	A->Play(Anim, Rate);
}

void ALMCharacter::UpdateFear(float Dt)
{
	const ALMPlayerState* P = PS();
	const ALMGameState* G = GS();
	float Want = 0.f;
	if (P && G)
		if (const ALMCreature* C = G->Creature())
			if (C->IsShownTo(P))
			{
				const float D = FVector::Dist(C->GetActorLocation(), GetActorLocation()) / 100.f;
				Want = FMath::Clamp(1.f - (D - 4.f) / 26.f, 0.f, 1.f);
				if (C->State == ELMCreatureState::Hunting || C->State == ELMCreatureState::Attacking) Want = FMath::Max(Want, 0.5f);
			}
	if (P && (P->Hp == ELMHealth::Downed || P->Hp == ELMHealth::Grabbed)) Want = FMath::Max(Want, 0.8f);
	Fear = FMath::FInterpTo(Fear, Want, Dt, Want > Fear ? 3.f : 0.6f);
	if (Breath)
	{
		const float Exert = 1.f - Stamina / STAMINA;
		Breath->SetVolumeMultiplier(FMath::Max(0.001f, FMath::Max(Exert * 0.5f, Fear * 0.7f) + (P && P->HideId != NAME_None ? 0.15f : 0.f)));
		Breath->SetPitchMultiplier(1.f + Fear * 0.15f);
	}
}

// ======================================================================= what can I do here?
void ALMCharacter::Add(FName K, FName Id, const FString& Label, const FVector& At, float R, float Hold, int32 I, AActor* Obj, FName Sound)
{
	const FVector E = EyePos();
	const float D = FVector::Dist(E, At);
	if (D > R + 60.f) return;
	const float Dot = FVector::DotProduct(ViewRot().Vector(), (At - E).GetSafeNormal());
	if (D > 120.f && Dot < 0.8f) return;
	if (D > 120.f)
	{
		// not through walls
		FHitResult Hit;
		FCollisionQueryParams Q; Q.AddIgnoredActor(this);
		if (Obj) Q.AddIgnoredActor(Obj);
		if (GetWorld()->LineTraceSingleByChannel(Hit, E, At, ECC_Visibility, Q) && FVector::Dist(Hit.ImpactPoint, At) > 50.f) return;
	}
	FLMCandidate C;
	C.Req.K = K; C.Req.Id = Id; C.Req.I = I; C.Req.Obj = Obj; C.Req.At = At;
	C.Label = Label;
	C.At = At;
	C.Hold = Hold;
	C.Sound = Sound;
	C.Score = Dot * 3.f - D / FMath::Max(R, 1.f);
	Cands.Add(C);
}

void ALMCharacter::UpdateCandidates()
{
	Cands.Reset();
	FocusIdx = -1;
	ALMPlayerState* P = PS();
	ALMGameState* G = GS();
	if (!P || !G || G->Ending != ELMEnding::None) return;
	ALMWorld* W = G->World();
	ALMCar* Car = G->Car();
	const FVector E = EyePos();
	if (P->HideId != NAME_None) { Add("unhide", NAME_None, TEXT("اطلع"), E + ViewRot().Vector() * 50.f, 200.f); FocusIdx = 0; return; }
	if (P->Hp == ELMHealth::Grabbed) { Add("struggle", NAME_None, TEXT("قاوم! (اضغط بسرعة)"), E + ViewRot().Vector() * 50.f, 200.f); FocusIdx = 0; return; }
	if (!P->Able()) return;
	if (P->Seat >= 0 && Car)
	{
		Add("seat", NAME_None, TEXT("انزل من السيارة"), E + ViewRot().Vector() * 50.f, 200.f, 0.f, -1);
		if (P->Seat == 0 && Car->Engine != ELMEngine::Running && Car->Engine != ELMEngine::Cranking && G->Phase >= 2)
			Add("act", "ignite", TEXT("شغّل السيارة"), Car->SeatEye(0) + Car->Fwd() * 45.f - FVector(0, 0, 25), 120.f);
		if (P->Seat == 1 && !G->bGlovebox) Add("act", "glovebox", TEXT("افتح درج السيارة"), Car->SeatEye(1) + Car->Fwd() * 55.f - FVector(0, 0, 40), 120.f);
		for (int32 i = 0; i < Cands.Num(); ++i) if (FocusIdx < 0 || Cands[i].Score > Cands[FocusIdx].Score) FocusIdx = i;
		return;
	}
	// items on the ground
	for (TActorIterator<ALMItem> It(GetWorld()); It; ++It)
	{
		ALMItem* I = *It;
		if (!I->OnGround() || I->bAtCar) continue;
		FString L = TEXT("خذ ") + LM::ItemName(I->Kind);
		if (I->Kind == ELMItem::FuelCan) L += I->bFull ? TEXT(" (مليان)") : TEXT(" (فاضي)");
		Add("pick", NAME_None, L, I->GetActorLocation() + FVector(0, 0, 8), 220.f, 0.f, 0, I);
	}
	// the world's interactables
	if (W)
		for (const TPair<FName, FLMInteract>& KV : W->Interactables)
		{
			const FLMInteract& IA = KV.Value;
			if (FVector::DistSquared(E, IA.Pos) > FMath::Square(IA.R + 100.f)) continue;
			if (IA.Kind == "door")
			{
				const bool bOpen = G->DoorOpen(IA.Data), bLocked = G->DoorLocked(IA.Data);
				ALMDoor* D = W->Doors.FindRef(IA.Data);
				FString L = bOpen ? TEXT("سكّر الباب") : TEXT("افتح الباب");
				if (bLocked) L = (D && P->Has(D->Key)) ? TEXT("افتح القفل") : TEXT("مقفول");
				Add("door", IA.Data, L, D ? D->Center() : IA.Pos, IA.R, 0.f, 0, D);
			}
			else if (IA.Kind == "note") Add("note", IA.Id, IA.Label, IA.Pos, IA.R);
			else if (IA.Kind == "clue") Add("clue", IA.Id, IA.Label, IA.Pos, IA.R);
			else if (IA.Kind == "generator") { if (!G->bGenerator) Add("act", "generator", TEXT("شغّل المولّد"), IA.Pos, IA.R, 2.5f, 0, nullptr, "ratchet_loop"); }
			else if (IA.Kind == "radio_set") { if (!G->bRadio) Add("act", "radio_set", TEXT("أصلح جهاز اللاسلكي"), IA.Pos, IA.R, 4.f, 0, nullptr, "static_loop"); }
			else if (IA.Kind == "pump")
			{
				const ALMItem* Can = P->Has(ELMItem::FuelCan);
				if (Can && !Can->bFull) Add("act", IA.Id, TEXT("عبّئ الجالون"), IA.Pos, IA.R, 3.f, IA.I, nullptr, "pour_loop");
			}
			else if (IA.Kind == "switch") { if (!G->bBarrier) Add("act", IA.Id, IA.Label + (((G->Switches >> IA.I) & 1) ? TEXT(" ⬆") : TEXT(" ⬇")), IA.Pos, IA.R); }
			else if (IA.Kind == "lever") { if (!G->bBarrier) Add("act", "lever", IA.Label, IA.Pos, IA.R, 1.2f, 0, nullptr, "ratchet_loop"); }
			else if (IA.Kind == "map") { if (!G->bMapFound) Add("act", "map", IA.Label, IA.Pos, IA.R); }
		}
	if (W)
		for (const TPair<FName, FLMHide>& KV : W->Hides)
		{
			bool bTaken = false;
			for (const ALMPlayerState* O : G->Survivors()) if (O->HideId == KV.Key) bTaken = true;
			if (!bTaken) Add("hide", KV.Key, KV.Value.Label, KV.Value.Pos + FVector(0, 0, 60), 160.f);
		}
	// the car
	if (Car && G->Phase >= 2)
	{
		for (int32 s = 0; s < 4; ++s)
		{
			bool bTaken = false;
			for (const ALMPlayerState* O : G->Survivors()) if (O->Seat == s) bTaken = true;
			if (!bTaken) Add("seat", NAME_None, s == 0 ? TEXT("اركب (السوّاق)") : TEXT("اركب"), Car->SeatDoor(s) + FVector(0, 0, 110), 170.f, 0.f, s, Car);
		}
		if (Car->Engine != ELMEngine::Running) Add("act", "hood", Car->bHoodOpen ? TEXT("سكّر الكبوت") : TEXT("افتح الكبوت"), Car->HoodPos(), 180.f, 0.f, 0, Car);
		if (P->Has(ELMItem::Toolbox) && !G->bToolsAtCar) Add("act", "tools", TEXT("حط العدّة عند السيارة"), Car->HoodPos(), 260.f, 1.f, 0, Car);
		const bool bTools = G->bToolsAtCar || P->Has(ELMItem::Toolbox);
		auto Part = [&](ELMItem K, uint8 Bit, FName Id, const FVector& At, bool bNeedHood)
		{
			if (!(G->Req & Bit) || (G->Inst & Bit) || !P->Has(K)) return;
			if (bNeedHood && !Car->bHoodOpen) { Add("none", NAME_None, TEXT("افتح الكبوت أول"), At, 200.f); return; }
			if (!bTools) { Add("none", NAME_None, TEXT("تحتاج عدّة التصليح"), At, 200.f); return; }
			Add("act", Id, TEXT("ركّب ") + LM::PartName(Bit), At, 200.f, 3.f, 0, Car, "ratchet_loop");
		};
		Part(ELMItem::CarBattery, LMPart::CarBattery, "car_battery", Car->HoodPos(), true);
		Part(ELMItem::EnginePart, LMPart::EnginePart, "engine_part", Car->HoodPos(), true);
		Part(ELMItem::Fuse, LMPart::Fuse, "fuse", Car->FusePos(), false);
		const ALMItem* Can = P->Has(ELMItem::FuelCan);
		if ((G->Req & LMPart::Fuel) && !(G->Inst & LMPart::Fuel) && Can)
			Add(Can->bFull ? FName("act") : FName("none"), "fuel", Can->bFull ? TEXT("صبّ الوقود") : TEXT("الجالون فاضي — عبّه من المحطة"), Car->FuelPos(), 200.f, Can->bFull ? 3.f : 0.f, 0, Car, "pour_loop");
	}
	// friends on the ground
	for (ALMPlayerState* O : G->Survivors())
	{
		if (O == P || O->Hp != ELMHealth::Downed) continue;
		if (const ALMCharacter* B = O->Body())
			Add("revive", FName(*O->Nick()), (P->Has(ELMItem::Medkit) ? TEXT("عالج ") : TEXT("ساعد ")) + O->Nick(), B->GetActorLocation(), 200.f, 4.f, 0, nullptr, "heal_other");
	}
	for (int32 i = 0; i < Cands.Num(); ++i) if (FocusIdx < 0 || Cands[i].Score > Cands[FocusIdx].Score) FocusIdx = i;
}

void ALMCharacter::UpdateHold(float Dt)
{
	if (HoldT <= 0.f) return;
	const FLMCandidate* F = Focus();
	// let go, or looked away: it stops
	if (!bInteractDown || !F || F->Req.K != HoldReq.K || F->Req.Id != HoldReq.Id || F->Req.I != HoldReq.I)
	{
		HoldT = 0.f;
		if (HoldLoop) { HoldLoop->Stop(); HoldLoop = nullptr; }
		return;
	}
	HoldT += Dt;
	if (HoldT >= HoldNeed)
	{
		HoldT = 0.f;
		if (HoldLoop) { HoldLoop->Stop(); HoldLoop = nullptr; }
		FLMReq R = HoldReq;
		if (R.K == "revive") R.B = true;
		ServerReq(R);
	}
}
