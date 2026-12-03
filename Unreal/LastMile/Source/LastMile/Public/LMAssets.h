// LAST MILE — the imported assets (made by Scripts/setup_assets.py from RawAssets/): meshes,
// characters, animations, textures, sounds, music and the master materials, plus helpers to play
// sounds with the game's distance behaviour and to make surface materials.
#pragma once

#include "CoreMinimal.h"

class USoundBase;
class UTexture2D;
class UStaticMesh;
class USkeletalMesh;
class UAnimSequence;
class UMaterialInterface;
class UMaterialInstanceDynamic;
class UAudioComponent;
class USceneComponent;
class USoundAttenuation;

namespace LMA
{
	// Scripts/setup_assets.py bakes every imported mesh to face +X (Unreal's forward); if a model
	// ever comes in turned, these are the only places to correct it.
	constexpr float CharYaw = 0.f;
	constexpr float CarYaw = 0.f;

	USoundBase* Sound(FName N);
	UTexture2D* Tex(FName N);
	UStaticMesh* Mesh(FName N);            // /Game/LM/Props/SM_<n>
	USkeletalMesh* Character(FName Char);  // /Game/LM/Characters/SK_<char>
	UAnimSequence* Anim(FName N);          // /Game/LM/Anims/A_<n>
	UMaterialInterface* Master(FName N);   // /Game/LM/Materials/M_LM_<n>

	// A surface: one of the texture sets (Concrete, Plaster, Wallpaper, WoodFloor, Siding, Tiles, Metal,
	// Rust, Roof, Fabric, Mattress, Asphalt, Rug, Bark, Litter, Soil, Stone) tinted. Cached by key.
	UMaterialInterface* Surface(FName Set, FLinearColor Tint = FLinearColor::White, float Rough = 1.f, float Metal = 0.f);
	UMaterialInterface* Painted(FLinearColor C, float Rough = 0.6f, float Metal = 0.f);   // a flat colour over the metal grain
	UMaterialInterface* Glow(FLinearColor C, float Strength);                              // unlit emissive
	UMaterialInterface* Glass(float Opacity, FLinearColor Tint);
	UMaterialInterface* Foliage(FLinearColor Tint);
	UMaterialInterface* Ground();
	void SetWet(float W);                  // the rain night: every surface glossier

	USoundAttenuation* Atten(float MaxDistM);
	void Play2D(const UObject* WCO, FName Sound, float Vol = 1.f, float Pitch = 1.f);
	UAudioComponent* Play3D(const UObject* WCO, FName Sound, const FVector& At, float Vol = 1.f, float Pitch = 1.f, float MaxDistM = 40.f);
	UAudioComponent* Loop(USceneComponent* Attach, FName Sound, float Vol = 1.f, float MaxDistM = 30.f, bool b2D = false);
	float DB(float Db);
}
