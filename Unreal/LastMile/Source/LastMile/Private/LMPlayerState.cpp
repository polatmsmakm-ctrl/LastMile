#include "LMPlayerState.h"
#include "LMItem.h"
#include "LMCharacter.h"
#include "Net/UnrealNetwork.h"

ALMPlayerState::ALMPlayerState()
{
	SetNetUpdateFrequency(20.f);
}

void ALMPlayerState::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& Out) const
{
	Super::GetLifetimeReplicatedProps(Out);
	DOREPLIFETIME(ALMPlayerState, Char);
	DOREPLIFETIME(ALMPlayerState, bReady);
	DOREPLIFETIME(ALMPlayerState, Hp);
	DOREPLIFETIME(ALMPlayerState, Bleed);
	DOREPLIFETIME(ALMPlayerState, Seat);
	DOREPLIFETIME(ALMPlayerState, HideId);
	DOREPLIFETIME(ALMPlayerState, Inv);
	DOREPLIFETIME(ALMPlayerState, Sel);
	DOREPLIFETIME(ALMPlayerState, bFlash);
	DOREPLIFETIME(ALMPlayerState, bLight);
	DOREPLIFETIME(ALMPlayerState, Battery);
	DOREPLIFETIME(ALMPlayerState, bWalkieTalk);
	DOREPLIFETIME(ALMPlayerState, Rescue);
	DOREPLIFETIME(ALMPlayerState, Grab);
	DOREPLIFETIME(ALMPlayerState, bConn);
	DOREPLIFETIME(ALMPlayerState, Stats);
	DOREPLIFETIME(ALMPlayerState, Title);
}

void ALMPlayerState::CopyProperties(APlayerState* PS)
{
	Super::CopyProperties(PS);
	if (ALMPlayerState* O = Cast<ALMPlayerState>(PS))
	{
		O->Char = Char;   // the lobby pick survives the travel to the forest
		O->bReady = false;
	}
}

ALMItem* ALMPlayerState::Held() const
{
	return Inv.IsValidIndex(Sel) ? Inv[Sel].Get() : nullptr;
}

ALMItem* ALMPlayerState::Has(ELMItem K) const
{
	for (ALMItem* I : Inv) if (I && I->Kind == K) return I;
	return nullptr;
}

ALMCharacter* ALMPlayerState::Body() const
{
	return Cast<ALMCharacter>(GetPawn());
}

void ALMPlayerState::OnRep_Hp()
{
	if (ALMCharacter* C = Body()) C->OnHpChanged();
}
