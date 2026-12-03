#include "LMAssets.h"
#include "Sound/SoundBase.h"
#include "Sound/SoundWave.h"
#include "Sound/SoundAttenuation.h"
#include "Components/AudioComponent.h"
#include "Engine/Texture2D.h"
#include "Engine/StaticMesh.h"
#include "Engine/SkeletalMesh.h"
#include "Animation/AnimSequence.h"
#include "Materials/MaterialInterface.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Kismet/GameplayStatics.h"
#include "UObject/StrongObjectPtr.h"

namespace
{
	TMap<FString, TStrongObjectPtr<UObject>>& Cache()
	{
		static TMap<FString, TStrongObjectPtr<UObject>> C;
		return C;
	}
	template <typename T>
	T* LoadCached(const FString& Path)
	{
		if (TStrongObjectPtr<UObject>* Found = Cache().Find(Path)) return Cast<T>(Found->Get());
		T* Obj = LoadObject<T>(nullptr, *Path, nullptr, LOAD_NoWarn | LOAD_Quiet);
		Cache().Add(Path, TStrongObjectPtr<UObject>(Obj));
		return Obj;
	}
	FString AssetPath(const FString& Dir, const FString& Name) { return FString::Printf(TEXT("/Game/LM/%s/%s.%s"), *Dir, *Name, *Name); }
	TArray<TStrongObjectPtr<UMaterialInstanceDynamic>>& AllSurfaces()
	{
		static TArray<TStrongObjectPtr<UMaterialInstanceDynamic>> A;
		return A;
	}
	float GWet = 0.f;
}

namespace LMA
{
	float DB(float Db) { return FMath::Pow(10.f, Db / 20.f); }

	USoundBase* Sound(FName N) { return LoadCached<USoundBase>(AssetPath(TEXT("Sounds"), N.ToString())); }
	UTexture2D* Tex(FName N) { return LoadCached<UTexture2D>(AssetPath(TEXT("Textures"), N.ToString())); }
	UStaticMesh* Mesh(FName N) { return LoadCached<UStaticMesh>(AssetPath(TEXT("Props"), TEXT("SM_") + N.ToString())); }
	USkeletalMesh* Character(FName C) { return LoadCached<USkeletalMesh>(AssetPath(TEXT("Characters"), TEXT("SK_") + C.ToString())); }
	UAnimSequence* Anim(FName N) { return LoadCached<UAnimSequence>(AssetPath(TEXT("Anims"), TEXT("A_") + N.ToString())); }
	UMaterialInterface* Master(FName N) { return LoadCached<UMaterialInterface>(AssetPath(TEXT("Materials"), TEXT("M_LM_") + N.ToString())); }

	static UMaterialInstanceDynamic* MakeMID(UMaterialInterface* Parent, const FString& Key)
	{
		if (!Parent) return nullptr;
		if (TStrongObjectPtr<UObject>* Found = Cache().Find(Key)) return Cast<UMaterialInstanceDynamic>(Found->Get());
		UMaterialInstanceDynamic* M = UMaterialInstanceDynamic::Create(Parent, GetTransientPackage());
		Cache().Add(Key, TStrongObjectPtr<UObject>(M));
		return M;
	}

	UMaterialInterface* Surface(FName Set, FLinearColor Tint, float Rough, float Metal)
	{
		const FString Key = FString::Printf(TEXT("S|%s|%s|%.2f|%.2f"), *Set.ToString(), *Tint.ToString(), Rough, Metal);
		if (TStrongObjectPtr<UObject>* Found = Cache().Find(Key)) return Cast<UMaterialInterface>(Found->Get());
		UMaterialInstanceDynamic* M = MakeMID(Master("Surface"), Key);
		if (!M) return nullptr;
		const FString S = Set.ToString();
		if (UTexture2D* D = Tex(*FString::Printf(TEXT("T_%s_D"), *S))) M->SetTextureParameterValue("BaseTex", D);
		if (UTexture2D* Nm = Tex(*FString::Printf(TEXT("T_%s_N"), *S))) M->SetTextureParameterValue("NormalTex", Nm);
		if (UTexture2D* R = Tex(*FString::Printf(TEXT("T_%s_R"), *S))) M->SetTextureParameterValue("RoughTex", R);
		M->SetVectorParameterValue("Tint", Tint);
		M->SetScalarParameterValue("RoughMul", Rough);
		M->SetScalarParameterValue("Metal", Metal);
		M->SetScalarParameterValue("Wet", GWet);
		AllSurfaces().Add(TStrongObjectPtr<UMaterialInstanceDynamic>(M));
		return M;
	}

	UMaterialInterface* Painted(FLinearColor C, float Rough, float Metal)
	{
		return Surface("Metal", C * 2.2f, Rough / 0.5f, Metal);
	}

	UMaterialInterface* Glow(FLinearColor C, float Strength)
	{
		const FString Key = FString::Printf(TEXT("G|%s|%.2f"), *C.ToString(), Strength);
		UMaterialInstanceDynamic* M = MakeMID(Master("Glow"), Key);
		if (M) { M->SetVectorParameterValue("Color", C); M->SetScalarParameterValue("Strength", Strength); }
		return M;
	}

	UMaterialInterface* Glass(float Opacity, FLinearColor Tint)
	{
		const FString Key = FString::Printf(TEXT("Gl|%.2f|%s"), Opacity, *Tint.ToString());
		UMaterialInstanceDynamic* M = MakeMID(Master("Glass"), Key);
		if (M) { M->SetScalarParameterValue("Opacity", Opacity); M->SetVectorParameterValue("Tint", Tint); }
		return M;
	}

	UMaterialInterface* Foliage(FLinearColor Tint)
	{
		const FString Key = FString::Printf(TEXT("F|%s"), *Tint.ToString());
		UMaterialInstanceDynamic* M = MakeMID(Master("Foliage"), Key);
		if (M) M->SetVectorParameterValue("Tint", Tint);
		return M;
	}

	UMaterialInterface* Ground()
	{
		UMaterialInstanceDynamic* M = MakeMID(Master("Ground"), TEXT("Ground"));
		if (M && !AllSurfaces().ContainsByPredicate([M](const TStrongObjectPtr<UMaterialInstanceDynamic>& P) { return P.Get() == M; }))
			AllSurfaces().Add(TStrongObjectPtr<UMaterialInstanceDynamic>(M));
		return M;
	}

	void SetWet(float W)
	{
		GWet = W;
		for (const TStrongObjectPtr<UMaterialInstanceDynamic>& M : AllSurfaces())
			if (M.IsValid()) M->SetScalarParameterValue("Wet", W);
	}

	USoundAttenuation* Atten(float MaxDistM)
	{
		const FString Key = FString::Printf(TEXT("A|%d"), FMath::RoundToInt(MaxDistM));
		if (TStrongObjectPtr<UObject>* Found = Cache().Find(Key)) return Cast<USoundAttenuation>(Found->Get());
		USoundAttenuation* A = NewObject<USoundAttenuation>(GetTransientPackage());
		FSoundAttenuationSettings& S = A->Attenuation;
		S.bAttenuate = true;
		S.bSpatialize = true;
		S.AttenuationShape = EAttenuationShape::Sphere;
		S.DistanceAlgorithm = EAttenuationDistanceModel::NaturalSound;
		S.AttenuationShapeExtents = FVector(FMath::Clamp(MaxDistM * 4.f, 150.f, 900.f), 0, 0);
		S.FalloffDistance = MaxDistM * 100.f;
		S.dBAttenuationAtMax = -60.f;
		S.bAttenuateWithLPF = true;          // a sound behind the trees 40 m away is dull
		S.LPFRadiusMin = 600.f;
		S.LPFRadiusMax = MaxDistM * 100.f;
		S.LPFFrequencyAtMin = 20000.f;
		S.LPFFrequencyAtMax = 2500.f;
		S.bEnableOcclusion = MaxDistM > 15.f;  // walls and hills muffle it
		S.OcclusionLowPassFilterFrequency = 1800.f;
		S.OcclusionVolumeAttenuation = 0.5f;
		S.OcclusionInterpolationTime = 0.2f;
		S.SpatializationAlgorithm = ESoundSpatializationAlgorithm::SPATIALIZATION_HRTF;
		Cache().Add(Key, TStrongObjectPtr<UObject>(A));
		return A;
	}

	void Play2D(const UObject* WCO, FName N, float Vol, float Pitch)
	{
		if (USoundBase* S = Sound(N)) UGameplayStatics::PlaySound2D(WCO, S, Vol, Pitch);
	}

	UAudioComponent* Play3D(const UObject* WCO, FName N, const FVector& At, float Vol, float Pitch, float MaxDistM)
	{
		USoundBase* S = Sound(N);
		if (!S) return nullptr;
		return UGameplayStatics::SpawnSoundAtLocation(WCO, S, At, FRotator::ZeroRotator, Vol, Pitch, 0.f, Atten(MaxDistM));
	}

	UAudioComponent* Loop(USceneComponent* Attach, FName N, float Vol, float MaxDistM, bool b2D)
	{
		USoundBase* S = Sound(N);
		if (!S || !Attach) return nullptr;
		UAudioComponent* A = NewObject<UAudioComponent>(Attach->GetOwner());
		A->SetSound(S);
		A->bAutoActivate = false;
		A->bAllowSpatialization = !b2D;
		if (b2D) A->bIsUISound = false;
		else A->AttenuationSettings = Atten(MaxDistM);
		A->SetupAttachment(Attach);
		A->RegisterComponent();
		A->SetVolumeMultiplier(Vol);
		return A;
	}
}
