// LAST MILE — the places, inside and out. Every site is one batched mesh per material
// (a few draw calls for a whole furnished house), plain box colliders, and a few real lights.
#include "LMWorld.h"
#include "LMAssets.h"
#include "LMMeshBuilder.h"
#include "LMDoor.h"
#include "Components/StaticMeshComponent.h"
#include "Components/BoxComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SpotLightComponent.h"
#include "Components/TextRenderComponent.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Engine/StaticMesh.h"

static FVector M3(float X, float Y, float Z) { return FVector(X, Y, Z) * 100.f; }
static FVector4 Op(float C, float W, float Top = 2.1f, float Bottom = 0.f) { return FVector4(C, W, Top, Bottom); }

// ===================================================================== the house
namespace H { enum { Siding, Paper1, Paper2, Floor, Plaster, Tiles, DarkWood, Fabric, Mattress, Roof, Concrete, White, Black, Rug, Metal, Red, Green, Blue, Paper, Brick, N }; }

void ALMWorld::House()
{
	FLMMeshBuilder B(H::N);
	B.Tile[H::Siding] = 2.f; B.Tile[H::Floor] = 2.f; B.Tile[H::Tiles] = 1.6f; B.Tile[H::Rug] = 2.2f; B.Tile[H::Roof] = 2.f;
	const float Fy = 0.4f, Hh = 2.75f;
	const float X0 = HouseRect.Min.X, X1 = HouseRect.Max.X, Y0 = HouseRect.Min.Y, Y1 = HouseRect.Max.Y;
	const FVector2D C = HouseRect.GetCenter(), Sz = HouseRect.GetSize();
	// foundation, floors (planks; tiles in the kitchen and the bathroom), ceiling
	Box(B, H::Concrete, M3(C.X, C.Y, Fy * 0.5f), M3(Sz.X, Sz.Y, Fy), FRotator::ZeroRotator, "concrete");
	Box(B, H::Floor, M3(C.X, C.Y, Fy + 0.02f), M3(Sz.X - 0.1f, Sz.Y - 0.1f, 0.04f), FRotator::ZeroRotator, "wood");
	B.AddBox(H::Tiles, FTransform(M3(38.f, -16.5f, Fy + 0.045f)), M3(7.9f, 4.9f, 0.01f));
	B.AddBox(H::Tiles, FTransform(M3(47.f, -19.5f, Fy + 0.045f)), M3(5.9f, 2.9f, 0.01f));
	Box(B, H::Plaster, M3(C.X, C.Y, Fy + Hh + 0.05f), M3(Sz.X, Sz.Y, 0.1f), FRotator::ZeroRotator, "wood");
	// porch (steps, posts, railing, its own little roof)
	Box(B, H::Floor, M3(X0 - 1.5f, -20.f, 0.25f), M3(3.f, 8.f, 0.3f), FRotator::ZeroRotator, "wood");
	Box(B, H::Floor, M3(X0 - 3.4f, -22.5f, 0.12f), M3(0.8f, 2.f, 0.15f), FRotator::ZeroRotator, "wood");
	for (float Py : { -23.9f, -16.1f, -20.f }) Box(B, H::DarkWood, M3(X0 - 2.85f, Py, 1.6f), M3(0.14f, 0.14f, 2.6f), FRotator::ZeroRotator, "wood");
	for (float Py0 : { -23.9f, -20.f })
		B.AddBox(H::DarkWood, FTransform(M3(X0 - 2.85f, Py0 + 1.95f, 1.0f)), M3(0.08f, 3.9f, 0.08f));
	B.AddBox(H::Roof, FTransform(FRotator(0, 0, -8), M3(X0 - 1.4f, -20.f, 3.0f)), M3(3.4f, 8.6f, 0.12f));
	B.AddBox(H::DarkWood, FTransform(M3(X0 - 2.0f, -17.0f, 0.65f)), M3(0.5f, 0.5f, 0.5f));    // an old chair
	B.AddBox(H::DarkWood, FTransform(M3(X0 - 2.2f, -17.0f, 1.05f)), M3(0.08f, 0.5f, 0.6f));
	// exterior walls: siding, windows (sill 0.95) and the doors
	Wall(B, H::Siding, false, X0, Y0, Y1, Fy, Hh, 0.18f, { Op(-22.5f, 1.0f), Op(-25.f, 1.1f, 2.f, 0.95f), Op(-16.5f, 1.1f, 2.f, 0.95f) }, "wood");
	Wall(B, H::Siding, false, X1, Y0, Y1, Fy, Hh, 0.18f, { Op(-24.f, 1.1f, 2.f, 0.95f), Op(-16.f, 1.1f, 2.f, 0.95f) }, "wood");
	Wall(B, H::Siding, true, Y0, X0, X1, Fy, Hh, 0.18f, { Op(38.f, 1.1f, 2.f, 0.95f), Op(47.f, 1.1f, 2.f, 0.95f) }, "wood");
	Wall(B, H::Siding, true, Y1, X0, X1, Fy, Hh, 0.18f, { Op(38.f, 0.95f), Op(47.f, 1.1f, 2.f, 0.95f) }, "wood");
	// the interior faces of the outer walls get wallpaper (thin skins, no extra collision)
	auto Skin = [&](int32 Slot, bool bAlongX, float Fixed, float A, float Bv, float Off)
	{
		const float Len = FMath::Abs(Bv - A), Mid = (A + Bv) * 0.5f;
		if (bAlongX) B.AddBox(Slot, FTransform(M3(Mid, Fixed + Off, Fy + Hh * 0.5f)), M3(Len, 0.01f, Hh));
		else B.AddBox(Slot, FTransform(M3(Fixed + Off, Mid, Fy + Hh * 0.5f)), M3(0.01f, Len, Hh));
	};
	Skin(H::Paper1, false, X0, -26.f, -19.f, 0.1f);
	Skin(H::Plaster, false, X0, -19.f, -14.f, 0.1f);
	Skin(H::Paper2, false, X1, -26.f, -14.f, -0.1f);
	// interior walls
	Wall(B, H::Paper1, false, 42.f, Y0, Y1, Fy, Hh, 0.1f, { Op(-22.5f, 0.9f), Op(-16.5f, 0.9f) }, "wood");
	Wall(B, H::Paper2, false, 44.f, Y0, Y1, Fy, Hh, 0.1f, { Op(-23.5f, 0.9f), Op(-19.5f, 0.9f), Op(-16.f, 0.9f) }, "wood");
	Wall(B, H::Plaster, true, -19.f, X0, 42.f, Fy, Hh, 0.1f, { Op(38.f, 1.6f, 2.3f) }, "wood");
	Wall(B, H::Tiles, true, -21.f, 44.f, X1, Fy, Hh, 0.1f, {}, "wood");
	Wall(B, H::Tiles, true, -18.f, 44.f, X1, Fy, Hh, 0.1f, {}, "wood");
	// baseboards along every room
	for (const FVector4& Bb : { FVector4(X0 + 0.1f, -26.f, X0 + 0.1f, -14.f), FVector4(41.95f, -26.f, 41.95f, -14.f), FVector4(42.05f, -26.f, 42.05f, -14.f),
		FVector4(43.95f, -26.f, 43.95f, -14.f), FVector4(X1 - 0.1f, -26.f, X1 - 0.1f, -14.f), FVector4(X0, Y0 + 0.1f, X1, Y0 + 0.1f), FVector4(X0, Y1 - 0.1f, X1, Y1 - 0.1f) })
	{
		const FVector A = M3(Bb.X, Bb.Y, Fy + 0.06f), E = M3(Bb.Z, Bb.W, Fy + 0.06f);
		const FVector Mid = (A + E) * 0.5f;
		const FVector S = (E - A).GetAbs() + FVector(3, 3, 12);
		B.AddBox(H::DarkWood, FTransform(Mid), S);
	}
	// door frames (trim round every doorway)
	auto Frame = [&](float Cx, float Cy, bool bAlongX, float W)
	{
		const FVector Ax = bAlongX ? FVector(1, 0, 0) : FVector(0, 1, 0);
		const FVector Ctr = M3(Cx, Cy, 0);
		for (float S : { -1.f, 1.f }) B.AddBox(H::DarkWood, FTransform(Ctr + Ax * (W * 50.f + 4.f) * S + FVector(0, 0, (Fy + 1.05f) * 100.f)), (bAlongX ? FVector(8, 22, 210) : FVector(22, 8, 210)));
		B.AddBox(H::DarkWood, FTransform(Ctr + FVector(0, 0, (Fy + 2.12f) * 100.f)), bAlongX ? FVector(W * 100.f + 16.f, 22, 8) : FVector(22, W * 100.f + 16.f, 8));
	};
	Frame(X0, -22.5f, false, 1.0f); Frame(38.f, Y1, true, 0.95f); Frame(42.f, -22.5f, false, 0.9f); Frame(42.f, -16.5f, false, 0.9f);
	Frame(44.f, -23.5f, false, 0.9f); Frame(44.f, -19.5f, false, 0.9f); Frame(44.f, -16.f, false, 0.9f);
	// boarded windows: frames, dirty glass, nailed planks; a little moonlight gets through
	struct FWin { float X, Y; bool bAlongX; };
	for (const FWin& W : { FWin{ X0, -25.f, false }, FWin{ X0, -16.5f, false }, FWin{ X1, -24.f, false }, FWin{ X1, -16.f, false },
		FWin{ 38.f, Y0, true }, FWin{ 47.f, Y0, true }, FWin{ 47.f, Y1, true } })
	{
		const FVector Ctr = M3(W.X, W.Y, Fy + 1.47f);
		B.AddBox(H::DarkWood, FTransform(Ctr - FVector(0, 0, 55)), W.bAlongX ? FVector(124, 30, 6) : FVector(30, 124, 6));
		for (int32 k = 0; k < 3; ++k)
		{
			if (Rng.FRand() < 0.3f) continue;
			const FRotator R = W.bAlongX ? FRotator(0, 0, Rng.FRandRange(-7.f, 7.f)) : FRotator(Rng.FRandRange(-7.f, 7.f), 0, 0);
			B.AddBox(H::DarkWood, FTransform(R, Ctr + FVector(0, 0, -30 + k * 32) + (W.bAlongX ? FVector(0, 12, 0) : FVector(12, 0, 0))), W.bAlongX ? FVector(130, 4, 15) : FVector(4, 130, 15));
		}
		FLMMeshBuilder Gl(1);
		Gl.AddBox(0, FTransform(Ctr), W.bAlongX ? FVector(108, 2, 100) : FVector(2, 108, 100));
		FinishBatch(Gl, { LMA::Glass(0.55f, FLinearColor(0.25f, 0.24f, 0.2f)) }, false, 70.f);
		// curtains, torn, on two windows
		if (W.X == X1 || W.Y == Y0)
			B.AddBox(H::Fabric, FTransform(Ctr + (W.bAlongX ? FVector(-45, W.Y == Y0 ? 12 : -12, 10) : FVector(W.X == X1 ? -12 : 12, -45, 10))), W.bAlongX ? FVector(30, 2, 160) : FVector(2, 30, 160));
	}
	// the gable roof
	for (float S : { -1.f, 1.f })
		Box(B, H::Roof, M3(C.X, C.Y + S * Sz.Y * 0.25f, Fy + Hh + 1.0f), M3(Sz.X + 0.8f, Sz.Y * 0.56f, 0.14f), FRotator(0, 0, S * 23.f), NAME_None);
	B.AddBox(H::Siding, FTransform(M3(X0 + 0.05f, C.Y, Fy + Hh + 0.6f)), M3(0.12f, Sz.Y * 0.9f, 1.1f));
	B.AddBox(H::Siding, FTransform(M3(X1 - 0.05f, C.Y, Fy + Hh + 0.6f)), M3(0.12f, Sz.Y * 0.9f, 1.1f));
	B.AddBox(H::Brick, FTransform(M3(48.f, -24.f, Fy + Hh + 1.5f)), M3(0.7f, 0.7f, 1.6f));     // chimney
	// ---- living room: sofa, armchair, coffee table, rug, TV, bookshelf with books, fireplace, a fallen lamp
	B.AddBox(H::Rug, FTransform(M3(37.6f, -23.6f, Fy + 0.05f)), M3(3.2f, 2.4f, 0.01f));
	Box(B, H::Fabric, M3(35.0f, -24.5f, Fy + 0.22f), M3(0.9f, 2.2f, 0.44f), FRotator::ZeroRotator, "wood");
	B.AddBox(H::Fabric, FTransform(M3(34.6f, -24.5f, Fy + 0.62f)), M3(0.22f, 2.2f, 0.8f));
	for (float Ay : { -25.65f, -23.35f }) B.AddBox(H::Fabric, FTransform(M3(35.0f, Ay, Fy + 0.5f)), M3(0.9f, 0.2f, 0.6f));
	for (float Cy : { -25.0f, -24.0f }) B.AddBox(H::Fabric, FTransform(FRotator(0, 0, 4), M3(35.15f, Cy, Fy + 0.5f)), M3(0.6f, 0.9f, 0.14f));
	Box(B, H::Fabric, M3(36.3f, -21.0f, Fy + 0.25f), M3(0.85f, 0.85f, 0.5f), FRotator(0, -25, 0), "wood");   // armchair
	B.AddBox(H::Fabric, FTransform(FRotator(0, -25, 0), M3(36.0f, -20.8f, Fy + 0.65f)), M3(0.2f, 0.85f, 0.7f));
	Box(B, H::DarkWood, M3(36.8f, -24.5f, Fy + 0.22f), M3(1.1f, 0.6f, 0.06f), FRotator::ZeroRotator, NAME_None);
	for (float Lx : { -0.5f, 0.5f }) for (float Ly : { -0.25f, 0.25f }) B.AddBox(H::DarkWood, FTransform(M3(36.8f + Lx, -24.5f + Ly, Fy + 0.1f)), M3(0.05f, 0.05f, 0.2f));
	Collider(M3(36.8f, -24.5f, Fy + 0.2f), M3(1.1f, 0.6f, 0.4f), FRotator::ZeroRotator, "wood");
	B.AddBox(H::Paper, FTransform(FRotator(0, 20, 0), M3(36.7f, -24.6f, Fy + 0.255f)), M3(0.3f, 0.22f, 0.01f));
	Box(B, H::DarkWood, M3(41.55f, -24.8f, Fy + 0.27f), M3(0.5f, 1.3f, 0.55f), FRotator::ZeroRotator, "wood"); // TV stand
	B.AddBox(H::Black, FTransform(M3(41.55f, -24.8f, Fy + 0.8f)), M3(0.5f, 0.7f, 0.52f));                        // an old CRT
	B.AddBox(H::Black, FTransform(M3(41.29f, -24.8f, Fy + 0.8f)), M3(0.01f, 0.56f, 0.4f));
	Box(B, H::DarkWood, M3(41.75f, -20.2f, Fy + 0.95f), M3(0.4f, 1.6f, 1.9f), FRotator::ZeroRotator, "wood");     // bookshelf
	for (int32 Shelf = 0; Shelf < 4; ++Shelf)
	{
		float Yc = -20.9f;
		while (Yc < -19.5f)
		{
			const float W = Rng.FRandRange(0.03f, 0.07f), Ht = Rng.FRandRange(0.2f, 0.32f);
			const int32 Slot = (Rng.RandRange(0, 3) == 0) ? H::Red : ((Rng.RandRange(0, 1) == 0) ? H::Green : H::Blue);
			if (Rng.FRand() < 0.9f) B.AddBox(Slot, FTransform(FRotator(Rng.FRand() < 0.1f ? 12.f : 0.f, 0, 0), M3(41.55f, Yc, Fy + 0.12f + Shelf * 0.45f + Ht * 0.5f)), M3(0.22f, W, Ht));
			Yc += W + 0.005f;
		}
	}
	// fireplace on the north living-room wall
	Box(B, H::Brick, M3(35.6f, -19.25f, Fy + 0.6f), M3(1.6f, 0.4f, 1.2f), FRotator::ZeroRotator, "concrete");
	B.AddBox(H::Black, FTransform(M3(35.6f, -19.45f, Fy + 0.45f)), M3(0.9f, 0.05f, 0.65f));
	B.AddBox(H::DarkWood, FTransform(M3(35.6f, -19.25f, Fy + 1.24f)), M3(1.8f, 0.5f, 0.07f));
	// the fallen floor lamp
	B.AddCylinder(H::Metal, FTransform(FRotator(-80, 30, 0), M3(39.8f, -21.2f, Fy + 0.05f)), 2.f, 2.f, 150.f, 6);
	B.AddCylinder(H::Fabric, FTransform(FRotator(-80, 30, 0), M3(39.8f, -21.2f, Fy + 0.1f) + FRotator(0, 30, 0).RotateVector(FVector(140, 0, 0))), 20.f, 12.f, 25.f, 10);
	// ---- kitchen: cabinets, worktop, sink, stove, fridge (door ajar), table, chairs (one fallen), dishes
	Box(B, H::White, M3(37.f, -14.5f, Fy + 0.43f), M3(4.f, 0.6f, 0.86f), FRotator::ZeroRotator, "wood");
	B.AddBox(H::Concrete, FTransform(M3(37.f, -14.52f, Fy + 0.885f)), M3(4.05f, 0.66f, 0.05f));
	for (int32 k = 0; k < 6; ++k) B.AddBox(H::DarkWood, FTransform(M3(35.35f + k * 0.65f, -14.82f, Fy + 0.6f)), M3(0.03f, 0.02f, 0.12f));
	B.AddBox(H::Metal, FTransform(M3(36.4f, -14.5f, Fy + 0.87f)), M3(0.7f, 0.45f, 0.08f));        // sink
	B.AddCylinder(H::Metal, FTransform(FRotator(0, 0, 0), M3(36.4f, -14.75f, Fy + 0.9f)), 1.2f, 1.2f, 30.f, 6);
	B.AddBox(H::Black, FTransform(M3(38.6f, -14.5f, Fy + 0.9f)), M3(0.62f, 0.56f, 0.03f));        // stove top
	for (float Bx : { -0.15f, 0.15f }) for (float By : { -0.12f, 0.12f }) B.AddCylinder(H::Metal, FTransform(M3(38.6f + Bx, -14.5f + By, Fy + 0.915f)), 9.f, 9.f, 1.f, 10);
	for (int32 k = 0; k < 3; ++k) B.AddBox(H::White, FTransform(M3(35.6f + k * 1.0f, -14.35f, Fy + 1.9f)), M3(0.95f, 0.35f, 0.7f)); // upper cabinets
	Box(B, H::White, M3(34.4f, -16.f, Fy + 0.45f), M3(0.6f, 2.5f, 0.9f), FRotator::ZeroRotator, "wood");
	Box(B, H::White, M3(41.4f, -14.5f, Fy + 0.9f), M3(0.75f, 0.7f, 1.8f), FRotator::ZeroRotator, "metal");   // fridge
	B.AddBox(H::White, FTransform(FRotator(0, -35, 0), M3(41.15f, -14.95f, Fy + 0.9f)), M3(0.05f, 0.7f, 1.75f));
	Box(B, H::DarkWood, M3(38.5f, -17.f, Fy + 0.74f), M3(1.6f, 1.0f, 0.05f), FRotator::ZeroRotator, NAME_None);
	for (float Lx : { -0.7f, 0.7f }) for (float Ly : { -0.4f, 0.4f }) B.AddBox(H::DarkWood, FTransform(M3(38.5f + Lx, -17.f + Ly, Fy + 0.36f)), M3(0.06f, 0.06f, 0.72f));
	Collider(M3(38.5f, -17.f, Fy + 0.38f), M3(1.6f, 1.f, 0.76f), FRotator::ZeroRotator, "wood");
	for (int32 k = 0; k < 3; ++k)
	{
		const FVector Cp = M3(37.5f + k * 0.9f, -17.75f, Fy);
		B.AddBox(H::DarkWood, FTransform(Cp + FVector(0, 0, 45)), FVector(42, 42, 4));
		B.AddBox(H::DarkWood, FTransform(Cp + FVector(0, -19, 72)), FVector(42, 4, 50));
		for (float Lx : { -18.f, 18.f }) for (float Ly : { -18.f, 18.f }) B.AddBox(H::DarkWood, FTransform(Cp + FVector(Lx, Ly, 22)), FVector(4, 4, 44));
	}
	B.AddBox(H::DarkWood, FTransform(FRotator(0, 40, 88), M3(39.6f, -16.0f, Fy + 0.22f)), FVector(42, 42, 4));   // the fallen chair
	B.AddBox(H::DarkWood, FTransform(FRotator(0, 40, 88), M3(39.4f, -15.8f, Fy + 0.25f)), FVector(42, 4, 50));
	for (int32 k = 0; k < 3; ++k) B.AddCylinder(H::White, FTransform(M3(38.f + k * 0.4f, -17.1f, Fy + 0.77f)), 11.f, 11.f, 1.5f, 12);   // plates
	B.AddCylinder(H::Green, FTransform(M3(38.9f, -16.8f, Fy + 0.77f)), 3.5f, 3.5f, 25.f, 8);                                       // a bottle
	B.AddCylinder(H::Metal, FTransform(M3(34.9f, -14.9f, Fy)), 16.f, 18.f, 45.f, 10);                                              // bin
	// ---- hallway: runner rug, coat hooks, mirror, a shelf, scratches
	B.AddBox(H::Rug, FTransform(M3(43.f, -20.f, Fy + 0.05f)), M3(1.0f, 5.5f, 0.01f));
	Box(B, H::DarkWood, M3(43.f, -20.5f, Fy + 0.4f), M3(0.35f, 1.2f, 0.8f), FRotator::ZeroRotator, "wood");
	B.AddBox(H::Black, FTransform(M3(43.94f, -18.2f, Fy + 1.6f)), M3(0.02f, 0.6f, 0.9f));
	for (int32 k = 0; k < 3; ++k) B.AddCylinder(H::Metal, FTransform(FRotator(-90, 0, 0), M3(42.06f, -24.6f + k * 0.25f, Fy + 1.8f)), 1.f, 1.f, 10.f, 4);
	// ---- bedroom 1 (south-east): bed (frame, mattress, pillow, blanket), nightstand, wardrobe, dresser
	auto Bed = [&](float Cx, float Cy, float L, float W, float Yaw)
	{
		const FRotator R(0, Yaw, 0);
		const FVector Ctr = M3(Cx, Cy, Fy);
		auto At = [&](float X, float Y, float Z) { return Ctr + R.RotateVector(FVector(X, Y, Z)); };
		B.AddBox(H::DarkWood, FTransform(R, At(0, 0, 32)), FVector(L, W, 10));
		for (float Lx : { -L * 0.48f, L * 0.48f }) for (float Ly : { -W * 0.46f, W * 0.46f }) B.AddBox(H::DarkWood, FTransform(R, At(Lx, Ly, 18)), FVector(7, 7, 36));
		B.AddBox(H::DarkWood, FTransform(R, At(-L * 0.5f, 0, 55)), FVector(6, W, 90));
		B.AddBox(H::Mattress, FTransform(R, At(0, 0, 45)), FVector(L - 10, W - 8, 16));
		B.AddBox(H::White, FTransform(R, At(-L * 0.38f, 0, 56)), FVector(28, W * 0.6f, 10));
		B.AddBox(H::Fabric, FTransform(FRotator(0, Yaw, 3), At(L * 0.12f, 4, 55)), FVector(L * 0.7f, W + 6, 5));
		Collider(At(0, 0, 30), FVector(L, W, 60), R, "wood");
	};
	Bed(47.5f, -25.f, 200.f, 150.f, 0.f);
	Box(B, H::DarkWood, M3(46.f, -25.6f, Fy + 0.3f), M3(0.45f, 0.4f, 0.6f), FRotator::ZeroRotator, "wood");
	B.AddCylinder(H::Fabric, FTransform(M3(46.f, -25.6f, Fy + 0.6f)), 12.f, 8.f, 22.f, 10);
	Box(B, H::DarkWood, M3(49.6f, -22.f, Fy + 1.05f), M3(0.6f, 1.4f, 2.1f), FRotator::ZeroRotator, "wood");   // wardrobe
	B.AddBox(H::Black, FTransform(M3(49.29f, -22.f, Fy + 1.05f)), M3(0.01f, 0.02f, 1.9f));
	Box(B, H::DarkWood, M3(44.5f, -25.5f, Fy + 0.45f), M3(0.6f, 1.0f, 0.9f), FRotator::ZeroRotator, "wood");     // dresser
	AddHide("h_wardrobe1", M3(49.f, -22.f, Fy), M3(49.55f, -22.f, Fy + 1.55f), 180.f, TEXT("اختبئ في الدولاب"));
	AddHide("h_bed1", M3(47.5f, -23.9f, Fy), M3(47.5f, -25.f, Fy + 0.22f), -90.f, TEXT("اختبئ تحت السرير"), true);
	// ---- bathroom: bathtub with a curtain, toilet, sink and a cracked mirror
	Box(B, H::White, M3(49.f, -20.4f, Fy + 0.27f), M3(1.6f, 0.75f, 0.55f), FRotator::ZeroRotator, "metal");
	B.AddBox(H::Black, FTransform(M3(49.f, -20.4f, Fy + 0.5f)), M3(1.4f, 0.55f, 0.08f));
	B.AddBox(H::Fabric, FTransform(FRotator(0, 0, 0), M3(48.6f, -20.02f, Fy + 1.3f)), M3(0.9f, 0.02f, 1.5f));
	B.AddCylinder(H::Metal, FTransform(FRotator(-90, 0, 0), M3(48.1f, -20.02f, Fy + 2.05f)), 1.f, 1.f, 160.f, 5);
	Box(B, H::White, M3(45.f, -20.5f, Fy + 0.2f), M3(0.45f, 0.55f, 0.4f), FRotator::ZeroRotator, "metal");
	B.AddBox(H::White, FTransform(M3(45.f, -20.75f, Fy + 0.6f)), M3(0.45f, 0.18f, 0.4f));
	B.AddBox(H::White, FTransform(M3(46.6f, -18.3f, Fy + 0.8f)), M3(0.5f, 0.38f, 0.15f));
	B.AddCylinder(H::White, FTransform(M3(46.6f, -18.3f, Fy)), 6.f, 9.f, 75.f, 8);
	B.AddBox(H::Black, FTransform(M3(46.6f, -18.08f, Fy + 1.5f)), M3(0.5f, 0.02f, 0.6f));
	// ---- bedroom 2 (the child's room): small bed, toys, a rocking chair, drawings, the wardrobe
	Bed(48.5f, -14.7f, 160.f, 100.f, 0.f);
	Box(B, H::DarkWood, M3(49.6f, -17.2f, Fy + 1.0f), M3(0.6f, 1.2f, 2.0f), FRotator::ZeroRotator, "wood");
	AddHide("h_wardrobe2", M3(49.f, -17.2f, Fy), M3(49.55f, -17.2f, Fy + 1.5f), 180.f, TEXT("اختبئ في الدولاب"));
	AddHide("h_bed2", M3(48.5f, -15.6f, Fy), M3(48.5f, -14.7f, Fy + 0.2f), 90.f, TEXT("اختبئ تحت السرير"), true);
	B.AddBox(H::Red, FTransform(FRotator(0, 15, 0), M3(45.f, -14.6f, Fy + 0.25f)), M3(0.5f, 0.5f, 0.5f));        // toy chest
	B.AddSphere(H::Blue, FTransform(M3(45.8f, -16.2f, Fy + 0.13f)), 12.f, 6, 10);                                // a ball
	B.AddBox(H::Fabric, FTransform(FRotator(0, 70, 0), M3(46.2f, -15.0f, Fy + 0.12f)), M3(0.2f, 0.3f, 0.24f));   // a stuffed bear (sort of)
	B.AddSphere(H::Fabric, FTransform(M3(46.2f, -15.0f, Fy + 0.3f)), 8.f, 6, 8);
	Box(B, H::DarkWood, M3(45.0f, -17.3f, Fy + 0.25f), M3(0.6f, 0.6f, 0.5f), FRotator(0, 25, 0), "wood");        // rocking chair
	B.AddBox(H::DarkWood, FTransform(FRotator(0, 25, 0), M3(44.8f, -17.45f, Fy + 0.75f)), M3(0.6f, 0.05f, 0.6f));
	for (int32 k = 0; k < 4; ++k) B.AddBox(H::Paper, FTransform(FRotator(0, 0, Rng.FRandRange(-8.f, 8.f)), M3(45.2f + k * 0.55f, -14.12f, Fy + 1.4f + Rng.FRandRange(-0.1f, 0.1f))), M3(0.4f, 0.01f, 0.3f));
	// photographs on the walls
	Photo(B, M3(41.93f, -21.5f, Fy + 1.6f), 180.f);
	Photo(B, M3(34.12f, -17.5f, Fy + 1.6f), 0.f);
	Photo(B, M3(43.93f, -25.f, Fy + 1.7f), 180.f);
	Photo(B, M3(49.88f, -15.0f, Fy + 1.6f), 180.f);
	// ceiling lamps (fixtures)
	for (const FVector& L : { M3(38.f, -22.f, Fy + 2.6f), M3(38.f, -16.5f, Fy + 2.6f), M3(43.f, -20.f, Fy + 2.6f), M3(47.f, -24.f, Fy + 2.6f), M3(47.f, -16.f, Fy + 2.6f) })
		B.AddCylinder(H::White, FTransform(L), 15.f, 8.f, 12.f, 10);
	TArray<UMaterialInterface*> Mats;
	Mats.SetNum(H::N);
	Mats[H::Siding] = LMA::Surface("Siding"); Mats[H::Paper1] = LMA::Surface("Wallpaper"); Mats[H::Paper2] = LMA::Surface("Wallpaper2");
	Mats[H::Floor] = LMA::Surface("WoodFloor"); Mats[H::Plaster] = LMA::Surface("Plaster"); Mats[H::Tiles] = LMA::Surface("Tiles");
	Mats[H::DarkWood] = LMA::Surface("WoodFloor", FLinearColor(0.55f, 0.5f, 0.45f)); Mats[H::Fabric] = LMA::Surface("Fabric");
	Mats[H::Mattress] = LMA::Surface("Mattress"); Mats[H::Roof] = LMA::Surface("Roof"); Mats[H::Concrete] = LMA::Surface("Concrete", FLinearColor(0.6f, 0.6f, 0.6f));
	Mats[H::White] = LMA::Painted(FLinearColor(0.6f, 0.6f, 0.57f)); Mats[H::Black] = LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f), 0.3f);
	Mats[H::Rug] = LMA::Surface("Rug"); Mats[H::Metal] = LMA::Surface("Metal"); Mats[H::Red] = LMA::Painted(FLinearColor(0.35f, 0.06f, 0.05f), 0.8f);
	Mats[H::Green] = LMA::Painted(FLinearColor(0.08f, 0.2f, 0.12f), 0.8f); Mats[H::Blue] = LMA::Painted(FLinearColor(0.1f, 0.14f, 0.25f), 0.8f);
	Mats[H::Paper] = LMA::Surface("Plaster", FLinearColor(1.4f, 1.3f, 1.05f)); Mats[H::Brick] = LMA::Surface("Rust", FLinearColor(0.6f, 0.45f, 0.4f));
	FinishBatch(B, Mats, true);
	// NightFall3D's blood: a smear in the bedroom, drops in the bathroom, a pool by the back door
	Prop("blood_smear", M3(46.2f, -22.2f, Fy + 0.06f), 30.f, 1.6f);
	Prop("blood_drop", M3(46.6f, -18.1f, Fy + 1.2f), 0.f, 0.4f);
	Prop("blood_pool", M3(38.f, -13.2f, 0.42f), 0.f, 0.9f);
	// doors
	UMaterialInterface* Dm = LMA::Surface("WoodFloor", FLinearColor(0.6f, 0.52f, 0.45f));
	AddDoor("h_front", M3(X0, -22.98f, Fy), 0.f, 0.95f, 2.05f, Dm, -100.f);
	AddDoor("h_back", M3(37.55f, Y1, Fy), -90.f, 0.9f, 2.05f, Dm, -95.f);
	AddDoor("h_living", M3(42.f, -22.95f, Fy), 0.f, 0.9f, 2.05f, Dm, -95.f);
	AddDoor("h_kitchen", M3(42.f, -16.95f, Fy), 0.f, 0.9f, 2.05f, Dm, -95.f);
	AddDoor("h_bed1", M3(44.f, -23.95f, Fy), 0.f, 0.9f, 2.05f, Dm, -95.f);
	AddDoor("h_bath", M3(44.f, -19.95f, Fy), 0.f, 0.9f, 2.05f, Dm, -95.f);
	AddDoor("h_bed2", M3(44.f, -16.45f, Fy), 0.f, 0.9f, 2.05f, Dm, -95.f);
	// lights: the porch bulb still glows; one living room bulb flickers; the rest are dead
	HouseLights.Add(AddLight(M3(X0 - 1.4f, -20.f, 2.7f), FLinearColor(1.f, 0.72f, 0.42f), 300.f, 7.f, true, 3.f));
	HouseLights.Add(AddLight(M3(38.f, -22.f, Fy + 2.5f), FLinearColor(1.f, 0.7f, 0.45f), 160.f, 5.f, true, 9.f));
	// moonlight through the boards (cold, thin): a small spot behind each south window
	for (const FVector& W : { M3(38.f, Y0 - 1.2f, Fy + 2.2f), M3(47.f, Y0 - 1.2f, Fy + 2.2f) })
	{
		USpotLightComponent* S = NewObject<USpotLightComponent>(this);
		S->SetupAttachment(Root);
		S->SetMobility(EComponentMobility::Movable);
		S->SetWorldLocationAndRotation(W, FRotator(-35, 90, 0));
		S->SetIntensityUnits(ELightUnits::Lumens);
		S->SetIntensity(NightKind == ELMNight::Rain ? 40.f : 120.f);
		S->SetLightColor(FLinearColor(0.55f, 0.65f, 0.9f));
		S->SetOuterConeAngle(22.f);
		S->SetAttenuationRadius(700.f);
		S->SetCastShadows(true);
		S->SetVolumetricScatteringIntensity(4.f);
		S->RegisterComponent();
	}
	// item spots
	for (const FVector& P : { M3(36.6f, -24.4f, Fy + 0.26f), M3(38.3f, -17.1f, Fy + 0.78f), M3(35.f, -14.5f, Fy + 0.92f), M3(41.6f, -24.4f, Fy + 0.56f),
		M3(43.f, -20.3f, Fy + 0.82f), M3(47.2f, -25.f, Fy + 0.55f), M3(49.f, -20.4f, Fy + 0.58f), M3(46.f, -16.5f, Fy + 0.05f),
		M3(45.6f, -24.f, Fy + 0.05f), M3(39.4f, -25.2f, Fy + 0.05f), M3(36.f, -16.2f, Fy + 0.05f), M3(48.8f, -14.6f, Fy + 0.55f),
		M3(44.5f, -25.5f, Fy + 0.92f), M3(46.f, -25.6f, Fy + 0.62f) })
		AddSpot("house", P);
	AddSpot("porch", M3(X0 - 1.f, -18.f, 0.42f));
	AddSpot("porch", M3(X0 - 2.f, -23.f, 0.42f));
	AddNote("note_house1", M3(38.7f, -16.8f, Fy + 0.78f), TEXT("مذكرة على الطاولة"),
		TEXT("«لا تفتحوا الباب إذا سمعتم صوت أحد منّا من برّا. هو يعرف أصواتنا. أمي نادتني أمس من الغابة… وأمي ماتت من سنتين.»"));
	AddNote("note_house2", M3(47.5f, -24.6f, Fy + 0.62f), TEXT("صفحة من دفتر يوميات"),
		TEXT("«١٤ نوفمبر — الطويل واقف عند الأشجار من جديد. ما يقرّب إذا النور عليه. البطاريات خلصت تقريباً. أبوي قال بنروح للمحطة بكرة الفجر.»"));
	AddNote("note_house3", M3(44.5f, -25.4f, Fy + 0.92f), TEXT("رسمة طفل"),
		TEXT("رسمة بالألوان: بيت، وأربعة أشخاص ممسكين أيديهم… وخامس طويل جداً بين الأشجار، بدون وجه. تحته مكتوب: «صاحبي».»"));
	// the driveway (dirt) from the road to the porch
	FLMMeshBuilder Dr(1);
	Dr.Tile[0] = 3.f;
	for (int32 i = 0; i < 7; ++i) Dr.AddBox(0, FTransform(M3(6.f + i * 3.9f, -22.5f + FMath::Sin(i * 0.9f) * 0.6f, 0.02f)), M3(4.6f, 3.4f, 0.04f));
	FinishBatch(Dr, { LMA::Surface("Soil") }, false);
}

void ALMWorld::Photo(FLMMeshBuilder& B, const FVector& At, float YawDeg)
{
	const FRotator R(Rng.FRandRange(-5.f, 5.f), YawDeg, 0);
	B.AddBox(H::DarkWood, FTransform(R, At), FVector(3, 42, 52));
	B.AddBox(H::Paper, FTransform(R, At + R.RotateVector(FVector(-1.7f, 0, 0))), FVector(0.4f, 34, 44));
	// faded silhouettes on the print — one of them far too tall
	for (int32 k = 0; k < 3; ++k)
	{
		const bool bTall = k == 2;
		const float Hgt = bTall ? 34.f : 20.f;
		B.AddBox(H::Black, FTransform(R, At + R.RotateVector(FVector(-2.0f, -10.f + k * 10.f, -22.f + Hgt * 0.5f))), FVector(0.3f, bTall ? 3.f : 5.f, Hgt));
	}
}

// ===================================================================== the gas station
namespace S { enum { Lot, Concrete, Tiles, Plaster, Metal, Rust, Wood, White, Red, Yellow, Black, Glow, Boxes1, Boxes2, Boxes3, Paper, N }; }

void ALMWorld::Station()
{
	FLMMeshBuilder B(S::N);
	B.Tile[S::Lot] = 4.f; B.Tile[S::Concrete] = 2.f;
	const FBox2D Sh = ShopRect, Ws = WorkshopRect, Lot = LotRect;
	Box(B, S::Lot, M3(Lot.GetCenter().X, Lot.GetCenter().Y, 0.f), M3(Lot.GetSize().X, Lot.GetSize().Y, 0.1f), FRotator::ZeroRotator, "concrete");
	// painted parking lines
	for (int32 k = 0; k < 5; ++k) B.AddBox(S::White, FTransform(M3(-22.f, -158.5f + k * 0.0f, 0.051f) + FVector(k * 300.f, 0, 0)), M3(0.1f, 4.f, 0.005f));
	const float Hh = 3.2f;
	Box(B, S::Tiles, M3(Sh.GetCenter().X, Sh.GetCenter().Y, 0.08f), M3(Sh.GetSize().X, Sh.GetSize().Y, 0.12f), FRotator::ZeroRotator, "concrete");
	Box(B, S::Concrete, M3(Ws.GetCenter().X, Ws.GetCenter().Y, 0.08f), M3(Ws.GetSize().X, Ws.GetSize().Y, 0.12f), FRotator::ZeroRotator, "concrete");
	// shop walls: the front (east) is mostly glass
	Wall(B, S::Concrete, false, Sh.Max.X, Sh.Min.Y, Sh.Max.Y, 0.1f, Hh, 0.2f, { Op(-140.f, 1.2f, 2.2f), Op(-143.f, 2.6f, 2.3f, 0.9f), Op(-137.f, 2.6f, 2.3f, 0.9f) }, "concrete");
	Wall(B, S::Concrete, false, Sh.Min.X, Sh.Min.Y, Sh.Max.Y, 0.1f, Hh, 0.2f, {}, "concrete");
	Wall(B, S::Concrete, true, Sh.Max.Y, Sh.Min.X, Sh.Max.X, 0.1f, Hh, 0.2f, { Op(-34.f, 1.2f, 2.f, 1.f) }, "concrete");
	Wall(B, S::Concrete, true, Sh.Min.Y, Sh.Min.X, Sh.Max.X, 0.1f, Hh, 0.2f, { Op(-33.5f, 1.0f) }, "concrete");
	for (float Sk : { -1.f }) B.AddBox(S::Plaster, FTransform(M3(Sh.GetCenter().X, Sh.GetCenter().Y, Hh + 0.05f) + FVector(0, 0, Sk)), M3(Sh.GetSize().X - 0.3f, Sh.GetSize().Y - 0.3f, 0.02f));
	{
		FLMMeshBuilder G(1);
		G.AddBox(0, FTransform(M3(Sh.Max.X, -143.f, 1.7f)), M3(0.04f, 2.6f, 1.4f));
		G.AddBox(0, FTransform(M3(Sh.Max.X, -137.f, 1.7f)), M3(0.04f, 2.6f, 1.4f));
		G.AddBox(0, FTransform(M3(-34.f, Sh.Max.Y, 1.5f)), M3(1.2f, 0.04f, 1.0f));
		FinishBatch(G, { LMA::Glass(0.4f, FLinearColor(0.22f, 0.24f, 0.22f)) }, false, 80.f);
	}
	// office inside the shop (north-west corner)
	Wall(B, S::Plaster, false, -36.f, -140.f, Sh.Max.Y, 0.1f, Hh, 0.12f, { Op(-137.f, 0.9f) }, "wood");
	Wall(B, S::Plaster, true, -140.f, Sh.Min.X, -36.f, 0.1f, Hh, 0.12f, {}, "wood");
	Box(B, S::Concrete, M3(Sh.GetCenter().X, Sh.GetCenter().Y, Hh + 0.15f), M3(Sh.GetSize().X, Sh.GetSize().Y, 0.15f), FRotator::ZeroRotator, "concrete");
	// workshop walls (roll door on the east side, closed)
	Wall(B, S::Concrete, false, Ws.Max.X, Ws.Min.Y, Ws.Max.Y, 0.1f, Hh + 0.6f, 0.2f, { Op(-150.5f, 3.4f, 3.f) }, "concrete");
	Box(B, S::Rust, M3(Ws.Max.X + 0.05f, -150.5f, 1.6f), M3(0.1f, 3.4f, 3.f), FRotator::ZeroRotator, "metal");
	for (int32 k = 0; k < 14; ++k) B.AddBox(S::Metal, FTransform(M3(Ws.Max.X + 0.11f, -150.5f, 0.2f + k * 0.21f)), M3(0.02f, 3.4f, 0.03f));
	Wall(B, S::Concrete, false, Ws.Min.X, Ws.Min.Y, Ws.Max.Y, 0.1f, Hh + 0.6f, 0.2f, {}, "concrete");
	Wall(B, S::Concrete, true, Ws.Min.Y, Ws.Min.X, Ws.Max.X, 0.1f, Hh + 0.6f, 0.2f, { Op(-36.f, 1.1f, 2.f, 1.2f) }, "concrete");
	Box(B, S::Rust, M3(Ws.GetCenter().X, Ws.GetCenter().Y, Hh + 0.75f), M3(Ws.GetSize().X, Ws.GetSize().Y, 0.15f), FRotator::ZeroRotator, "metal");
	// ---- shop interior: counter with a register, aisles of shelves full of goods, a drinks fridge, magazines, broken glass
	Box(B, S::Wood, M3(-30.5f, -137.5f, 0.6f), M3(0.7f, 3.2f, 1.0f), FRotator::ZeroRotator, "wood");
	B.AddBox(S::Concrete, FTransform(M3(-30.5f, -137.5f, 1.13f)), M3(0.9f, 3.4f, 0.06f));
	B.AddBox(S::Black, FTransform(FRotator(0, 0, -10), M3(-30.5f, -138.6f, 1.3f)), M3(0.4f, 0.35f, 0.25f));     // the register
	B.AddBox(S::Black, FTransform(M3(-30.5f, -136.6f, 1.25f)), M3(0.3f, 0.3f, 0.2f));                             // a card reader
	AddHide("s_counter", M3(-31.6f, -137.5f, 0.14f), M3(-31.2f, -137.5f, 0.75f), 0.f, TEXT("اختبئ خلف الكاونتر"), true);
	for (float Sy : { -143.6f, -141.8f })
	{
		Box(B, S::Metal, M3(-33.5f, Sy, 0.95f), M3(4.0f, 0.5f, 1.7f), FRotator::ZeroRotator, "metal");
		for (int32 Lv = 0; Lv < 4; ++Lv)
			for (float Bx = -35.4f; Bx < -31.6f; Bx += 0.22f)
			{
				if (Rng.FRand() < 0.25f) continue;  // looted
				const int32 Slot = S::Boxes1 + Rng.RandRange(0, 2);
				const float Hb = Rng.FRandRange(0.14f, 0.3f);
				for (float Side : { -0.18f, 0.18f })
					B.AddBox(Slot, FTransform(FRotator(0, Rng.FRandRange(-8.f, 8.f), 0), M3(Bx, Sy + Side, 0.22f + Lv * 0.42f + Hb * 0.5f)), M3(0.18f, 0.12f, Hb));
			}
	}
	Box(B, S::Metal, M3(-37.5f, -143.0f, 0.4f), M3(3.f, 1.7f, 0.5f), FRotator(0, 0, 75), "metal");               // the fallen rack
	for (int32 k = 0; k < 18; ++k) B.AddBox(S::Boxes1 + (k % 3), FTransform(FRotator(Rng.FRandRange(0, 90), Rng.FRandRange(0, 360), 0), M3(-37.5f + Rng.FRandRange(-1.6f, 1.6f), -142.3f + Rng.FRandRange(-0.6f, 0.9f), 0.2f)), M3(0.18f, 0.12f, 0.22f));
	Box(B, S::White, M3(-40.5f, -143.8f, 1.05f), M3(0.8f, 0.7f, 1.9f), FRotator::ZeroRotator, "metal");          // drinks fridge
	B.AddBox(S::Glow, FTransform(M3(-40.09f, -143.8f, 1.1f)), M3(0.02f, 0.6f, 1.6f));
	for (int32 Lv = 0; Lv < 4; ++Lv) for (int32 k = 0; k < 5; ++k) B.AddCylinder(S::Boxes2 + (k % 2), FTransform(M3(-40.3f, -144.05f + k * 0.12f, 0.35f + Lv * 0.4f)), 3.3f, 3.3f, 22.f, 8);
	Box(B, S::Metal, M3(-27.6f, -144.f, 0.6f), M3(0.4f, 1.2f, 1.2f), FRotator::ZeroRotator, "metal");             // magazine rack
	for (int32 k = 0; k < 6; ++k) B.AddBox(S::Paper, FTransform(FRotator(-12, 0, 0), M3(-27.75f, -144.45f + k * 0.18f, 0.9f)), M3(0.02f, 0.16f, 0.24f));
	B.AddBox(S::Black, FTransform(M3(-28.3f, -136.1f, 1.0f)), M3(0.5f, 0.5f, 1.8f));                                // coffee machine
	B.AddBox(S::Red, FTransform(M3(-28.06f, -136.1f, 1.4f)), M3(0.01f, 0.4f, 0.3f));
	for (int32 k = 0; k < 25; ++k) B.AddBox(S::White, FTransform(FRotator(0, Rng.FRandRange(0, 360), 0), M3(-27.6f + Rng.FRandRange(-0.4f, 0.4f), -143.f + Rng.FRandRange(-1.2f, 1.2f), 0.15f)), M3(Rng.FRandRange(0.03f, 0.12f), Rng.FRandRange(0.03f, 0.1f), 0.004f)); // glass shards
	// posters on the walls
	for (int32 k = 0; k < 3; ++k) B.AddBox(S::Paper, FTransform(FRotator(0, 0, Rng.FRandRange(-4.f, 4.f)), M3(-31.0f - k * 1.6f, Sh.Max.Y - 0.12f, 2.0f)), M3(0.7f, 0.01f, 0.95f));
	// ---- office: desk with the radio set, chair, filing cabinets, the locker, corkboard, the area map on the wall
	Box(B, S::Wood, M3(-39.8f, -138.f, 0.75f), M3(1.4f, 0.7f, 0.05f), FRotator::ZeroRotator, NAME_None);
	for (float Lx : { -0.65f, 0.65f }) B.AddBox(S::Wood, FTransform(M3(-39.8f + Lx, -138.f, 0.4f)), M3(0.05f, 0.65f, 0.72f));
	Collider(M3(-39.8f, -138.f, 0.4f), M3(1.4f, 0.7f, 0.8f), FRotator::ZeroRotator, "wood");
	B.AddBox(S::Black, FTransform(M3(-39.2f, -137.3f, 0.5f)), M3(0.5f, 0.5f, 0.05f));                              // chair
	B.AddBox(S::Black, FTransform(M3(-39.2f, -137.08f, 0.85f)), M3(0.5f, 0.05f, 0.6f));
	RadioPos = M3(-39.8f, -138.1f, 0.92f);
	B.AddBox(S::Black, FTransform(RadioPos), M3(0.55f, 0.32f, 0.28f));
	B.AddCylinder(S::Metal, FTransform(RadioPos + FVector(20, -10, 10)), 0.8f, 0.8f, 110.f, 4);
	RadioDial = UMaterialInstanceDynamic::Create(LMA::Master("Glow"), this);
	if (RadioDial) { RadioDial->SetVectorParameterValue("Color", FLinearColor(1.f, 0.55f, 0.15f)); RadioDial->SetScalarParameterValue("Strength", 0.f); }
	{
		FLMMeshBuilder Dl(1);
		Dl.AddBox(0, FTransform(RadioPos + FVector(0, 16.2f, 3)), FVector(30, 0.5f, 9));
		FinishBatch(Dl, { RadioDial }, false, 40.f);
	}
	RadioLight = AddLight(RadioPos + FVector(0, 30, 30), FLinearColor(1.f, 0.6f, 0.25f), 0.f, 3.f, false, 0.f, false);
	AddIA("radio_set", "radio_set", RadioPos, TEXT("جهاز اللاسلكي"), 170.f);
	Box(B, S::Metal, M3(-37.f, -135.6f, 0.75f), M3(0.5f, 0.6f, 1.3f), FRotator::ZeroRotator, "metal");            // filing cabinet
	for (int32 k = 0; k < 3; ++k) B.AddBox(S::Black, FTransform(M3(-37.f, -135.88f, 0.4f + k * 0.4f)), M3(0.2f, 0.02f, 0.03f));
	Prop("locker", M3(-40.6f, -136.f, 0.14f), 90.f, 1.f, M3(0.6f, 0.6f, 1.9f));
	AddHide("s_locker", M3(-39.9f, -136.f, 0.14f), M3(-40.6f, -136.f, 1.6f), 0.f, TEXT("اختبئ في الخزانة"));
	B.AddBox(S::Wood, FTransform(M3(-38.0f, -135.12f, 1.7f)), M3(1.2f, 0.03f, 0.8f));                                // corkboard
	for (int32 k = 0; k < 6; ++k) B.AddBox(S::Paper, FTransform(FRotator(0, 0, Rng.FRandRange(-10.f, 10.f)), M3(-38.45f + (k % 3) * 0.35f, -135.15f, 1.85f - (k / 3) * 0.35f)), M3(0.22f, 0.005f, 0.28f));
	// the area map on the office wall: the paper map you can take
	MapPos = M3(-40.88f, -138.6f, 1.6f);
	{
		FLMMeshBuilder Mp(1);
		Mp.AddQuad(0, MapPos + FVector(0, -45, -32), MapPos + FVector(0, 45, -32), MapPos + FVector(0, 45, 32), MapPos + FVector(0, -45, 32), FVector(1, 0, 0), FColor::White, false, FVector2D(0, 1), FVector2D(1, 0));
		UMaterialInstanceDynamic* MM = UMaterialInstanceDynamic::Create(LMA::Master("Surface"), this);
		if (MM) { if (UTexture2D* T = LMA::Tex("T_Map")) MM->SetTextureParameterValue("BaseTex", T); MM->SetScalarParameterValue("RoughMul", 1.f); }
		FinishBatch(Mp, { MM }, false, 40.f);
	}
	AddIA("map", "map", MapPos, TEXT("خذ الخريطة"), 170.f);
	AddNote("note_station", M3(-39.5f, -137.8f, 0.79f), TEXT("سجل الحارس"),
		TEXT("«سجل المناوبة — الليلة الثالثة. الحاجز على الطريق نزل من نفسه. التحكم فيه من غرفة التحكم تحت الأرض، والمفتاح في المكتب. إذا سمعت أحد ينادي من الغابة لا ترد.»"));
	// ---- workshop: NightFall3D's pickup truck on the lift, workbench with a vice, pegboard with tools, tyres, drums, shelving
	Box(B, S::Wood, M3(-39.8f, -153.f, 0.55f), M3(3.f, 0.8f, 0.9f), FRotator::ZeroRotator, "wood");
	B.AddBox(S::Metal, FTransform(M3(-38.8f, -153.f, 1.08f)), M3(0.2f, 0.25f, 0.18f));                             // vice
	B.AddBox(S::Wood, FTransform(M3(-39.8f, -153.38f, 1.6f)), M3(2.8f, 0.03f, 1.1f));                              // pegboard
	for (int32 k = 0; k < 10; ++k)
	{
		const FVector T = M3(-41.f + k * 0.26f, -153.35f, 1.45f + (k % 2) * 0.3f);
		B.AddBox(S::Metal, FTransform(FRotator(0, 0, Rng.FRandRange(-20.f, 20.f)), T), M3(0.03f, 0.02f, Rng.FRandRange(0.18f, 0.32f)));
	}
	Box(B, S::Metal, M3(-40.5f, -149.f, 1.2f), M3(0.5f, 2.5f, 2.2f), FRotator::ZeroRotator, "metal");             // shelving
	for (int32 Lv = 0; Lv < 4; ++Lv) for (int32 k = 0; k < 4; ++k) B.AddBox(S::Boxes3, FTransform(M3(-40.45f, -150.f + k * 0.55f, 0.3f + Lv * 0.55f)), M3(0.4f, 0.4f, 0.3f));
	for (int32 k = 0; k < 4; ++k) B.AddCylinder(S::Black, FTransform(M3(-32.2f, -147.f, 0.12f + k * 0.22f)), 33.f, 33.f, 21.f, 14);           // tyres
	Collider(M3(-32.2f, -147.f, 0.5f), M3(0.7f, 0.7f, 1.f), FRotator::ZeroRotator, "rubber");
	for (const FVector& D : { M3(-32.f, -155.f, 0.1f), M3(-32.8f, -155.2f, 0.1f) }) { B.AddCylinder(S::Rust, FTransform(D), 30.f, 30.f, 90.f, 12); Collider(D + FVector(0, 0, 45), FVector(60, 60, 90), FRotator::ZeroRotator, "metal"); }
	Box(B, S::Yellow, M3(-35.6f, -151.f, 0.2f), M3(0.25f, 4.f, 0.2f), FRotator::ZeroRotator, "metal");             // lift rails
	Box(B, S::Yellow, M3(-33.2f, -151.f, 0.2f), M3(0.25f, 4.f, 0.2f), FRotator::ZeroRotator, "metal");
	for (float Px : { -35.8f, -33.f }) B.AddBox(S::Yellow, FTransform(M3(Px, -149.0f, 0.8f)), M3(0.15f, 0.15f, 1.4f));
	Prop("car_pickup", M3(-34.4f, -151.f, 1.4f), 0.f, 1.f, M3(2.f, 5.f, 0.4f));                                    // up on the lift
	AddHide("s_pit", M3(-34.4f, -149.f, 0.14f), M3(-34.4f, -151.f, 0.35f), -90.f, TEXT("اختبئ تحت الرافعة"), true);
	Prop("kw_trash", M3(-26.4f, -133.6f, 0.05f), 0.f, 1.f, M3(0.6f, 0.6f, 1.f));
	Prop("kw_trash", M3(-26.4f, -146.2f, 0.05f), 0.f, 1.f, M3(0.6f, 0.6f, 1.f));
	// ---- the canopy and the pumps
	const FBox2D C = CanopyRect;
	Box(B, S::White, M3(C.GetCenter().X, C.GetCenter().Y, 4.8f), M3(C.GetSize().X, C.GetSize().Y, 0.5f), FRotator::ZeroRotator, "metal");
	B.AddBox(S::Red, FTransform(M3(C.GetCenter().X, C.GetCenter().Y, 4.9f)), M3(C.GetSize().X + 0.1f, C.GetSize().Y + 0.1f, 0.35f));
	for (float Px : { C.Min.X + 0.5f, C.Max.X - 0.5f }) for (float Py : { C.Min.Y + 0.5f, C.Max.Y - 0.5f })
		Box(B, S::White, M3(Px, Py, 2.35f), M3(0.3f, 0.3f, 4.6f), FRotator::ZeroRotator, "metal");
	for (float Py : { -137.f, -143.f })
	{
		Box(B, S::Concrete, M3(-15.f, Py, 0.15f), M3(1.4f, 2.6f, 0.2f), FRotator::ZeroRotator, "concrete");
		Box(B, S::Red, M3(-15.f, Py, 1.1f), M3(0.6f, 1.0f, 1.7f), FRotator::ZeroRotator, "metal");
		B.AddBox(S::Black, FTransform(M3(-14.69f, Py, 1.55f)), M3(0.02f, 0.5f, 0.25f));
		B.AddCylinder(S::Black, FTransform(FRotator(0, 0, 90), M3(-14.6f, Py + 0.35f, 1.0f)), 2.f, 2.f, 60.f, 6);   // the hose
		PumpPos.Add(M3(-14.4f, Py, 0.9f));
		AddIA(FName(*FString::Printf(TEXT("pump%d"), PumpPos.Num() - 1)), "pump", M3(-14.3f, Py, 1.0f), TEXT("مضخة الوقود"), 180.f, NAME_None, PumpPos.Num() - 1);
	}
	TArray<UMaterialInterface*> Mats;
	Mats.SetNum(S::N);
	Mats[S::Lot] = LMA::Surface("Asphalt", FLinearColor(1.3f, 1.3f, 1.3f)); Mats[S::Concrete] = LMA::Surface("Concrete");
	Mats[S::Tiles] = LMA::Surface("Tiles", FLinearColor(0.85f, 0.85f, 0.8f)); Mats[S::Plaster] = LMA::Surface("Plaster");
	Mats[S::Metal] = LMA::Surface("Metal"); Mats[S::Rust] = LMA::Surface("Rust"); Mats[S::Wood] = LMA::Surface("WoodFloor", FLinearColor(0.7f, 0.65f, 0.55f));
	Mats[S::White] = LMA::Painted(FLinearColor(0.6f, 0.6f, 0.57f)); Mats[S::Red] = LMA::Painted(FLinearColor(0.38f, 0.05f, 0.04f));
	Mats[S::Yellow] = LMA::Painted(FLinearColor(0.55f, 0.42f, 0.05f)); Mats[S::Black] = LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f), 0.5f);
	Mats[S::Glow] = LMA::Glow(FLinearColor(0.75f, 0.9f, 1.f), 1.5f);
	Mats[S::Boxes1] = LMA::Painted(FLinearColor(0.45f, 0.12f, 0.08f), 0.9f); Mats[S::Boxes2] = LMA::Painted(FLinearColor(0.1f, 0.25f, 0.4f), 0.9f);
	Mats[S::Boxes3] = LMA::Surface("Fabric", FLinearColor(1.4f, 1.2f, 0.9f)); Mats[S::Paper] = LMA::Surface("Plaster", FLinearColor(1.4f, 1.3f, 1.05f));
	FinishBatch(B, Mats, true);
	// doors
	AddDoor("s_front", M3(Sh.Max.X, -140.55f, 0.12f), 0.f, 1.1f, 2.1f, LMA::Glass(0.5f, FLinearColor(0.2f, 0.22f, 0.2f)), 85.f, ELMItem::None, true);
	AddDoor("s_office", M3(-36.f, -137.45f, 0.12f), 0.f, 0.9f, 2.05f, LMA::Surface("WoodFloor", FLinearColor(0.7f, 0.65f, 0.55f)), 90.f);
	AddDoor("s_workshop", M3(-34.0f, Sh.Min.Y, 0.12f), -90.f, 1.0f, 2.05f, LMA::Surface("Metal"), -90.f, ELMItem::KeyWorkshop, true);
	// canopy lights, the shop's strip light, the pumps' screens: dead until the generator runs
	for (float Ly : { -144.f, -140.f, -136.f })
	{
		UPointLightComponent* L = AddLight(M3(-15.f, Ly, 4.45f), FLinearColor(0.85f, 0.92f, 1.f), 0.f, 9.f, Ly == -140.f, 0.f, false);
		StationLights.Add(L);
		UMaterialInstanceDynamic* G = UMaterialInstanceDynamic::Create(LMA::Master("Glow"), this);
		if (G) { G->SetVectorParameterValue("Color", FLinearColor(0.85f, 0.92f, 1.f)); G->SetScalarParameterValue("Strength", 0.f); }
		FLMMeshBuilder Pn(1);
		Pn.AddBox(0, FTransform(M3(-15.f, Ly, 4.53f)), M3(1.2f, 0.3f, 0.05f));
		FinishBatch(Pn, { G }, false);
		StationGlows.Add(G);
	}
	StationLights.Add(AddLight(M3(-33.f, -139.f, 2.9f), FLinearColor(0.8f, 0.95f, 0.85f), 0.f, 9.f, true, 0.f, false));
	// the generator outside (NightFall3D's), a street lamp by the road (NightFall3D's), the sign pole
	GeneratorPos = M3(-44.f, -131.f, 0.05f);
	Prop("generator", GeneratorPos, 90.f, 1.f, M3(1.6f, 1.0f, 1.2f));
	AddIA("generator", "generator", GeneratorPos + M3(1.0f, 0, 0.8f), TEXT("المولّد"), 200.f);
	Prop("kw_light", M3(-6.5f, -152.f, 0.f), 90.f, 1.f, M3(0.4f, 0.4f, 9.f));
	AddLight(M3(-5.6f, -152.f, 8.6f), FLinearColor(1.f, 0.75f, 0.45f), 2200.f, 18.f, true, 4.f, true);
	FLMMeshBuilder Sg(2);
	Sg.AddCylinder(0, FTransform(M3(-8.f, -128.f, 0.f)), 15.f, 15.f, 700.f, 10);
	Sg.AddBox(1, FTransform(M3(-8.f, -128.f, 7.4f)), M3(0.3f, 3.2f, 1.6f));
	FinishBatch(Sg, { LMA::Surface("Metal"), LMA::Painted(FLinearColor(0.6f, 0.6f, 0.57f)) }, true);
	Collider(M3(-8.f, -128.f, 3.5f), M3(0.3f, 0.3f, 7.f), FRotator::ZeroRotator, "metal");
	SignQuad("T_Sign_Desert", M3(-7.83f, -128.f, 7.4f), 0.f, FVector2D(310, 150));
	// item spots
	for (const FVector& P : { M3(-30.5f, -136.4f, 1.17f), M3(-30.5f, -138.6f, 1.17f), M3(-33.5f, -143.6f, 1.85f), M3(-33.f, -142.7f, 0.16f),
		M3(-38.5f, -144.2f, 0.16f), M3(-39.5f, -138.3f, 0.8f), M3(-37.f, -135.6f, 1.42f), M3(-28.3f, -136.1f, 1.92f) })
		AddSpot("shop", P);
	for (const FVector& P : { M3(-39.6f, -153.f, 1.02f), M3(-38.6f, -152.8f, 1.02f), M3(-40.4f, -149.6f, 1.5f), M3(-32.f, -153.5f, 1.02f), M3(-36.5f, -147.5f, 0.16f) })
		AddSpot("workshop", P);
	for (const FVector& P : { M3(-12.f, -133.f, 0.1f), M3(-44.f, -134.5f, 0.1f), M3(-25.f, -158.f, 0.1f), M3(-17.f, -147.5f, 0.1f) })
		AddSpot("lot", P);
}

// ===================================================================== the tunnel
namespace T { enum { Concrete, Dark, Stripe, Rust, Metal, Wood, Black, Cable, Water, Screen, Paper, N }; }

void ALMWorld::Tunnel()
{
	FLMMeshBuilder B(T::N);
	B.Tile[T::Concrete] = 2.f; B.Tile[T::Dark] = 2.f; B.Tile[T::Stripe] = 1.f;
	const float Y = LM::TunnelZ, Hh = 3.2f, Cx = LM::TunnelX, Half = 1.6f;
	// ---- ramps (A at the north, B at the south)
	auto Ramp = [&](const FBox2D& R, bool bDownToSouth)
	{
		const float TopY = bDownToSouth ? R.Max.Y : R.Min.Y, BotY = bDownToSouth ? R.Min.Y : R.Max.Y;
		const float Run = FMath::Abs(TopY - BotY);
		const float Ang = FMath::RadiansToDegrees(FMath::Atan2(-Y, Run));
		const float RCx = R.GetCenter().X;
		const FRotator Slope(0, 0, 0);
		const float Len = FMath::Sqrt(Run * Run + Y * Y) + 0.4f;
		const FRotator Pitch(bDownToSouth ? Ang : -Ang, 90.f, 0);  // along Y, tilted
		Box(B, T::Dark, M3(RCx, (TopY + BotY) * 0.5f, Y * 0.5f - 0.15f), M3(Len, R.GetSize().X - 0.6f, 0.3f), Pitch, "concrete");
		for (float Sx : { R.Min.X + 0.15f, R.Max.X - 0.15f })
			Box(B, T::Concrete, M3(Sx, (TopY + BotY) * 0.5f, (Y + 1.f) * 0.5f), M3(0.3f, Run, -Y + 1.f), FRotator::ZeroRotator, "concrete");
		Box(B, T::Concrete, M3(RCx, BotY + (bDownToSouth ? 0.2f : -0.2f), -1.2f), M3(R.GetSize().X, 0.4f, 3.2f), FRotator::ZeroRotator, "concrete");
		for (float Gx : { R.Min.X + 0.4f, R.Max.X - 0.4f }) Box(B, T::Rust, M3(Gx, TopY, 1.3f), M3(0.15f, 0.15f, 2.6f), FRotator::ZeroRotator, "metal");
		B.AddBox(T::Rust, FTransform(M3(RCx, TopY, 2.55f)), M3(R.GetSize().X - 0.6f, 0.15f, 0.15f));
		SignQuad("T_Sign_Tunnel", M3(RCx, TopY + (bDownToSouth ? 0.12f : -0.12f), 2.85f), bDownToSouth ? 90.f : -90.f, FVector2D(240, 40));
		AddSpot("forest_near_tunnel", GroundAt(RCx + 6.f, TopY + (bDownToSouth ? 6.f : -6.f)));
		(void)Slope;
	};
	Ramp(RampA, true);
	Ramp(RampB, false);
	// ---- main corridor
	const float Za = -241.f, Zb = -299.f;
	Box(B, T::Dark, M3(Cx, (Za + Zb) * 0.5f, Y - 0.1f), M3(2 * Half + 0.4f, Za - Zb, 0.2f), FRotator::ZeroRotator, "concrete");
	Box(B, T::Dark, M3(Cx, (Za + Zb) * 0.5f, Y + Hh + 0.12f), M3(2 * Half + 0.4f, Za - Zb, 0.25f), FRotator::ZeroRotator, "concrete");
	Wall(B, T::Concrete, false, Cx + Half, Zb, Za, Y, Hh, 0.25f, { Op(-257.f, 1.2f, 2.2f), Op(-288.f, 1.2f, 2.2f) }, "concrete");
	Wall(B, T::Concrete, false, Cx - Half, Zb, Za, Y, Hh, 0.25f, { Op(-271.f, 1.2f, 2.2f), Op(-290.f, 2.4f, 2.4f) }, "concrete");
	// a yellow-and-black hazard band along both walls, and a floor drain every few metres (NightFall3D's drains)
	for (float Sx : { Cx + Half - 0.13f, Cx - Half + 0.13f })
		for (float Yy = Zb + 1.f; Yy < Za - 0.5f; Yy += 1.2f)
			B.AddBox(T::Stripe, FTransform(FRotator(0, 0, 0), M3(Sx, Yy, Y + 0.45f)), M3(0.01f, 0.6f, 0.25f));
	for (float Yy = Zb + 4.f; Yy < Za; Yy += 9.f) Prop("drain", M3(Cx, Yy, Y + 0.01f), 0.f, 1.f);
	// pipes and a cable tray along the ceiling, junction boxes
	for (float Sd : { -1.f, 1.f })
		B.AddCylinder(T::Rust, FTransform(FRotator(-90, 90, 0), M3(Cx + Sd * (Half - 0.25f), Zb, Y + Hh - 0.3f)), 9.f, 9.f, (Za - Zb) * 100.f, 10, false);
	B.AddBox(T::Metal, FTransform(M3(Cx + Half - 0.55f, (Za + Zb) * 0.5f, Y + Hh - 0.55f)), M3(0.3f, Za - Zb, 0.05f));
	for (int32 k = 0; k < 4; ++k) B.AddCylinder(T::Cable, FTransform(FRotator(-90, 90, 0), M3(Cx + Half - 0.65f + k * 0.07f, Zb, Y + Hh - 0.5f)), 1.5f, 1.5f, (Za - Zb) * 100.f, 5, false);
	for (float Yy = Zb + 6.f; Yy < Za; Yy += 12.f) B.AddBox(T::Metal, FTransform(M3(Cx - Half + 0.18f, Yy, Y + 1.5f)), M3(0.15f, 0.5f, 0.7f));
	// puddles that catch the light
	for (int32 k = 0; k < 5; ++k) B.AddBox(T::Water, FTransform(FRotator(0, Rng.FRandRange(0, 180), 0), M3(Cx + Rng.FRandRange(-0.8f, 0.8f), Rng.FRandRange(Zb + 3, Za - 3), Y + 0.012f)), M3(Rng.FRandRange(0.8f, 1.8f), Rng.FRandRange(1.f, 2.5f), 0.004f));
	auto Room = [&](const FBox2D& R, bool bCorridorOnMinX)
	{
		Box(B, T::Dark, M3(R.GetCenter().X, R.GetCenter().Y, Y - 0.1f), M3(R.GetSize().X, R.GetSize().Y, 0.2f), FRotator::ZeroRotator, "concrete");
		Box(B, T::Dark, M3(R.GetCenter().X, R.GetCenter().Y, Y + Hh + 0.12f), M3(R.GetSize().X + 0.4f, R.GetSize().Y + 0.4f, 0.25f), FRotator::ZeroRotator, "concrete");
		Wall(B, T::Concrete, false, bCorridorOnMinX ? R.Max.X : R.Min.X, R.Min.Y, R.Max.Y, Y, Hh, 0.25f, {}, "concrete");
		Wall(B, T::Concrete, true, R.Min.Y, R.Min.X, R.Max.X, Y, Hh, 0.25f, {}, "concrete");
		Wall(B, T::Concrete, true, R.Max.Y, R.Min.X, R.Max.X, Y, Hh, 0.25f, {}, "concrete");
	};
	// ---- storage (east): NightFall3D's lockers, shelving with crates
	const FBox2D St(FVector2D(Cx + Half, -262.f), FVector2D(Cx + Half + 8.f, -252.f));
	Room(St, true);
	for (int32 i = 0; i < 3; ++i)
	{
		const float Ly = -260.5f + i * 1.2f;
		Prop("locker", M3(St.Max.X - 0.4f, Ly, Y), -90.f, 1.f, M3(0.6f, 0.6f, 1.9f));
		AddHide(FName(*FString::Printf(TEXT("t_locker%d"), i)), M3(St.Max.X - 1.1f, Ly, Y), M3(St.Max.X - 0.4f, Ly, Y + 1.6f), 180.f, TEXT("اختبئ في الخزانة"));
	}
	Box(B, T::Metal, M3(Cx + 4.f, -253.f, Y + 0.9f), M3(2.4f, 0.5f, 1.8f), FRotator::ZeroRotator, "metal");
	for (int32 Lv = 0; Lv < 3; ++Lv) for (int32 k = 0; k < 4; ++k) B.AddBox(T::Wood, FTransform(FRotator(0, Rng.FRandRange(-6.f, 6.f), 0), M3(Cx + 3.0f + k * 0.6f, -253.f, Y + 0.3f + Lv * 0.6f)), M3(0.45f, 0.4f, 0.35f));
	AddDoor("t_storage", M3(Cx + Half, -257.55f, Y), 0.f, 1.1f, 2.1f, LMA::Surface("Rust"), -85.f, ELMItem::None, true);
	// ---- maintenance (west): workbench, drums, tool cabinet, the puzzle's clue board
	const FBox2D Mt(FVector2D(Cx - Half - 8.f, -276.f), FVector2D(Cx - Half, -266.f));
	Room(Mt, false);
	Box(B, T::Wood, M3(Mt.Min.X + 0.6f, -272.f, Y + 0.45f), M3(0.8f, 3.f, 0.9f), FRotator::ZeroRotator, "wood");
	for (int32 i = 0; i < 2; ++i) { const FVector D = M3(Mt.Min.X + 1.f + i * 0.9f, -267.f, Y); B.AddCylinder(T::Rust, FTransform(D), 35.f, 35.f, 100.f, 12); Collider(D + FVector(0, 0, 50), FVector(70, 70, 100), FRotator::ZeroRotator, "metal"); }
	Box(B, T::Metal, M3(Mt.Min.X + 0.3f, -274.5f, Y + 1.1f), M3(0.5f, 3.f, 2.2f), FRotator::ZeroRotator, "metal");
	AddDoor("t_maint", M3(Cx - Half, -271.55f, Y), 0.f, 1.1f, 2.1f, LMA::Surface("Rust"), 85.f, ELMItem::None, true);
	B.AddBox(T::Wood, FTransform(M3(Mt.Min.X + 0.15f, -269.f, Y + 1.7f)), M3(0.05f, 1.4f, 0.9f));
	{
		FLMMeshBuilder Cl(1);
		const FVector Cc = M3(Mt.Min.X + 0.19f, -269.f, Y + 1.7f);
		Cl.AddQuad(0, Cc + FVector(0, -65, -40), Cc + FVector(0, 65, -40), Cc + FVector(0, 65, 40), Cc + FVector(0, -65, 40), FVector(1, 0, 0), FColor::White, false, FVector2D(0, 1), FVector2D(1, 0));
		UMaterialInstanceDynamic* CM = UMaterialInstanceDynamic::Create(LMA::Master("Surface"), this);
		FinishBatch(Cl, { CM }, false, 40.f);
		ClueText = nullptr;
		ClueMat = CM;
	}
	AddIA("clue_board", "clue", M3(Mt.Min.X + 0.5f, -269.f, Y + 1.6f), TEXT("لوحة الترتيب"), 180.f);
	// ---- control room (east, locked): consoles with screens, the breaker panel, the main lever
	const FBox2D Cr(FVector2D(Cx + Half, -294.f), FVector2D(Cx + Half + 10.f, -282.f));
	Room(Cr, true);
	AddDoor("t_control", M3(Cx + Half, -288.55f, Y), 0.f, 1.1f, 2.1f, LMA::Surface("Metal"), -85.f, ELMItem::KeyControl, true);
	const float Pw = Cr.Max.X - 0.15f;
	Box(B, T::Metal, M3(Pw, -288.f, Y + 1.5f), M3(0.15f, 3.f, 1.6f), FRotator::ZeroRotator, "metal");
	for (int32 i = 0; i < 4; ++i)
	{
		const float Sz = -289.1f + i * 0.75f;
		B.AddBox(T::Black, FTransform(M3(Pw - 0.12f, Sz, Y + 1.55f)), M3(0.12f, 0.22f, 0.35f));
		USceneComponent* Hd = NewObject<USceneComponent>(this);
		Hd->SetupAttachment(Root);
		Hd->SetWorldLocation(M3(Pw - 0.18f, Sz, Y + 1.55f));
		Hd->RegisterComponent();
		FLMMeshBuilder Hm(1);
		Hm.AddBox(0, FTransform(FVector(-4, 0, 8)), FVector(12, 5, 20));
		UStaticMeshComponent* HmC = AddMesh(Hm.BuildStaticMesh(this, { LMA::Painted(FLinearColor(0.4f, 0.05f, 0.04f)) }), FTransform::Identity, false, 0.f);
		if (HmC) { HmC->SetMobility(EComponentMobility::Movable); HmC->AttachToComponent(Hd, FAttachmentTransformRules::SnapToTargetNotIncludingScale); }
		Hd->SetWorldRotation(FRotator(0, 0, 0));
		Hd->SetRelativeRotation(FRotator(-30, 0, 0));
		SwitchHandles.Add(Hd);
		Text3D(FString::FromInt(i + 1), M3(Pw - 0.09f, Sz, Y + 1.92f), 180.f, 10.f, FColor(220, 205, 150));
		AddIA(FName(*FString::Printf(TEXT("switch%d"), i)), "switch", M3(Pw - 0.3f, Sz, Y + 1.55f), FString::Printf(TEXT("مفتاح %d"), i + 1), 150.f, NAME_None, i);
	}
	LeverHandle = NewObject<USceneComponent>(this);
	LeverHandle->SetupAttachment(Root);
	LeverHandle->SetWorldLocation(M3(Pw - 0.2f, -286.f, Y + 1.2f));
	LeverHandle->RegisterComponent();
	{
		FLMMeshBuilder Lv(1);
		Lv.AddCylinder(0, FTransform(FVector::ZeroVector), 3.f, 3.f, 70.f, 8);
		UStaticMeshComponent* LvC = AddMesh(Lv.BuildStaticMesh(this, { LMA::Painted(FLinearColor(0.55f, 0.42f, 0.05f)) }), FTransform::Identity, false, 0.f);
		if (LvC) { LvC->SetMobility(EComponentMobility::Movable); LvC->AttachToComponent(LeverHandle, FAttachmentTransformRules::SnapToTargetNotIncludingScale); }
		LeverHandle->SetRelativeRotation(FRotator(0, 0, 35));
	}
	LeverPos = M3(Pw - 0.4f, -286.f, Y + 1.3f);
	AddIA("lever", "lever", LeverPos, TEXT("ذراع التشغيل الرئيسي"), 160.f);
	PanelLamp = AddLight(M3(Pw - 0.6f, -288.f, Y + 2.4f), FLinearColor(1.f, 0.25f, 0.15f), 220.f, 5.f, false, 0.f, true);
	for (int32 k = 0; k < 3; ++k)                                                                                      // consoles with dead screens
	{
		const FVector Cc = M3(Cx + 4.0f + k * 1.6f, -293.5f, Y);
		Box(B, T::Metal, Cc + FVector(0, 0, 45), FVector(140, 70, 90), FRotator::ZeroRotator, "metal");
		B.AddBox(T::Screen, FTransform(FRotator(-20, 0, 0), Cc + FVector(0, 30, 110)), FVector(110, 4, 50));
		for (int32 b = 0; b < 8; ++b) B.AddBox(T::Black, FTransform(Cc + FVector(-50 + b * 14, -10, 92)), FVector(8, 8, 3));
	}
	Box(B, T::Metal, M3(Cx + 6.5f, -284.f, Y + 0.4f), M3(1.6f, 0.8f, 0.8f), FRotator::ZeroRotator, "metal");          // desk
	B.AddBox(T::Paper, FTransform(FRotator(0, 15, 0), M3(Cx + 6.4f, -284.2f, Y + 0.81f)), M3(0.3f, 0.21f, 0.01f));
	Box(B, T::Metal, M3(Cx + 9.f, -292.5f, Y + 0.6f), M3(0.7f, 2.f, 1.2f), FRotator::ZeroRotator, "metal");
	Prop("blood_pool", M3(Cx + 5.5f, -287.f, Y + 0.01f), 40.f, 1.3f);
	Prop("blood_smear", M3(Cx + 2.2f, -287.5f, Y + 0.01f), 90.f, 1.6f);
	// ---- the collapsed passage (west): rubble you cannot pass
	for (int32 i = 0; i < 9; ++i)
	{
		const FVector Rp = M3(Cx - Half - 1.2f - Rng.FRand() * 1.6f, -290.f + Rng.FRandRange(-1.f, 1.f), Y + 0.3f + Rng.FRand() * 0.6f);
		B.AddBox(T::Dark, FTransform(FRotator(Rng.FRandRange(0, 60), Rng.FRandRange(0, 360), Rng.FRandRange(0, 60)), Rp), M3(Rng.FRandRange(0.6f, 1.4f), Rng.FRandRange(0.6f, 1.4f), Rng.FRandRange(0.4f, 1.f)));
	}
	Box(B, T::Dark, M3(Cx - Half - 2.6f, -290.f, Y + Hh * 0.5f), M3(3.f, 3.f, Hh), FRotator::ZeroRotator, "concrete");
	TArray<UMaterialInterface*> Mats;
	Mats.SetNum(T::N);
	Mats[T::Concrete] = LMA::Surface("Concrete", FLinearColor(0.8f, 0.8f, 0.78f)); Mats[T::Dark] = LMA::Surface("Concrete", FLinearColor(0.45f, 0.45f, 0.45f));
	Mats[T::Stripe] = LMA::Painted(FLinearColor(0.5f, 0.38f, 0.04f), 0.8f); Mats[T::Rust] = LMA::Surface("Rust"); Mats[T::Metal] = LMA::Surface("Metal");
	Mats[T::Wood] = LMA::Surface("WoodFloor", FLinearColor(0.75f, 0.68f, 0.55f)); Mats[T::Black] = LMA::Painted(FLinearColor(0.02f, 0.02f, 0.02f), 0.5f);
	Mats[T::Cable] = LMA::Painted(FLinearColor(0.01f, 0.01f, 0.01f), 0.6f); Mats[T::Water] = LMA::Painted(FLinearColor(0.01f, 0.012f, 0.015f), 0.04f, 0.3f);
	Mats[T::Screen] = LMA::Painted(FLinearColor(0.01f, 0.015f, 0.02f), 0.1f); Mats[T::Paper] = LMA::Surface("Plaster", FLinearColor(1.4f, 1.3f, 1.05f));
	FinishBatch(B, Mats, true);
	// emergency lights: some dead, some flickering
	for (int32 i = 0; i < 7; ++i)
	{
		const float Ly = Za - 4.f - i * 8.f;
		const bool bOn = Rng.FRand() < 0.65f;
		TunnelLights.Add(AddLight(M3(Cx + Half - 0.3f, Ly, Y + Hh - 0.2f), FLinearColor(1.f, 0.35f, 0.2f), bOn ? 180.f : 0.f, 7.f, false, bOn && Rng.FRand() < 0.5f ? 2.5f : 0.f, true));
	}
	AddLight(M3(St.GetCenter().X, St.GetCenter().Y, Y + Hh - 0.2f), FLinearColor(1.f, 0.85f, 0.6f), 70.f, 6.f, false, 6.f, true);
	AddNote("note_tunnel", M3(Cx + 6.4f, -284.2f, Y + 0.82f), TEXT("تقرير الصيانة"),
		TEXT("«الحاجز يرفع لما تكون المفاتيح الأربعة على الترتيب الصحيح ثم يُسحب الذراع. الترتيب مكتوب على اللوحة في غرفة الصيانة. ترتيب خاطئ = شرارة وصوت عالي. لا تكرّرها كثيراً، هو يسمع.»"));
	for (const FVector& P : { M3(Cx + 4.f, -253.f, Y + 1.82f), M3(Cx + 6.5f, -259.f, Y + 0.05f), M3(Mt.Min.X + 0.6f, -271.5f, Y + 0.92f),
		M3(Mt.Min.X + 0.6f, -273.f, Y + 0.92f), M3(Mt.Min.X + 3.f, -275.f, Y + 0.05f), M3(Cx + 0.6f, -280.f, Y + 0.05f),
		M3(Cx + 9.f, -292.5f, Y + 1.22f), M3(Cx - 0.8f, -262.f, Y + 0.05f) })
		AddSpot("tunnel", P);
}

// ===================================================================== the barrier: NightFall3D's concrete barriers, an abandoned police SUV
void ALMWorld::Barrier()
{
	const float Z = LM::BarrierY;
	FLMMeshBuilder B(3);
	BarrierGate = NewObject<USceneComponent>(this);
	BarrierGate->SetupAttachment(Root);
	BarrierGate->SetWorldLocation(M3(0, Z, 0));
	BarrierGate->RegisterComponent();
	FLMMeshBuilder G(2);
	G.AddBox(0, FTransform(FVector(0, 0, 190)), FVector(1040, 25, 25));
	G.AddBox(0, FTransform(FVector(0, 0, 35)), FVector(1040, 25, 25));
	for (int32 i = 0; i < 11; ++i) G.AddBox(0, FTransform(FVector(-500 + i * 100, 0, 112)), FVector(12, 12, 160));
	G.AddBox(1, FTransform(FVector(0, 15, 120)), FVector(1040, 5, 35));
	UStaticMeshComponent* GC = AddMesh(G.BuildStaticMesh(this, { LMA::Surface("Rust"), LMA::Painted(FLinearColor(0.55f, 0.42f, 0.05f)) }), FTransform::Identity, true, 0.f);
	if (GC) { GC->SetMobility(EComponentMobility::Movable); GC->AttachToComponent(BarrierGate, FAttachmentTransformRules::SnapToTargetNotIncludingScale); }
	UBoxComponent* GB = NewObject<UBoxComponent>(this);
	GB->SetBoxExtent(FVector(520, 25, 110));
	GB->SetCollisionProfileName(TEXT("BlockAll"));
	GB->ComponentTags.Add("metal");
	GB->SetupAttachment(BarrierGate);
	GB->SetRelativeLocation(FVector(0, 0, 110));
	GB->RegisterComponent();
	for (float Sx : { -5.6f, 5.6f }) Box(B, 0, M3(Sx, Z, 0.8f), M3(1.f, 1.f, 1.6f), FRotator::ZeroRotator, "concrete");
	// a row of NightFall3D's concrete road barriers each side, then a log fence through the forest
	for (float Sd : { -1.f, 1.f })
	{
		for (int32 k = 0; k < 4; ++k) Prop("kw_barrier", M3(Sd * (7.2f + k * 2.1f), Z, 0.f), 0.f, 1.f, M3(2.f, 1.06f, 1.52f), "concrete");
		const float Xa = Sd * 15.6f, Xb = Sd * 70.f;
		const float Cxx = (Xa + Xb) * 0.5f, Len = FMath::Abs(Xb - Xa);
		B.AddCylinder(1, FTransform(FRotator(-90.f * Sd, 0, 0), M3(Xa, Z, 0.45f)), 32.f, 36.f, Len * 100.f, 8, true);
		Collider(M3(Cxx, Z, 0.75f), M3(Len, 0.8f, 1.5f), FRotator::ZeroRotator, "wood", true);
		for (int32 i = 0; i < int32(Len / 4.f); ++i) B.AddCylinder(1, FTransform(M3(Xa + Sd * (2.f + i * 4.f), Z - 0.35f, 0.f)), 12.f, 10.f, 170.f, 6);
	}
	B.AddCylinder(1, FTransform(FRotator(-90, 30, 0), M3(4.f, Z + 0.5f, 0.5f)), 50.f, 35.f, 1300.f, 8);   // a fallen tree across the shoulder
	FinishBatch(B, { LMA::Surface("Concrete"), LMA::Surface("Bark"), LMA::Surface("Rust") }, true);
	SignQuad("T_Sign_Barrier", M3(0, Z + 0.25f, 2.6f), 90.f, FVector2D(220, 80));
	BarrierLamp = AddLight(M3(5.6f, Z + 0.4f, 2.f), FLinearColor(1.f, 0.2f, 0.1f), 400.f, 9.f, false, 1.4f, true);
	// a police SUV left with its doors open by the barrier (NightFall3D's), its light bar long dead
	Prop("police_suv", M3(-9.5f, Z + 7.f, 0.f), 160.f, 1.f, M3(1.8f, 4.6f, 1.6f));
	AddSpot("barrier", M3(7.5f, Z + 4.f, 0.1f));
	AddSpot("roadside", M3(-8.f, Z + 9.f, 0.1f));
}

void ALMWorld::SetBarrierOpen(bool bOpen, bool bInstant)
{
	BarrierTarget = bOpen ? 1.f : 0.f;
	if (bInstant) { BarrierOpen = BarrierTarget; if (BarrierGate) BarrierGate->SetRelativeLocation(FVector(BarrierOpen * 1060.f, 0, 0)); }
	if (bOpen && BarrierLamp)
	{
		BarrierLamp->SetLightColor(FLinearColor(0.2f, 1.f, 0.35f));
		for (FLMFlicker& F : Flickers) if (F.Light.Get() == BarrierLamp) { F.Speed = 0.f; F.Base = 400.f; }
	}
}

// ===================================================================== roadside: poles, wires, signs, NightFall3D's wrecks and ravens
void ALMWorld::Sign(float Yy, int32 Side, const FString& Tex, FLinearColor Col)
{
	const float X = LM::RoadX(Yy) + Side * 5.2f;
	const FVector G = GroundAt(X, Yy);
	FLMMeshBuilder B(2);
	B.AddCylinder(0, FTransform(G), 5.f, 5.f, 260.f, 6);
	B.AddBox(1, FTransform(G + FVector(0, -3, 250)), FVector(164, 4, 104));
	FinishBatch(B, { LMA::Surface("Metal"), LMA::Painted(Col, 0.4f, 0.2f) }, true, 120.f);
	// the face looks north, at the car coming down the road
	SignQuad(*Tex, G + FVector(0, 0.5f, 250), 90.f, FVector2D(160, 100));
}

// A quad textured with one of the pre-drawn Arabic signs (Tools/make_signs: Godot renders the text).
void ALMWorld::SignQuad(FName Tex, const FVector& Center, float YawDeg, const FVector2D& SizeCm)
{
	const FRotator R(0, YawDeg, 0);
	const FVector Rt = R.RotateVector(FVector(0, 1, 0)) * SizeCm.X * 0.5f;   // the quad's width runs along its local Y
	const FVector Up(0, 0, SizeCm.Y * 0.5f);
	const FVector N = R.RotateVector(FVector(1, 0, 0));
	FLMMeshBuilder Q(1);
	Q.AddQuad(0, Center - Rt - Up, Center + Rt - Up, Center + Rt + Up, Center - Rt + Up, N, FColor::White, false, FVector2D(0, 1), FVector2D(1, 0));
	UMaterialInstanceDynamic* M = UMaterialInstanceDynamic::Create(LMA::Master("Surface"), this);
	if (M)
	{
		if (UTexture2D* T = LMA::Tex(Tex)) M->SetTextureParameterValue("BaseTex", T);
		M->SetScalarParameterValue("RoughMul", 0.8f);
	}
	FinishBatch(Q, { M }, false, 150.f);
}

void ALMWorld::Roadside()
{
	FLMMeshBuilder P(2);
	P.Tile[0] = 1.f;
	TArray<FVector> Poles;
	for (float Y = LM::RoadStartY; Y > LM::RoadEndY; Y -= 36.f)
	{
		const FVector G = GroundAt(LM::RoadX(Y) + 8.2f, Y);
		P.AddCylinder(0, FTransform(FRotator(Rng.FRandRange(-2.f, 2.f), 0, Rng.FRandRange(-2.f, 2.f)), G), 17.f, 13.f, 850.f, 7);
		P.AddBox(0, FTransform(G + FVector(0, 0, 790)), FVector(160, 12, 12));
		Collider(G + FVector(0, 0, 300), FVector(40, 40, 600), FRotator::ZeroRotator, "wood", true);
		Poles.Add(G);
	}
	// sagging wires between the poles (a broken span here and there)
	for (int32 i = 0; i + 1 < Poles.Num(); ++i)
	{
		if (Rng.FRand() < 0.06f) continue;
		for (float Wx : { -65.f, 65.f })
		{
			const FVector A = Poles[i] + FVector(Wx, 0, 790), E = Poles[i + 1] + FVector(Wx, 0, 790);
			FVector Prev = A;
			for (int32 s = 1; s <= 6; ++s)
			{
				const float F = s / 6.f;
				const FVector Q = FMath::Lerp(A, E, F) - FVector(0, 0, 90.f * FMath::Sin(F * PI));
				const FVector D = Q - Prev;
				P.AddCylinder(1, FTransform(FRotationMatrix::MakeFromZ(D.GetSafeNormal()).Rotator(), Prev), 1.5f, 1.5f, D.Size(), 3, false);
				Prev = Q;
			}
		}
	}
	FinishBatch(P, { LMA::Surface("Bark"), LMA::Painted(FLinearColor(0.01f, 0.01f, 0.01f)) }, false, 150.f);
	Sign(980.f, -1, TEXT("T_Sign_City42"), FLinearColor(0.08f, 0.25f, 0.12f));
	Sign(760.f, -1, TEXT("T_Sign_Animals"), FLinearColor(0.45f, 0.33f, 0.05f));
	Sign(420.f, -1, TEXT("T_Sign_Speed"), FLinearColor(0.45f, 0.45f, 0.42f));
	Sign(120.f, 1, TEXT("T_Sign_Station"), FLinearColor(0.08f, 0.17f, 0.4f));
	Sign(-260.f, -1, TEXT("T_Sign_Closed"), FLinearColor(0.5f, 0.08f, 0.05f));
	Sign(-420.f, -1, TEXT("T_Sign_City38"), FLinearColor(0.08f, 0.25f, 0.12f));
	// abandoned vehicles (NightFall3D's wreck, its pickup and its old car)
	struct FWreck { FVector2D P; float Yaw; FName M; };
	for (const FWreck& W : { FWreck{ FVector2D(7.8f, 540.f), -15.f, "car_ruin" }, FWreck{ FVector2D(-7.5f, 230.f), -165.f, "car_vintage" },
		FWreck{ FVector2D(-8.4f, -60.f), -195.f, "car_ruin" }, FWreck{ FVector2D(-24.f, -158.f), -70.f, "car_ruin" },
		FWreck{ FVector2D(8.f, -215.f), -9.f, "car_vintage" }, FWreck{ FVector2D(-9.f, -300.f), -150.f, "car_ruin" } })
	{
		const float X = W.P.X + LM::RoadX(W.P.Y);
		Prop(W.M, GroundAt(X, W.P.Y), W.Yaw, 1.f, M3(1.9f, 4.3f, 1.4f));
		AddSpot("roadside", GroundAt(X, W.P.Y, 0.1f) + FRotator(0, W.Yaw, 0).RotateVector(M3(1.6f, 0, 0)));
	}
	// NightFall3D's ravens, perched on a wreck, a pole, the porch roof
	Prop("raven", GroundAt(8.2f, 540.f, 1.5f), 40.f, 1.f);
	Prop("raven", M3(31.5f, -17.f, 3.1f), -120.f, 1.f);
	Prop("raven", Poles.Num() > 30 ? Poles[30] + FVector(60, 0, 798) : M3(0, 0, 0), 90.f, 1.f);
	// a mailbox at the house turn-off
	FLMMeshBuilder Mb(1);
	Mb.AddBox(0, FTransform(M3(5.2f, -21.f, 1.1f)), M3(0.4f, 0.5f, 0.3f));
	Mb.AddCylinder(0, FTransform(M3(5.2f, -21.f, 0.f)), 4.f, 4.f, 100.f, 6);
	FinishBatch(Mb, { LMA::Surface("Rust") }, true, 80.f);
}

// ===================================================================== the camp: someone else's last night (NightFall3D's tent and fire pit)
void ALMWorld::Camp()
{
	const FVector2D C = CampRect.GetCenter();
	Prop("tent", GroundAt(C.X - 2.f, C.Y + 2.f), 35.f, 0.45f, M3(4.f, 4.f, 2.5f), "fabric");
	Prop("campfire", GroundAt(C.X + 2.5f, C.Y - 1.5f), 0.f, 1.f);
	Prop("blood_smear", GroundAt(C.X + 4.f, C.Y + 1.f, 0.02f), 70.f, 2.f);
	FLMMeshBuilder B(2);
	for (int32 k = 0; k < 3; ++k)                       // logs to sit on round the cold fire
	{
		const float A = k * 120.f + 20.f;
		const FVector P = GroundAt(C.X + 2.5f + FMath::Cos(FMath::DegreesToRadians(A)) * 1.8f, C.Y - 1.5f + FMath::Sin(FMath::DegreesToRadians(A)) * 1.8f, 0.2f);
		B.AddCylinder(0, FTransform(FRotator(-90, A + 90.f, 0), P - FRotator(0, A + 90.f, 0).RotateVector(FVector(60, 0, 0))), 20.f, 18.f, 120.f, 8);
	}
	B.AddBox(1, FTransform(FRotator(0, 25, 0), GroundAt(C.X + 0.5f, C.Y - 3.5f, 0.15f)), FVector(70, 45, 30));    // a cooler
	FinishBatch(B, { LMA::Surface("Bark"), LMA::Painted(FLinearColor(0.1f, 0.18f, 0.35f)) }, true, 90.f);
	AddSpot("camp", GroundAt(C.X - 1.f, C.Y - 2.f, 0.1f));
	AddSpot("camp", GroundAt(C.X + 4.f, C.Y + 3.f, 0.1f));
	AddNote("note_camp", GroundAt(C.X + 1.f, C.Y - 0.5f, 0.05f), TEXT("ورقة مبلولة عند الخيمة"),
		TEXT("«اليوم الثاني. سمعنا خالد ينادي من بين الأشجار يطلب مساعدة. رحنا له. خالد كان نايم في الخيمة طول الوقت.»"));
}

// ===================================================================== switches the rules flip
void ALMWorld::SetStationPower(bool bOn)
{
	for (int32 i = 0; i < StationLights.Num(); ++i)
		if (StationLights[i]) StationLights[i]->SetIntensity(bOn ? (i < 3 ? 2400.f : 900.f) : 0.f);
	for (UMaterialInstanceDynamic* G : StationGlows) if (G) G->SetScalarParameterValue("Strength", bOn ? 14.f : 0.f);
	if (bOn && StationLights.Num() > 3)
	{
		FLMFlicker F;
		F.Light = StationLights[3]; F.Base = 900.f; F.Speed = 5.f; F.Phase = 0.5f;
		Flickers.Add(F);
	}
}

void ALMWorld::SetRadioOn(bool bOn)
{
	if (RadioLight) RadioLight->SetIntensity(bOn ? 120.f : 0.f);
	if (RadioDial) RadioDial->SetScalarParameterValue("Strength", bOn ? 10.f : 0.f);
}

void ALMWorld::SetSwitch(int32 I, bool bUp)
{
	if (SwitchHandles.IsValidIndex(I) && SwitchHandles[I]) SwitchHandles[I]->SetRelativeRotation(FRotator(bUp ? 30.f : -30.f, 0, 0));
}

void ALMWorld::SetLever(bool bDown)
{
	if (LeverHandle) LeverHandle->SetRelativeRotation(FRotator(0, 0, bDown ? -35.f : 35.f));
}

void ALMWorld::SetTunnelPower(bool bOn)
{
	for (UPointLightComponent* L : TunnelLights) if (L && bOn) L->SetIntensity(260.f);
	if (PanelLamp) PanelLamp->SetLightColor(bOn ? FLinearColor(0.2f, 1.f, 0.35f) : FLinearColor(1.f, 0.25f, 0.15f));
}

void ALMWorld::SetClue(const FString& Bits)
{
	// the clue board shows one of the 16 pre-drawn boards (Scripts/make_signs: T_Clue_<bits>)
	if (ClueMat)
		if (UTexture2D* T = LMA::Tex(*FString::Printf(TEXT("T_Clue_%s"), *Bits))) ClueMat->SetTextureParameterValue("BaseTex", T);
}
