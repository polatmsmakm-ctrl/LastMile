// LAST MILE — builds static meshes at runtime from boxes, cylinders, cones and triangles.
// Every building is batched: all its pieces of one material become one mesh section, so a whole
// house is a handful of draw calls instead of hundreds (the interiors' optimisation).
#pragma once

#include "CoreMinimal.h"

class UStaticMesh;
class UMaterialInterface;
class UProceduralMeshComponent;

struct FLMMeshVert
{
	FVector P;
	FVector N;
	FVector T;
	FVector2D UV;
	FColor C = FColor::White;
};

struct FLMMeshSection
{
	TArray<FLMMeshVert> V;
	TArray<int32> I;
};

struct LASTMILE_API FLMMeshBuilder
{
	// one section per material slot
	TArray<FLMMeshSection> Sections;
	// world-space texture tiling: one texture repeat every `Tile` metres (per slot, default 1 m)
	TArray<float> Tile;

	FLMMeshBuilder(int32 NumSlots = 1);
	FLMMeshSection& Sec(int32 Slot);
	int32 NumVerts() const;
	bool IsEmpty() const;

	void AddTri(int32 Slot, const FLMMeshVert& A, const FLMMeshVert& B, const FLMMeshVert& C, const FVector& FaceN);
	void AddQuad(int32 Slot, const FVector& P0, const FVector& P1, const FVector& P2, const FVector& P3, const FVector& N,
		const FColor& Col = FColor::White, bool bWorldUV = true, FVector2D UV0 = FVector2D(0, 0), FVector2D UV1 = FVector2D(1, 1));
	// size in cm, xf places the box centre
	void AddBox(int32 Slot, const FTransform& Xf, const FVector& Size, const FColor& Col = FColor::White);
	void AddCylinder(int32 Slot, const FTransform& Xf, float RBottom, float RTop, float Height, int32 Segs = 10,
		bool bCaps = true, const FColor& Col = FColor::White, float SwayFromZ = -1.f);
	void AddSphere(int32 Slot, const FTransform& Xf, float R, int32 Lat = 6, int32 Lon = 10, const FColor& Col = FColor::White);
	void Append(const FLMMeshBuilder& O, const FTransform& Xf);

	UStaticMesh* BuildStaticMesh(UObject* Outer, const TArray<UMaterialInterface*>& Mats, FName Name = NAME_None) const;
	void BuildInto(UProceduralMeshComponent* PMC, const TArray<UMaterialInterface*>& Mats, bool bCollision) const;

	// Unreal's front faces: set from the first render on the PC (see LMMeshBuilder.cpp)
	static bool bFlipWinding;
};
