#include "LMMeshBuilder.h"
#include "Engine/StaticMesh.h"
#include "MeshDescription.h"
#include "StaticMeshAttributes.h"
#include "ProceduralMeshComponent.h"
#include "Materials/MaterialInterface.h"

// Unreal draws a triangle's front when its corners run clockwise as seen from the front. With
// Unreal's left-handed axes that is when Cross(B - A, C - A) points along the face normal.
bool FLMMeshBuilder::bFlipWinding = false;

FLMMeshBuilder::FLMMeshBuilder(int32 NumSlots)
{
	Sections.SetNum(FMath::Max(1, NumSlots));
	Tile.Init(1.f, FMath::Max(1, NumSlots));
}

FLMMeshSection& FLMMeshBuilder::Sec(int32 Slot)
{
	if (Slot >= Sections.Num())
	{
		Sections.SetNum(Slot + 1);
		const int32 Old = Tile.Num();
		Tile.SetNum(Slot + 1);
		for (int32 i = Old; i < Tile.Num(); ++i) Tile[i] = 1.f;
	}
	return Sections[Slot];
}

int32 FLMMeshBuilder::NumVerts() const
{
	int32 N = 0;
	for (const FLMMeshSection& S : Sections) N += S.V.Num();
	return N;
}

bool FLMMeshBuilder::IsEmpty() const { return NumVerts() == 0; }

void FLMMeshBuilder::AddTri(int32 Slot, const FLMMeshVert& A, const FLMMeshVert& B, const FLMMeshVert& C, const FVector& FaceN)
{
	FLMMeshSection& S = Sec(Slot);
	const int32 Base = S.V.Num();
	S.V.Add(A); S.V.Add(B); S.V.Add(C);
	const FVector Cross = FVector::CrossProduct(B.P - A.P, C.P - A.P);
	bool bFront = FVector::DotProduct(Cross, FaceN) > 0.f;
	if (bFlipWinding) bFront = !bFront;
	if (bFront) { S.I.Add(Base); S.I.Add(Base + 1); S.I.Add(Base + 2); }
	else { S.I.Add(Base); S.I.Add(Base + 2); S.I.Add(Base + 1); }
}

static FVector AnyTangent(const FVector& N)
{
	const FVector Up = FMath::Abs(N.Z) < 0.9f ? FVector::UpVector : FVector::ForwardVector;
	return FVector::CrossProduct(Up, N).GetSafeNormal();
}

void FLMMeshBuilder::AddQuad(int32 Slot, const FVector& P0, const FVector& P1, const FVector& P2, const FVector& P3, const FVector& N,
	const FColor& Col, bool bWorldUV, FVector2D UV0, FVector2D UV1)
{
	Sec(Slot);
	const FVector Nn = N.GetSafeNormal();
	const FVector T = (P1 - P0).GetSafeNormal();
	const FVector Bt = FVector::CrossProduct(Nn, T).GetSafeNormal();
	const float Scale = 1.f / (100.f * FMath::Max(Tile[Slot], 0.01f));
	auto UVOf = [&](const FVector& P, FVector2D Fallback) -> FVector2D
	{
		if (!bWorldUV) return Fallback;
		return FVector2D(FVector::DotProduct(P, T), FVector::DotProduct(P, Bt)) * Scale;
	};
	FLMMeshVert V[4];
	const FVector Ps[4] = { P0, P1, P2, P3 };
	const FVector2D Fb[4] = { UV0, FVector2D(UV1.X, UV0.Y), UV1, FVector2D(UV0.X, UV1.Y) };
	for (int32 k = 0; k < 4; ++k)
	{
		V[k].P = Ps[k]; V[k].N = Nn; V[k].T = T; V[k].UV = UVOf(Ps[k], Fb[k]); V[k].C = Col;
	}
	AddTri(Slot, V[0], V[1], V[2], Nn);
	AddTri(Slot, V[0], V[2], V[3], Nn);
}

void FLMMeshBuilder::AddBox(int32 Slot, const FTransform& Xf, const FVector& Size, const FColor& Col)
{
	const FVector H = Size * 0.5f;
	const FVector C[8] = {
		FVector(-H.X, -H.Y, -H.Z), FVector(H.X, -H.Y, -H.Z), FVector(H.X, H.Y, -H.Z), FVector(-H.X, H.Y, -H.Z),
		FVector(-H.X, -H.Y, H.Z), FVector(H.X, -H.Y, H.Z), FVector(H.X, H.Y, H.Z), FVector(-H.X, H.Y, H.Z) };
	FVector W[8];
	for (int32 i = 0; i < 8; ++i) W[i] = Xf.TransformPosition(C[i]);
	const FQuat R = Xf.GetRotation();
	struct F { int32 a, b, c, d; FVector n; };
	const F Faces[6] = {
		{ 4, 5, 6, 7, FVector(0, 0, 1) }, { 3, 2, 1, 0, FVector(0, 0, -1) },
		{ 0, 1, 5, 4, FVector(0, -1, 0) }, { 2, 3, 7, 6, FVector(0, 1, 0) },
		{ 1, 2, 6, 5, FVector(1, 0, 0) }, { 3, 0, 4, 7, FVector(-1, 0, 0) } };
	for (const F& f : Faces)
		AddQuad(Slot, W[f.a], W[f.b], W[f.c], W[f.d], R.RotateVector(f.n), Col);
}

void FLMMeshBuilder::AddCylinder(int32 Slot, const FTransform& Xf, float RBottom, float RTop, float Height, int32 Segs,
	bool bCaps, const FColor& Col, float SwayFromZ)
{
	FLMMeshSection& S = Sec(Slot);
	const float Scale = 1.f / (100.f * FMath::Max(Tile[Slot], 0.01f));
	const float Circ = 2.f * PI * FMath::Max(RBottom, RTop);
	for (int32 i = 0; i < Segs; ++i)
	{
		const float A0 = 2.f * PI * i / Segs;
		const float A1 = 2.f * PI * (i + 1) / Segs;
		auto Ring = [&](float A, float R, float Z) { return FVector(FMath::Cos(A) * R, FMath::Sin(A) * R, Z); };
		const FVector L0 = Ring(A0, RBottom, 0.f), L1 = Ring(A1, RBottom, 0.f), U0 = Ring(A0, RTop, Height), U1 = Ring(A1, RTop, Height);
		const float Slope = (RBottom - RTop) / FMath::Max(Height, 1.f);
		auto Nm = [&](float A) { return Xf.GetRotation().RotateVector(FVector(FMath::Cos(A), FMath::Sin(A), Slope).GetSafeNormal()); };
		auto Mk = [&](const FVector& P, float A, float U, float V) {
			FLMMeshVert Vx;
			Vx.P = Xf.TransformPosition(P);
			Vx.N = Nm(A);
			Vx.T = Xf.GetRotation().RotateVector(FVector(-FMath::Sin(A), FMath::Cos(A), 0));
			Vx.UV = FVector2D(U * Circ * Scale, V * Scale);
			Vx.C = Col;
			if (SwayFromZ >= 0.f) Vx.C.R = (uint8)FMath::Clamp(FMath::Max(P.Z - SwayFromZ, 0.f) / 15.f, 0.f, 255.f);
			return Vx;
		};
		const float Am = (A0 + A1) * 0.5f;
		const FLMMeshVert a = Mk(L0, A0, float(i) / Segs, 0), b = Mk(L1, A1, float(i + 1) / Segs, 0);
		const FLMMeshVert c = Mk(U1, A1, float(i + 1) / Segs, Height), d = Mk(U0, A0, float(i) / Segs, Height);
		AddTri(Slot, a, b, c, Nm(Am));
		AddTri(Slot, a, c, d, Nm(Am));
		if (bCaps)
		{
			if (RTop > 0.1f)
			{
				FLMMeshVert t0 = Mk(FVector(0, 0, Height), A0, 0.5f, 0), t1 = d, t2 = c;
				const FVector Up = Xf.GetRotation().RotateVector(FVector::UpVector);
				t0.N = t1.N = t2.N = Up;
				AddTri(Slot, t0, t1, t2, Up);
			}
			if (RBottom > 0.1f)
			{
				FLMMeshVert t0 = Mk(FVector::ZeroVector, A0, 0.5f, 0), t1 = a, t2 = b;
				const FVector Dn = Xf.GetRotation().RotateVector(-FVector::UpVector);
				t0.N = t1.N = t2.N = Dn;
				AddTri(Slot, t0, t2, t1, Dn);
			}
		}
	}
	(void)S;
}

void FLMMeshBuilder::AddSphere(int32 Slot, const FTransform& Xf, float R, int32 Lat, int32 Lon, const FColor& Col)
{
	auto P = [&](int32 la, int32 lo) {
		const float Th = PI * la / Lat;
		const float Ph = 2.f * PI * lo / Lon;
		return FVector(FMath::Sin(Th) * FMath::Cos(Ph), FMath::Sin(Th) * FMath::Sin(Ph), FMath::Cos(Th));
	};
	for (int32 la = 0; la < Lat; ++la)
		for (int32 lo = 0; lo < Lon; ++lo)
		{
			const FVector n[4] = { P(la, lo), P(la, lo + 1), P(la + 1, lo + 1), P(la + 1, lo) };
			FLMMeshVert V[4];
			for (int32 k = 0; k < 4; ++k)
			{
				V[k].P = Xf.TransformPosition(n[k] * R);
				V[k].N = Xf.GetRotation().RotateVector(n[k]);
				V[k].T = AnyTangent(V[k].N);
				V[k].UV = FVector2D(float(lo + (k == 1 || k == 2)) / Lon, float(la + (k >= 2)) / Lat);
				V[k].C = Col;
			}
			const FVector Fn = (V[0].N + V[2].N).GetSafeNormal();
			AddTri(Slot, V[0], V[1], V[2], Fn);
			AddTri(Slot, V[0], V[2], V[3], Fn);
		}
}

void FLMMeshBuilder::Append(const FLMMeshBuilder& O, const FTransform& Xf)
{
	for (int32 s = 0; s < O.Sections.Num(); ++s)
	{
		FLMMeshSection& D = Sec(s);
		const int32 Base = D.V.Num();
		for (const FLMMeshVert& V : O.Sections[s].V)
		{
			FLMMeshVert W = V;
			W.P = Xf.TransformPosition(V.P);
			W.N = Xf.GetRotation().RotateVector(V.N);
			W.T = Xf.GetRotation().RotateVector(V.T);
			D.V.Add(W);
		}
		for (int32 i : O.Sections[s].I) D.I.Add(Base + i);
	}
}

UStaticMesh* FLMMeshBuilder::BuildStaticMesh(UObject* Outer, const TArray<UMaterialInterface*>& Mats, FName Name) const
{
	FMeshDescription MD;
	FStaticMeshAttributes Attr(MD);
	Attr.Register();
	TVertexAttributesRef<FVector3f> Pos = Attr.GetVertexPositions();
	TVertexInstanceAttributesRef<FVector3f> Nrm = Attr.GetVertexInstanceNormals();
	TVertexInstanceAttributesRef<FVector3f> Tan = Attr.GetVertexInstanceTangents();
	TVertexInstanceAttributesRef<float> Sgn = Attr.GetVertexInstanceBinormalSigns();
	TVertexInstanceAttributesRef<FVector2f> UVs = Attr.GetVertexInstanceUVs();
	TVertexInstanceAttributesRef<FVector4f> Cols = Attr.GetVertexInstanceColors();
	TPolygonGroupAttributesRef<FName> Slots = Attr.GetPolygonGroupMaterialSlotNames();
	UStaticMesh* SM = NewObject<UStaticMesh>(Outer ? Outer : GetTransientPackage(), Name);
	for (int32 s = 0; s < Sections.Num(); ++s)
	{
		const FLMMeshSection& S = Sections[s];
		if (S.I.Num() == 0) continue;
		const FPolygonGroupID PG = MD.CreatePolygonGroup();
		const FName SlotName(*FString::Printf(TEXT("M%d"), s));
		Slots[PG] = SlotName;
		UMaterialInterface* M = Mats.IsValidIndex(s) ? Mats[s] : nullptr;
		SM->GetStaticMaterials().Add(FStaticMaterial(M, SlotName, SlotName));
		TArray<FVertexInstanceID> VI;
		VI.SetNum(S.V.Num());
		for (int32 k = 0; k < S.V.Num(); ++k)
		{
			const FLMMeshVert& V = S.V[k];
			const FVertexID Vid = MD.CreateVertex();
			Pos[Vid] = FVector3f(V.P);
			const FVertexInstanceID Ii = MD.CreateVertexInstance(Vid);
			Nrm[Ii] = FVector3f(V.N);
			Tan[Ii] = FVector3f(V.T);
			Sgn[Ii] = 1.f;
			UVs.Set(Ii, 0, FVector2f(V.UV));
			Cols[Ii] = FVector4f(FLinearColor(V.C));
			VI[k] = Ii;
		}
		for (int32 t = 0; t + 2 < S.I.Num(); t += 3)
		{
			TArray<FVertexInstanceID, TFixedAllocator<3>> Tri;
			Tri.Add(VI[S.I[t]]); Tri.Add(VI[S.I[t + 1]]); Tri.Add(VI[S.I[t + 2]]);
			MD.CreateTriangle(PG, Tri);
		}
	}
	UStaticMesh::FBuildMeshDescriptionsParams Params;
	Params.bBuildSimpleCollision = false;
	Params.bFastBuild = true;
	TArray<const FMeshDescription*> List;
	List.Add(&MD);
	SM->BuildFromMeshDescriptions(List, Params);
	return SM;
}

void FLMMeshBuilder::BuildInto(UProceduralMeshComponent* PMC, const TArray<UMaterialInterface*>& Mats, bool bCollision) const
{
	if (!PMC) return;
	int32 Out = 0;
	for (int32 s = 0; s < Sections.Num(); ++s)
	{
		const FLMMeshSection& S = Sections[s];
		if (S.I.Num() == 0) continue;
		TArray<FVector> V; TArray<FVector> N; TArray<FVector2D> UV; TArray<FLinearColor> C; TArray<FProcMeshTangent> T;
		V.Reserve(S.V.Num()); N.Reserve(S.V.Num()); UV.Reserve(S.V.Num()); C.Reserve(S.V.Num()); T.Reserve(S.V.Num());
		for (const FLMMeshVert& Vx : S.V)
		{
			V.Add(Vx.P); N.Add(Vx.N); UV.Add(Vx.UV); C.Add(FLinearColor(Vx.C)); T.Add(FProcMeshTangent(Vx.T, false));
		}
		PMC->CreateMeshSection_LinearColor(Out, V, S.I, N, UV, C, T, bCollision);
		if (Mats.IsValidIndex(s) && Mats[s]) PMC->SetMaterial(Out, Mats[s]);
		++Out;
	}
}
