using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Animations;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

// 取り込み設定・AnimatorController・シーンをスクリプトで生成し、
// スタンドアロンプレイヤーを .cache/player/ へビルドする。
// 生成物は Assets/Generated/ と .cache/ に置き、Gitには入れない。
public static class Build
{
    const string InplaceFbx = "Assets/Imported/UAL1_Standard.fbx";
    const string RootFbx = "Assets/Imported/UAL1_Standard_RM.fbx";
    const string BodyA = "Assets/Imported/Superhero_Female_FullBody.fbx";
    const string BodyB = "Assets/Imported/Superhero_Male_FullBody.fbx";
    const string GenDir = "Assets/Generated";

    public static void Setup() { Run(); }

    static void Run()
    {
        foreach (string f in new[] { InplaceFbx, RootFbx, BodyA, BodyB })
        {
            if (!File.Exists(f))
            {
                Debug.LogError("BUILD_MISSING " + f + " (tools/fetch_assets.py を先に実行)");
                EditorApplication.Exit(2);
                return;
            }
            SetupImporter(f, f == RootFbx);
        }
        AssetDatabase.Refresh();
        foreach (string f in new[] { InplaceFbx, RootFbx, BodyA, BodyB })
        {
            var avatar = AssetDatabase.LoadAllAssetsAtPath(f).OfType<Avatar>().FirstOrDefault();
            if (avatar == null || !avatar.isValid || !avatar.isHuman)
            {
                Debug.LogError("BUILD_AVATAR_INVALID " + f);
                EditorApplication.Exit(3);
                return;
            }
            Debug.Log("BUILD_AVATAR_OK " + f);
        }

        float walk = NaturalSpeed("Walk_Loop");
        float jog = NaturalSpeed("Jog_Fwd_Loop");
        float crouch = NaturalSpeed("Crouch_Fwd_Loop");
        Debug.Log("BUILD_NATURAL walk=" + walk.ToString("F3") + " jog=" + jog.ToString("F3") + " crouch=" + crouch.ToString("F3"));

        Directory.CreateDirectory(GenDir);
        var ctrlSpeed = BuildController(GenDir + "/ControllerSpeed.controller", InplaceFbx, walk, jog, crouch);
        var ctrlRoot = BuildController(GenDir + "/ControllerRoot.controller", RootFbx, walk, jog, crouch);

        var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        var bootstrap = new GameObject("Bootstrap");
        var replay = bootstrap.AddComponent<Replay>();
        replay.bodyA = AssetDatabase.LoadAssetAtPath<GameObject>(BodyA);
        replay.bodyB = AssetDatabase.LoadAssetAtPath<GameObject>(BodyB);
        replay.controllerSpeed = ctrlSpeed;
        replay.controllerRoot = ctrlRoot;
        replay.walkSpeed = walk;
        replay.jogSpeed = jog;
        replay.crouchSpeed = crouch;
        string scenePath = GenDir + "/Main.unity";
        EditorSceneManager.SaveScene(scene, scenePath);

        string cacheDir = Path.GetFullPath(Path.Combine(Application.dataPath, "..", ".cache"));
        Directory.CreateDirectory(cacheDir);
        File.WriteAllText(Path.Combine(cacheDir, "natural.json"),
            "{\"walk\":" + walk.ToString("F4", System.Globalization.CultureInfo.InvariantCulture)
            + ",\"jog\":" + jog.ToString("F4", System.Globalization.CultureInfo.InvariantCulture)
            + ",\"crouch\":" + crouch.ToString("F4", System.Globalization.CultureInfo.InvariantCulture) + "}");
        var opts = new BuildPlayerOptions
        {
            scenes = new[] { scenePath },
            locationPathName = Path.Combine(cacheDir, "player", "unity-humanoid"),
            target = BuildTarget.StandaloneLinux64,
            options = BuildOptions.None
        };
        var report = BuildPipeline.BuildPlayer(opts);
        Debug.Log("BUILD_PLAYER result=" + report.summary.result + " size=" + report.summary.totalSize);
        EditorApplication.Exit(report.summary.result == UnityEditor.Build.Reporting.BuildResult.Succeeded ? 0 : 1);
    }

    static void SetupImporter(string path, bool rootMotion)
    {
        var imp = AssetImporter.GetAtPath(path) as ModelImporter;
        imp.animationType = ModelImporterAnimationType.Human;
        imp.avatarSetup = ModelImporterAvatarSetup.CreateFromThisModel;
        imp.optimizeGameObjects = false;
        imp.importCameras = false;
        imp.importLights = false;
        imp.materialImportMode = ModelImporterMaterialImportMode.None;
        var clips = imp.clipAnimations;
        if (clips == null || clips.Length == 0) clips = imp.defaultClipAnimations;
        foreach (var c in clips)
        {
            bool loop = c.name.Contains("_Loop");
            c.loopTime = loop;
            c.loopPose = loop;
            // 直進ロコモーションのroot回転は焼き込み、向きは制御側で決める
            c.lockRootRotation = true;
            c.lockRootHeightY = false;
            c.lockRootPositionXZ = !rootMotion;
            c.keepOriginalOrientation = true; // falseだとroot motionが斜めに進む（実測）
            c.keepOriginalPositionY = true;
            c.keepOriginalPositionXZ = false;
        }
        imp.clipAnimations = clips;
        imp.SaveAndReimport();
    }

    static AnimationClip FindClip(string path, string name)
    {
        var clip = AssetDatabase.LoadAllAssetsAtPath(path).OfType<AnimationClip>()
            .FirstOrDefault(c => c.name == "Armature|" + name);
        if (clip == null) Debug.LogError("BUILD_CLIP_MISSING " + path + " " + name);
        return clip;
    }

    // root motionクリップの自然速度を、女性体へ流して実測する
    static float NaturalSpeed(string clipName)
    {
        var clip = FindClip(RootFbx, clipName);
        string path = GenDir + "/Natural.controller";
        Directory.CreateDirectory(GenDir);
        if (AssetDatabase.LoadAssetAtPath<AnimatorController>(path) != null) AssetDatabase.DeleteAsset(path);
        var ctrl = AnimatorController.CreateAnimatorControllerAtPath(path);
        var sm = ctrl.layers[0].stateMachine;
        var state = sm.AddState("S");
        state.motion = clip;
        sm.defaultState = state;
        var body = AssetDatabase.LoadAssetAtPath<GameObject>(BodyA);
        var inst = UnityEngine.Object.Instantiate(body);
        var an = inst.GetComponent<Animator>();
        an.runtimeAnimatorController = ctrl;
        an.applyRootMotion = true;
        an.cullingMode = AnimatorCullingMode.AlwaysAnimate;
        int frames = Mathf.RoundToInt(clip.length * 60f) * 4;
        // 最初の1周期は捨てる
        int warm = Mathf.RoundToInt(clip.length * 60f);
        for (int i = 0; i < warm; i++) an.Update(1f / 60f);
        Vector3 start = inst.transform.position;
        for (int i = 0; i < frames; i++) an.Update(1f / 60f);
        Vector3 moved = inst.transform.position - start;
        moved.y = 0;
        float speed = moved.magnitude / (frames / 60f);
        UnityEngine.Object.DestroyImmediate(inst);
        return speed;
    }

    static AnimatorController BuildController(string path, string fbx, float walk, float jog, float crouch)
    {
        if (AssetDatabase.LoadAssetAtPath<AnimatorController>(path) != null) AssetDatabase.DeleteAsset(path);
        var ctrl = AnimatorController.CreateAnimatorControllerAtPath(path);
        ctrl.AddParameter("Speed", AnimatorControllerParameterType.Float);
        ctrl.AddParameter("Jump", AnimatorControllerParameterType.Bool);
        ctrl.AddParameter("Crouch", AnimatorControllerParameterType.Bool);
        var layers = ctrl.layers;
        layers[0].iKPass = true;
        ctrl.layers = layers;
        var sm = ctrl.layers[0].stateMachine;

        var locoTree = new BlendTree();
        locoTree.name = "LocomotionTree";
        locoTree.blendType = BlendTreeType.Simple1D;
        locoTree.blendParameter = "Speed";
        locoTree.useAutomaticThresholds = false;
        locoTree.AddChild(FindClip(fbx, "Idle_Loop"), 0f);
        locoTree.AddChild(FindClip(fbx, "Walk_Loop"), walk);
        locoTree.AddChild(FindClip(fbx, "Jog_Fwd_Loop"), jog);
        AssetDatabase.AddObjectToAsset(locoTree, ctrl);
        var loco = sm.AddState("Locomotion");
        loco.motion = locoTree;
        sm.defaultState = loco;

        var crouchTree = new BlendTree();
        crouchTree.name = "CrouchTree";
        crouchTree.blendType = BlendTreeType.Simple1D;
        crouchTree.blendParameter = "Speed";
        crouchTree.useAutomaticThresholds = false;
        crouchTree.AddChild(FindClip(fbx, "Crouch_Idle_Loop"), 0f);
        crouchTree.AddChild(FindClip(fbx, "Crouch_Fwd_Loop"), crouch);
        AssetDatabase.AddObjectToAsset(crouchTree, ctrl);
        var crouchState = sm.AddState("Crouch");
        crouchState.motion = crouchTree;

        var jumpState = sm.AddState("Jump");
        jumpState.motion = FindClip(fbx, "Jump_Loop");

        AddAnyTransition(sm, jumpState, "Jump", true);
        AddTransition(jumpState, loco, "Jump", false);
        AddAnyTransition(sm, crouchState, "Crouch", true);
        AddTransition(crouchState, loco, "Crouch", false);
        EditorUtility.SetDirty(ctrl);
        AssetDatabase.SaveAssets();
        return ctrl;
    }

    static void AddAnyTransition(AnimatorStateMachine sm, AnimatorState dst, string param, bool value)
    {
        var tr = sm.AddAnyStateTransition(dst);
        tr.AddCondition(value ? AnimatorConditionMode.If : AnimatorConditionMode.IfNot, 0, param);
        tr.duration = 0.1f;
        tr.hasExitTime = false;
        tr.canTransitionToSelf = false;
    }

    static void AddTransition(AnimatorState src, AnimatorState dst, string param, bool value)
    {
        var tr = src.AddTransition(dst);
        tr.AddCondition(value ? AnimatorConditionMode.If : AnimatorConditionMode.IfNot, 0, param);
        tr.duration = 0.1f;
        tr.hasExitTime = false;
    }
}
