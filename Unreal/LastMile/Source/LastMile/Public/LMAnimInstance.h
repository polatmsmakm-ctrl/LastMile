// LAST MILE — animation without an Animation Blueprint: plays the imported Mixamo clips with a
// crossfade, keeps each character's own bone lengths (only rotations come from the clip, the hips
// keep their bob), and — for the Wanderer — stretches its limbs and twists its head and neck.
#pragma once

#include "CoreMinimal.h"
#include "Animation/AnimInstance.h"
#include "Animation/AnimInstanceProxy.h"
#include "LMAnimInstance.generated.h"

class UAnimSequence;

struct FLMClip
{
	UAnimSequence* Seq = nullptr;
	float Time = 0.f;
	float Rate = 1.f;
	bool bLoop = true;
};

struct FLMAnimProxy : public FAnimInstanceProxy
{
	FLMAnimProxy() {}
	FLMAnimProxy(UAnimInstance* In) : FAnimInstanceProxy(In) {}
	virtual void PreUpdate(UAnimInstance* InAnimInstance, float DeltaSeconds) override;
	virtual bool Evaluate(FPoseContext& Output) override;

	FLMClip Cur, Prev;
	float Blend = 1.f;          // 0 -> 1 from Prev to Cur
	float BlendTime = 0.25f;
	bool bCreature = false;
	float Tilt = 0.f;           // the head's lean (creature)
	float Twitch = 0.f;
	FVector TwitchAxis = FVector::RightVector;
	float Agitated = 0.f;
	float T = 0.f;
};

UCLASS(Transient, NotBlueprintable)
class LASTMILE_API ULMAnimInstance : public UAnimInstance
{
	GENERATED_BODY()
public:
	void Play(FName Anim, float Rate = 1.f, float BlendTime = 0.25f);
	FName Current() const { return CurName; }
	bool bCreature = false;
	float Tilt = 0.f;
	float Agitated = 0.f;

protected:
	virtual FAnimInstanceProxy* CreateAnimInstanceProxy() override;
	virtual void DestroyAnimInstanceProxy(FAnimInstanceProxy* InProxy) override;
	virtual void NativeUpdateAnimation(float DeltaSeconds) override;

private:
	FName CurName;
	FName Pending;
	float PendingRate = 1.f;
	float PendingBlend = 0.25f;
	bool bHasPending = false;
	float TwitchT = 0.f;
	float Twitch = 0.f;
	FVector TwitchAxis = FVector::RightVector;
};
