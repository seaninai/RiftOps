using UnrealBuildTool;

public class RiftOpsTarget : TargetRules
{
    public RiftOpsTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Game;
        DefaultBuildSettings = BuildSettingsVersion.V5;
        IncludeOrderVersion = EngineIncludeOrderVersion.Unreal5_6;
        ExtraModuleNames.Add("RiftOps");
    }
}
