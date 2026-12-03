#include "LMGameState.h"
#include "LMWorld.h"
#include "LMCar.h"
#include "LMCreature.h"
#include "LMDoor.h"
#include "LMPlayerState.h"
#include "LMGameInstance.h"
#include "LMAssets.h"
#include "EngineUtils.h"
#include "Net/UnrealNetwork.h"

ALMGameState::ALMGameState()
{
	PrimaryActorTick.bCanEverTick = true;
	SetNetUpdateFrequency(10.f);
}

void ALMGameState::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const
{
	Super::GetLifetimeReplicatedProps(Out);
	DOREPLIFETIME(ALMGameState, Seed);
	DOREPLIFETIME(ALMGameState, Night);
	DOREPLIFETIME(ALMGameState, Difficulty);
	DOREPLIFETIME(ALMGameState, T);
	DOREPLIFETIME(ALMGameState, Phase);
	DOREPLIFETIME(ALMGameState, Req);
	DOREPLIFETIME(ALMGameState, Inst);
	DOREPLIFETIME(ALMGameState, bToolsAtCar);
	DOREPLIFETIME(ALMGameState, bGenerator);
	DOREPLIFETIME(ALMGameState, bRadio);
	DOREPLIFETIME(ALMGameState, Switches);
	DOREPLIFETIME(ALMGameState, Solution);
	DOREPLIFETIME(ALMGameState, bBarrier);
	DOREPLIFETIME(ALMGameState, Evidence);
	DOREPLIFETIME(ALMGameState, bGlovebox);
	DOREPLIFETIME(ALMGameState, bMapFound);
	DOREPLIFETIME(ALMGameState, Ending);
	DOREPLIFETIME(ALMGameState, DoorStates);
	DOREPLIFETIME(ALMGameState, Flares);
	DOREPLIFETIME(ALMGameState, NotesRead);
}

void ALMGameState::Tick(float Dt)
{
	Super::Tick(Dt);
	EnsureWorld();
}

void ALMGameState::EnsureWorld()
{
	if (bWorldBuilt || Seed == 0 || !GetWorld()) return;
	bWorldBuilt = true;
	ALMWorld* W = GetWorld()->SpawnActor<ALMWorld>();
	const ULMGameInstance* GI = Cast<ULMGameInstance>(GetGameInstance());
	W->Build(Seed, Night, GI ? GI->Settings.Quality : 2);
	WorldCache = W;
	LMA::SetWet(Night == ELMNight::Rain ? 1.f : 0.f);
	ApplyAll();
}

ALMWorld* ALMGameState::World() const
{
	if (!WorldCache.IsValid() && GetWorld()) for (TActorIterator<ALMWorld> It(GetWorld()); It; ++It) { WorldCache = *It; break; }
	return WorldCache.Get();
}

ALMCar* ALMGameState::Car() const
{
	if (!CarCache.IsValid() && GetWorld()) for (TActorIterator<ALMCar> It(GetWorld()); It; ++It) { CarCache = *It; break; }
	return CarCache.Get();
}

ALMCreature* ALMGameState::Creature() const
{
	if (!CreatureCache.IsValid() && GetWorld()) for (TActorIterator<ALMCreature> It(GetWorld()); It; ++It) { CreatureCache = *It; break; }
	return CreatureCache.Get();
}

TArray<ALMPlayerState*> ALMGameState::Survivors() const
{
	TArray<ALMPlayerState*> Out;
	for (APlayerState* P : PlayerArray) if (ALMPlayerState* L = Cast<ALMPlayerState>(P)) if (!L->IsInactive()) Out.Add(L);
	return Out;
}

ALMPlayerState* ALMGameState::FindPlayer(const FString& Name) const
{
	for (ALMPlayerState* P : Survivors()) if (P->Nick() == Name) return P;
	return nullptr;
}

bool ALMGameState::DoorOpen(FName Id) const
{
	for (const FLMDoorState& D : DoorStates) if (D.Id == Id) return D.bOpen;
	return false;
}

bool ALMGameState::DoorLocked(FName Id) const
{
	for (const FLMDoorState& D : DoorStates) if (D.Id == Id) return D.bLocked;
	return false;
}

void ALMGameState::SetDoorState(FName Id, bool bOpen, bool bLocked)
{
	for (FLMDoorState& D : DoorStates) if (D.Id == Id) { D.bOpen = bOpen; D.bLocked = bLocked; OnRep_Doors(); return; }
	FLMDoorState N; N.Id = Id; N.bOpen = bOpen; N.bLocked = bLocked;
	DoorStates.Add(N);
	OnRep_Doors();
}

TArray<TPair<FString, bool>> ALMGameState::Checklist() const
{
	TArray<TPair<FString, bool>> Out;
	auto Mark = [](bool b) { return b ? FString(TEXT("✓ ")) : FString(TEXT("• ")); };
	Out.Add({ Mark(bToolsAtCar) + TEXT("ضعوا عدّة التصليح عند السيارة"), bToolsAtCar });
	for (uint8 P : { LMPart::CarBattery, LMPart::Fuse, LMPart::Fuel, LMPart::EnginePart })
		if (Req & P) Out.Add({ Mark(Inst & P) + TEXT("ركّبوا ") + LM::PartName(P), (Inst & P) != 0 });
	Out.Add({ Mark(bGenerator) + TEXT("شغّلوا مولّد المحطة"), bGenerator });
	Out.Add({ Mark(bRadio) + TEXT("أصلحوا جهاز اللاسلكي (اختياري)"), bRadio });
	Out.Add({ Mark(bBarrier) + TEXT("افتحوا الحاجز من غرفة التحكم"), bBarrier });
	Out.Add({ FString::Printf(TEXT("• الأدلة: %d / 3"), Evidence), Evidence >= 3 });
	return Out;
}

void ALMGameState::MulticastEvent_Implementation(const FLMEvent& Ev)
{
	OnEvent.Broadcast(Ev);
}

void ALMGameState::OnRep_Setup() { EnsureWorld(); }
void ALMGameState::OnRep_Inst() { if (ALMCar* C = Car()) C->SetInstalled(Inst); }
void ALMGameState::OnRep_Station()
{
	if (ALMWorld* W = World()) { W->SetStationPower(bGenerator); W->SetRadioOn(bRadio); }
}
void ALMGameState::OnRep_Switches()
{
	if (ALMWorld* W = World())
	{
		for (int32 i = 0; i < 4; ++i) W->SetSwitch(i, (Switches >> i) & 1);
		FString Bits;
		for (int32 i = 0; i < 4; ++i) Bits += ((Solution >> i) & 1) ? TEXT("1") : TEXT("0");
		W->SetClue(Bits);
	}
}
void ALMGameState::OnRep_Barrier()
{
	if (ALMWorld* W = World()) { W->SetBarrierOpen(bBarrier); W->SetLever(bBarrier); W->SetTunnelPower(bBarrier); }
}
void ALMGameState::OnRep_Doors()
{
	ALMWorld* W = World();
	if (!W) return;
	for (const FLMDoorState& D : DoorStates)
		if (TObjectPtr<ALMDoor>* Dr = W->Doors.Find(D.Id))
			if (ALMDoor* Door = Dr->Get())
			{
				Door->bLocked = D.bLocked;
				if (Door->bOpen != D.bOpen) Door->SetOpen(D.bOpen);
			}
	W->RefreshNavDoors();
}

void ALMGameState::ApplyAll()
{
	if (!World()) return;
	OnRep_Station();
	OnRep_Switches();
	if (ALMWorld* W = World()) { W->SetBarrierOpen(bBarrier, true); W->SetLever(bBarrier); W->SetTunnelPower(bBarrier); }
	OnRep_Doors();
	OnRep_Inst();
}
