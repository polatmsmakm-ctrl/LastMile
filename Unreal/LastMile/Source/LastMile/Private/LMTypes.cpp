// LAST MILE — the game's Arabic texts and small lookups.
#include "LMTypes.h"
#include "Modules/ModuleManager.h"

IMPLEMENT_PRIMARY_GAME_MODULE(FDefaultGameModuleImpl, LastMile, "LastMile");

namespace LM
{
	const TArray<FName> Chars = { FName("survivor2"), FName("survivor1"), FName("survivor3"), FName("survivor8") };

	FString ItemName(ELMItem K)
	{
		switch (K)
		{
		case ELMItem::Flashlight: return TEXT("مصباح يدوي");
		case ELMItem::Battery: return TEXT("بطارية مصباح");
		case ELMItem::Walkie: return TEXT("جهاز لاسلكي");
		case ELMItem::FuelCan: return TEXT("جالون وقود");
		case ELMItem::Toolbox: return TEXT("عدّة التصليح");
		case ELMItem::Medkit: return TEXT("إسعافات أولية");
		case ELMItem::Fuse: return TEXT("فيوز كهربائي");
		case ELMItem::CarBattery: return TEXT("بطارية سيارة");
		case ELMItem::EnginePart: return TEXT("سير المحرك");
		case ELMItem::Flare: return TEXT("شعلة طوارئ");
		case ELMItem::KeyWorkshop: return TEXT("مفتاح الورشة");
		case ELMItem::KeyControl: return TEXT("مفتاح غرفة التحكم");
		case ELMItem::EvPhotos: return TEXT("ألبوم صور قديم");
		case ELMItem::EvTape: return TEXT("شريط تسجيل");
		case ELMItem::EvBadge: return TEXT("بطاقة الحارس");
		case ELMItem::Map: return TEXT("خريطة المنطقة");
		default: return TEXT("");
		}
	}
	bool IsEvidence(ELMItem K) { return K == ELMItem::EvPhotos || K == ELMItem::EvTape || K == ELMItem::EvBadge; }
	bool TakesSlot(ELMItem K) { return K != ELMItem::Flashlight && K != ELMItem::Map && !IsEvidence(K); }
	FString UseLabel(ELMItem K)
	{
		switch (K)
		{
		case ELMItem::Battery: return TEXT("بدّل البطارية");
		case ELMItem::Medkit: return TEXT("عالج نفسك");
		case ELMItem::Flare: return TEXT("أشعل الشعلة");
		default: return TEXT("");
		}
	}
	FString PartName(uint8 Part)
	{
		switch (Part)
		{
		case LMPart::CarBattery: return TEXT("بطارية السيارة");
		case LMPart::Fuse: return TEXT("الفيوز");
		case LMPart::Fuel: return TEXT("الوقود");
		case LMPart::EnginePart: return TEXT("سير المحرك");
		default: return TEXT("");
		}
	}
	FString CharName(FName C)
	{
		if (C == "survivor1") return TEXT("سارة");
		if (C == "survivor2") return TEXT("فهد");
		if (C == "survivor3") return TEXT("خالد");
		if (C == "survivor8") return TEXT("نورة");
		return C.ToString();
	}
	bool IsMale(FName C) { return C == "survivor2" || C == "survivor3"; }
	FString PhaseText(int32 P)
	{
		switch (P)
		{
		case 1: return TEXT("سوق السيارة… الطريق طويل والوقت متأخر.");
		case 2: return TEXT("السيارة خربت. دوّروا على مساعدة — فيه بيت قديم شرق الطريق.");
		case 3: return TEXT("محطة الوقود جنوب الطريق: وقود، عدّة، كهرباء وجهاز لاسلكي.");
		case 4: return TEXT("الطريق مسكّر بحاجز. افتحوه من غرفة التحكم في نفق الصيانة.");
		case 5: return TEXT("ارجعوا للسيارة، ركّبوا القطع وشغّلوها… واهربوا.");
		default: return TEXT("");
		}
	}
	FString EndingTitle(ELMEnding E)
	{
		switch (E)
		{
		case ELMEnding::Escape: return TEXT("نجوتم");
		case ELMEnding::Lost: return TEXT("ضايعين");
		case ELMEnding::Loop: return TEXT("الحلقة");
		case ELMEnding::Secret: return TEXT("ما كان إنسان");
		case ELMEnding::Fail: return TEXT("الطريق الأخير");
		default: return TEXT("");
		}
	}
	FString EndingStory(ELMEnding E)
	{
		switch (E)
		{
		case ELMEnding::Escape: return TEXT("الحاجز خلفكم والفجر يطلع قدامكم… ولأول مرة الليلة، ما في شي في المراية.");
		case ELMEnding::Lost: return TEXT("هربتم… بس مو كلكم. في المراية الخلفية كان واقف على الطريق، ومعه أحد يلوّح لكم.");
		case ELMEnding::Loop: return TEXT("سقتوا ساعة كاملة. اللوحة على اليمين: «المدينة ٤٢ كم». نفس اللوحة. نفس الطريق. الساعة ٢:١٧.");
		case ELMEnding::Secret: return TEXT("بطاقة الحارس في يدكم: سالم العتيبي — توفي ١٩٩٤. الصوت اللي كلّمكم في اللاسلكي… ما كان صوت إنسان. والحين يعرف أصواتكم كلها.");
		case ELMEnding::Fail: return TEXT("الغابة هادية من جديد. السيارة واقفة على جنب الطريق، أبوابها مفتوحة… والراديو شغّال.");
		default: return TEXT("");
		}
	}
}
