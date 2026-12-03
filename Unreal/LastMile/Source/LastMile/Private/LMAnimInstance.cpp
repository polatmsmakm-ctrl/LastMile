#include "LMAnimInstance.h"
#include "LMAssets.h"
#include "Animation/AnimSequence.h"
#include "Animation/AnimationPoseData.h"
#include "AnimationRuntime.h"
#include "BonePose.h"

static const TSet<FName>& OnceAnims()
{
	static TSet<FName> S = { "hit", "attack", "standup", "fall" };
	return S;
}

void ULMAnimInstance::Play(FName Anim, float Rate, float BlendTime)
{
	if (Anim == CurName && !bHasPending) return;
	Pending = Anim;
	PendingRate = Rate;
	PendingBlend = BlendTime;
	bHasPending = true;
	CurName = Anim;
}

FAnimInstanceProxy* ULMAnimInstance::CreateAnimInstanceProxy() { return new FLMAnimProxy(this); }
void ULMAnimInstance::DestroyAnimInstanceProxy(FAnimInstanceProxy* InProxy) { delete InProxy; }

void ULMAnimInstance::NativeUpdateAnimation(float Dt)
{
	Super::NativeUpdateAnimation(Dt);
	FLMAnimProxy& P = GetProxyOnGameThread<FLMAnimProxy>();
	if (bHasPending)
	{
		bHasPending = false;
		UAnimSequence* Seq = LMA::Anim(Pending);
		if (!Seq && Pending == "injured_walk") Seq = LMA::Anim("walk");
		if (!Seq && Pending == "sprint") Seq = LMA::Anim("run");
		if (Seq)
		{
			P.Prev = P.Cur;
			P.Cur.Seq = Seq;
			P.Cur.Time = 0.f;
			P.Cur.Rate = PendingRate;
			P.Cur.bLoop = !OnceAnims().Contains(Pending);
			P.BlendTime = FMath::Max(PendingBlend, 0.01f);
			P.Blend = P.Prev.Seq ? 0.f : 1.f;
		}
	}
	else if (P.Cur.Seq) P.Cur.Rate = PendingRate;
	P.bCreature = bCreature;
	P.Tilt = Tilt;
	P.Agitated = Agitated;
	// the creature's small wrong movements
	TwitchT -= Dt;
	if (TwitchT <= 0.f)
	{
		TwitchT = FMath::FRandRange(0.6f, 3.5f) * (Agitated > 0.5f ? 0.4f : 1.f);
		Twitch = FMath::FRandRange(0.25f, 0.6f);
		const int32 K = FMath::RandRange(0, 2);
		TwitchAxis = K == 0 ? FVector::ForwardVector : (K == 1 ? FVector::RightVector : FVector::UpVector);
	}
	Twitch = FMath::FInterpConstantTo(Twitch, 0.f, Dt, 6.f);
	P.Twitch = Twitch;
	P.TwitchAxis = TwitchAxis;
}

void FLMAnimProxy::PreUpdate(UAnimInstance* InAnimInstance, float Dt)
{
	FAnimInstanceProxy::PreUpdate(InAnimInstance, Dt);
	T += Dt;
	auto Advance = [Dt](FLMClip& C)
	{
		if (!C.Seq) return;
		const float Len = C.Seq->GetPlayLength();
		C.Time += Dt * C.Rate;
		if (C.bLoop && Len > 0.f) C.Time = FMath::Fmod(C.Time, Len);
		else C.Time = FMath::Min(C.Time, Len);
	};
	Advance(Cur);
	Advance(Prev);
	Blend = FMath::Min(1.f, Blend + Dt / BlendTime);
	if (Blend >= 1.f) Prev.Seq = nullptr;
}

bool FLMAnimProxy::Evaluate(FPoseContext& Output)
{
	if (!Cur.Seq)
	{
		Output.ResetToRefPose();
		return true;
	}
	{
		FAnimationPoseData Data(Output);
		Cur.Seq->GetAnimationPose(Data, FAnimExtractContext(double(Cur.Time), false));
	}
	if (Prev.Seq && Blend < 1.f)
	{
		FPoseContext Old(this);
		{
			FAnimationPoseData OldData(Old);
			Prev.Seq->GetAnimationPose(OldData, FAnimExtractContext(double(Prev.Time), false));
		}
		FPoseContext Mixed(this);
		{
			FAnimationPoseData A(Old), B(Output), O(Mixed);
			FAnimationRuntime::BlendTwoPosesTogether(A, B, 1.f - Blend, O);
		}
		Output.Pose.CopyBonesFrom(Mixed.Pose);
		Output.Curve.CopyFrom(Mixed.Curve);
	}
	// keep this mesh's own proportions: bone lengths from its reference pose, rotations from the clip.
	// The hips keep only the clip's up/down bob (in place: no drifting off the capsule).
	const FBoneContainer& BC = Output.Pose.GetBoneContainer();
	const FReferenceSkeleton& RS = BC.GetReferenceSkeleton();
	for (FCompactPoseBoneIndex I : Output.Pose.ForEachBoneIndex())
	{
		const int32 MeshIndex = BC.MakeMeshPoseIndex(I).GetInt();
		const FName Name = RS.GetBoneName(MeshIndex);
		const FTransform& Ref = Output.Pose.GetRefPose(I);
		FTransform& Bone = Output.Pose[I];
		if (Name == "mixamorig_Hips")
		{
			const FVector Up = Ref.GetTranslation().GetSafeNormal();
			const FVector D = Bone.GetTranslation() - Ref.GetTranslation();
			Bone.SetTranslation(Ref.GetTranslation() + Up * FVector::DotProduct(D, Up));
			continue;
		}
		if (MeshIndex == 0) { Bone.SetTranslation(Ref.GetTranslation()); continue; }
		float K = 1.f;
		if (bCreature)
		{
			// the Wanderer: longer forearms and shins, a long neck, long fingers
			const FString S = Name.ToString();
			if (S.EndsWith(TEXT("ForeArm"))) K = 1.45f;
			else if (S.EndsWith(TEXT("Hand"))) K = 1.55f;
			else if (S.EndsWith(TEXT("Leg")) && !S.Contains(TEXT("Up"))) K = 1.22f;
			else if (S.EndsWith(TEXT("Foot"))) K = 1.3f;
			else if (S.EndsWith(TEXT("Neck"))) K = 1.2f;
			else if (S.EndsWith(TEXT("Head"))) K = 1.7f;
			else if (S.Contains(TEXT("Index")) || S.Contains(TEXT("Middle")) || S.Contains(TEXT("Ring")) || S.Contains(TEXT("Pinky")) || S.Contains(TEXT("Thumb"))) K = 1.7f;
		}
		Bone.SetTranslation(Ref.GetTranslation() * K);
		if (bCreature)
		{
			// a hunch, the head too far over, twitches
			if (Name == "mixamorig_Spine1" || Name == "mixamorig_Spine2")
				Bone.SetRotation(FQuat(FVector::RightVector, 0.14f) * Bone.GetRotation());
			else if (Name == "mixamorig_Head")
			{
				const float Lean = 0.35f + 0.45f * Tilt + FMath::Sin(T * 0.7f) * 0.05f;
				Bone.SetRotation(FQuat(FVector::ForwardVector, Lean) * FQuat(TwitchAxis, Twitch * (1.f + Agitated)) * Bone.GetRotation());
			}
		}
	}
	return true;
}
