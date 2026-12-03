using UnrealBuildTool;

public class LastMile : ModuleRules
{
	public LastMile(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
		PublicDependencyModuleNames.AddRange(new string[] {
			"Core", "CoreUObject", "Engine", "InputCore", "EnhancedInput",
			"Slate", "SlateCore", "ApplicationCore",
			"OnlineSubsystem", "OnlineSubsystemUtils",
			"MeshDescription", "StaticMeshDescription", "ProceduralMeshComponent",
			"AudioMixer", "NetCore", "Json", "JsonUtilities", "AnimGraphRuntime", "PhysicsCore"
		});
		PrivateDependencyModuleNames.AddRange(new string[] { "RenderCore", "RHI" });
		DynamicallyLoadedModuleNames.Add("OnlineSubsystemSteam");
		DynamicallyLoadedModuleNames.Add("OnlineSubsystemNull");
	}
}
