using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using UnityEngine;
using UnityEngine.Animations.Rigging;

// 入力再生・計測・撮影の本体。スタンドアロンプレイヤーとして実行する
// （batchmodeのPlayModeはフレームが進まないことを実測したため）。
// 固定60fps（Time.captureFramerate）で、時刻ベースの入力表を再生する。
// 引数: -mode measure|preview -outdir <出力先>
public class Replay : MonoBehaviour
{
    public GameObject bodyA;
    public GameObject bodyB;
    public RuntimeAnimatorController controllerSpeed;
    public RuntimeAnimatorController controllerRoot;
    public float walkSpeed = 0.97f;
    public float jogSpeed = 2.6f;
    public float crouchSpeed = 0.74f;

    const float Dt = 1f / 60f;
    const float Accel = 6f;
    const float Decel = 8f;
    const float YawRate = 360f;

    string mode = "measure";
    string cacheDir;
    GameObject character;
    Animator animator;
    IkDriver ikDriver;
    Rig rig;
    TwoBoneIKConstraint ikLeft;
    TwoBoneIKConstraint ikRight;
    Transform ikTargetLeft;
    Transform ikTargetRight;
    Camera cam;
    RenderTexture rt;
    Texture2D tex;

    struct Segment
    {
        public string name;
        public float duration;
        public float targetSpeed;
        public float headingDeg;
        public bool crouch;
        public bool jump;
        public bool reset;
        public Vector3 resetPos;
        public float resetYaw;
    }

    struct Condition
    {
        public string body;
        public float scale;
        public string drive;
        public string ik;
        public string camera;
    }

    List<Condition> conditions = new List<Condition>();
    int condIndex = -1;
    List<Segment> timeline;
    int segIndex;
    float segTime;
    int frame;
    float currentSpeed;
    float currentParam;
    float yawDeg;
    float jumpY;
    float jumpVy;
    bool jumping;
    StreamWriter csv;
    Vector3 prevRootPos;
    string captureDir;

    public static float GroundHeight(Vector3 p, string mode)
    {
        float h = 0f;
        if (mode == "preview")
        {
            if (p.z >= -29f && p.z <= -21f)
            {
                if (p.x < -5f && p.x >= -9f) h = Mathf.Max(h, (-5f - p.x) * 0.25f);
                else if (p.x < -9f && p.x >= -11f) h = Mathf.Max(h, 1f);
                else if (p.x < -11f && p.x >= -13f)
                {
                    int step = Mathf.FloorToInt((-11f - p.x) / 0.4f);
                    h = Mathf.Max(h, Mathf.Max(0f, 1f - 0.2f * (step + 1)));
                }
            }
        }
        else
        {
            if (Mathf.Abs(p.x) < 2.5f)
            {
                if (p.z < -10f && p.z >= -14f) h = Mathf.Max(h, (-10f - p.z) * 0.25f);
                else if (p.z < -14f && p.z >= -16f) h = Mathf.Max(h, 1f);
                else if (p.z < -16f && p.z >= -18f)
                {
                    int step = Mathf.FloorToInt((-16f - p.z) / 0.4f);
                    h = Mathf.Max(h, Mathf.Max(0f, 1f - 0.2f * (step + 1)));
                }
            }
        }
        return h;
    }

    void Start()
    {
        Time.captureFramerate = 60;
        cacheDir = Path.GetFullPath(Path.Combine(Application.dataPath, "..", "..", ".cache"));
        string[] args = Environment.GetCommandLineArgs();
        for (int i = 0; i + 1 < args.Length; i++)
        {
            if (args[i] == "-mode") mode = args[i + 1];
            if (args[i] == "-outdir") cacheDir = args[i + 1];
        }
        Directory.CreateDirectory(Path.Combine(cacheDir, "csv"));
        BuildCourse();
        if (mode == "preview")
        {
            foreach (string c in new[] { "front", "side", "diag" })
                conditions.Add(new Condition { body = "female", scale = 1f, drive = "speed", ik = "humanoid", camera = c });
        }
        else
        {
            foreach (var body in new[] { ("female", 1f), ("male", 1f), ("female75", 0.75f) })
                foreach (string drive in new[] { "speed", "root", "rate" })
                    conditions.Add(new Condition { body = body.Item1, scale = body.Item2, drive = drive, ik = "none", camera = "" });
            foreach (string ik in new[] { "humanoid", "rigging" })
                conditions.Add(new Condition { body = "female", scale = 1f, drive = "speed", ik = ik, camera = "" });
        }
        NextCondition();
    }

    List<Segment> MeasureTimeline()
    {
        return new List<Segment>
        {
            new Segment{name="idle", duration=5f, targetSpeed=0f, headingDeg=180f, reset=true, resetPos=Vector3.zero, resetYaw=180f},
            new Segment{name="walk", duration=6f, targetSpeed=walkSpeed, headingDeg=180f},
            new Segment{name="run", duration=6f, targetSpeed=jogSpeed, headingDeg=180f},
            new Segment{name="stop", duration=3f, targetSpeed=0f, headingDeg=180f},
            new Segment{name="turn90", duration=4f, targetSpeed=walkSpeed, headingDeg=-90f},
            new Segment{name="turn180", duration=4f, targetSpeed=walkSpeed, headingDeg=90f},
            new Segment{name="slope", duration=12f, targetSpeed=walkSpeed, headingDeg=180f, reset=true, resetPos=new Vector3(0,0,-6f), resetYaw=180f},
            new Segment{name="jump", duration=4f, targetSpeed=walkSpeed, headingDeg=180f, jump=true, reset=true, resetPos=Vector3.zero, resetYaw=180f},
            new Segment{name="crouch", duration=5f, targetSpeed=crouchSpeed, headingDeg=180f, crouch=true, reset=true, resetPos=Vector3.zero, resetYaw=180f},
        };
    }

    List<Segment> PreviewTimeline()
    {
        return new List<Segment>
        {
            new Segment{name="idle", duration=3f, targetSpeed=0f, headingDeg=180f, reset=true, resetPos=Vector3.zero, resetYaw=180f},
            new Segment{name="walk", duration=4f, targetSpeed=walkSpeed, headingDeg=180f},
            new Segment{name="run", duration=4f, targetSpeed=jogSpeed, headingDeg=180f},
            new Segment{name="stop", duration=2f, targetSpeed=0f, headingDeg=180f},
            new Segment{name="turn90", duration=4f, targetSpeed=walkSpeed, headingDeg=-90f},
            new Segment{name="slope", duration=11f, targetSpeed=walkSpeed, headingDeg=-90f},
        };
    }

    void NextCondition()
    {
        if (csv != null) { csv.Close(); csv = null; }
        condIndex++;
        if (condIndex >= conditions.Count)
        {
            Debug.Log("REPLAY_DONE mode=" + mode);
            Application.Quit();
            return;
        }
        var cond = conditions[condIndex];
        timeline = mode == "preview" ? PreviewTimeline() : MeasureTimeline();
        segIndex = -1;
        frame = 0;
        SetupCharacter(cond);
        if (mode == "preview")
        {
            captureDir = Path.Combine(cacheDir, "frames-" + cond.camera);
            Directory.CreateDirectory(captureDir);
            foreach (string f in Directory.GetFiles(captureDir)) File.Delete(f);
        }
        else
        {
            string name = cond.body + "-" + cond.drive + "-" + cond.ik + ".csv";
            csv = new StreamWriter(Path.Combine(cacheDir, "csv", name), false, new UTF8Encoding(false));
            csv.WriteLine("frame,time,segment,seg_time,body,drive,ik,target_speed,root_x,root_y,root_z,yaw_deg,speed_param,anim_speed,foot_l_x,foot_l_y,foot_l_z,foot_r_x,foot_r_y,foot_r_z,toe_l_x,toe_l_y,toe_l_z,toe_r_x,toe_r_y,toe_r_z,ground_y");
        }
        AdvanceSegment();
    }

    void SetupCharacter(Condition cond)
    {
        if (character != null) Destroy(character);
        var prefab = cond.body == "male" ? bodyB : bodyA;
        character = Instantiate(prefab);
        character.transform.localScale = Vector3.one * cond.scale;
        animator = character.GetComponent<Animator>();
        animator.runtimeAnimatorController = cond.drive == "root" ? controllerRoot : controllerSpeed;
        animator.applyRootMotion = cond.drive == "root";
        animator.cullingMode = AnimatorCullingMode.AlwaysAnimate;
        animator.speed = 1f;
        var color = cond.body == "male" ? new Color(0.85f, 0.45f, 0.2f) : new Color(0.2f, 0.55f, 0.6f);
        foreach (var r in character.GetComponentsInChildren<SkinnedMeshRenderer>())
        {
            var m = new Material(Shader.Find("Standard"));
            m.color = color;
            r.sharedMaterial = m;
            r.updateWhenOffscreen = true;
        }
        ikDriver = character.AddComponent<IkDriver>();
        ikDriver.mode = cond.ik;
        ikDriver.replayMode = mode;
        ikDriver.ankleHeight = 0.07f * cond.scale;
        if (cond.ik == "rigging") SetupRigging();
        currentSpeed = 0f;
        currentParam = 0f;
        jumpY = 0f; jumpVy = 0f; jumping = false;
    }

    void SetupRigging()
    {
        var rigGo = new GameObject("Rig");
        rigGo.transform.SetParent(character.transform, false);
        rig = rigGo.AddComponent<Rig>();
        ikLeft = MakeIk("IkLeft", HumanBodyBones.LeftUpperLeg, HumanBodyBones.LeftLowerLeg, HumanBodyBones.LeftFoot, out ikTargetLeft);
        ikRight = MakeIk("IkRight", HumanBodyBones.RightUpperLeg, HumanBodyBones.RightLowerLeg, HumanBodyBones.RightFoot, out ikTargetRight);
        var builder = character.AddComponent<RigBuilder>();
        builder.layers.Clear();
        builder.layers.Add(new RigLayer(rig, true));
        builder.Build();
    }

    TwoBoneIKConstraint MakeIk(string name, HumanBodyBones root, HumanBodyBones mid, HumanBodyBones tip, out Transform target)
    {
        var go = new GameObject(name);
        go.transform.SetParent(character.transform.Find("Rig"), false);
        var c = go.AddComponent<TwoBoneIKConstraint>();
        var targetGo = new GameObject(name + "Target");
        target = targetGo.transform;
        var hintGo = new GameObject(name + "Hint");
        var data = c.data;
        data.root = animator.GetBoneTransform(root);
        data.mid = animator.GetBoneTransform(mid);
        data.tip = animator.GetBoneTransform(tip);
        data.target = target;
        data.hint = hintGo.transform;
        data.targetPositionWeight = 1f;
        data.targetRotationWeight = 0f; // 回転目標は足骨の座標系で、ルート回転を渡すとつま先が横を向くため位置のみ
        data.hintWeight = 1f;
        c.data = data;
        c.weight = 0f;
        return c;
    }

    void AdvanceSegment()
    {
        segIndex++;
        segTime = 0f;
        if (segIndex >= timeline.Count) { NextCondition(); return; }
        var seg = timeline[segIndex];
        if (seg.reset)
        {
            character.transform.position = seg.resetPos;
            yawDeg = seg.resetYaw;
            character.transform.rotation = Quaternion.Euler(0, yawDeg + 180f, 0);
            currentSpeed = 0f;
            currentParam = 0f;
            jumpY = 0f; jumpVy = 0f; jumping = false;
        }
        animator.SetBool("Crouch", seg.crouch);
        animator.SetBool("Jump", false);
    }

    void Update()
    {
        if (character == null || segIndex < 0 || segIndex >= timeline.Count) return;
        var cond = conditions[condIndex];
        var seg = timeline[segIndex];
        segTime += Dt;
        frame++;

        // 向き: 入力方向へ角速度上限で追従
        float diff = Mathf.DeltaAngle(yawDeg, seg.headingDeg);
        float step = Mathf.Clamp(diff, -YawRate * Dt, YawRate * Dt);
        yawDeg += step;
        character.transform.rotation = Quaternion.Euler(0, yawDeg + 180f, 0);
        Vector3 forward = Quaternion.Euler(0, yawDeg, 0) * Vector3.forward;

        // 速度: 加速・減速定数で目標へ
        float rate = seg.targetSpeed > currentSpeed ? Accel : Decel;
        currentSpeed = Mathf.MoveTowards(currentSpeed, seg.targetSpeed, rate * Dt);
        float paramRate = seg.targetSpeed > currentParam ? Accel : Decel;
        currentParam = Mathf.MoveTowards(currentParam, seg.targetSpeed, paramRate * Dt);

        if (cond.drive == "root")
        {
            animator.SetFloat("Speed", currentParam);
            animator.speed = 1f;
        }
        else if (cond.drive == "rate")
        {
            float classSpeed = seg.targetSpeed > 0.01f ? seg.targetSpeed : currentSpeed;
            animator.SetFloat("Speed", classSpeed);
            animator.speed = classSpeed > 0.01f ? Mathf.Clamp(currentSpeed / classSpeed, 0.2f, 2f) : 1f;
        }
        else
        {
            animator.SetFloat("Speed", currentSpeed);
            animator.speed = 1f;
        }

        if (cond.drive != "root")
        {
            character.transform.position += forward * currentSpeed * Dt;
        }

        // ジャンプ: 垂直は物理、姿勢はクリップ
        if (seg.jump && !jumping && segTime >= 1f)
        {
            jumping = true;
            jumpVy = 3.2f;
            animator.SetBool("Jump", true);
        }
        if (jumping)
        {
            jumpVy -= 9.8f * Dt;
            jumpY += jumpVy * Dt;
            if (jumpY <= 0f && jumpVy < 0f)
            {
                jumpY = 0f;
                jumping = false;
                animator.SetBool("Jump", false);
            }
        }

        // 地面高さへ追従（水平移動は上記、root motionのYは上書き）
        Vector3 pos = character.transform.position;
        pos.y = GroundHeight(pos, mode) + jumpY;
        character.transform.position = pos;

        if (segTime >= seg.duration) AdvanceSegment();
    }

    void LateUpdate()
    {
        if (character == null || segIndex < 0 || segIndex >= timeline.Count) return;
        var cond = conditions[condIndex];
        var seg = timeline[segIndex];
        Vector3 pos = character.transform.position;
        var footL = animator.GetBoneTransform(HumanBodyBones.LeftFoot).position;
        var footR = animator.GetBoneTransform(HumanBodyBones.RightFoot).position;
        var toeL = animator.GetBoneTransform(HumanBodyBones.LeftToes).position;
        var toeR = animator.GetBoneTransform(HumanBodyBones.RightToes).position;

        if (cond.ik == "rigging" && ikLeft != null)
        {
            UpdateRigTarget(ikLeft, ikTargetLeft, footL, cond);
            UpdateRigTarget(ikRight, ikTargetRight, footR, cond);
        }

        if (csv != null)
        {
            var ci = CultureInfo.InvariantCulture;
            string F(float v) => v.ToString("F5", ci);
            csv.WriteLine(string.Join(",", new[]
            {
                frame.ToString(ci), F(frame * Dt), seg.name, F(segTime), cond.body, cond.drive, cond.ik,
                F(seg.targetSpeed), F(pos.x), F(pos.y), F(pos.z), F(yawDeg),
                F(animator.GetFloat("Speed")), F(animator.speed),
                F(footL.x), F(footL.y), F(footL.z), F(footR.x), F(footR.y), F(footR.z),
                F(toeL.x), F(toeL.y), F(toeL.z), F(toeR.x), F(toeR.y), F(toeR.z),
                F(GroundHeight(pos, mode))
            }));
        }

        if (mode == "preview") Capture(cond.camera, pos);
    }

    void UpdateRigTarget(TwoBoneIKConstraint c, Transform target, Vector3 foot, Condition cond)
    {
        float ground = GroundHeight(foot, mode);
        float ankle = 0.07f * cond.scale;
        float w = Mathf.Clamp01(1f - (foot.y - ground - ankle) / 0.12f);
        c.weight = w;
        target.position = new Vector3(foot.x, ground + ankle, foot.z);
        target.rotation = Quaternion.Euler(0, yawDeg + 180f, 0);
        // 膝ヒントは前方
        var hint = c.data.hint;
        if (hint != null)
        {
            Vector3 fwd = Quaternion.Euler(0, yawDeg, 0) * Vector3.forward;
            hint.position = foot + fwd * 0.5f + Vector3.up * 0.3f;
        }
    }

    void Capture(string cameraName, Vector3 pos)
    {
        if (cam == null)
        {
            var camGo = new GameObject("CaptureCamera");
            cam = camGo.AddComponent<Camera>();
            cam.fieldOfView = 50f;
            rt = new RenderTexture(960, 540, 24);
            tex = new Texture2D(960, 540, TextureFormat.RGB24, false);
        }
        Vector3 target = pos + Vector3.up * 1.1f;
        Vector3 offset = cameraName == "front" ? new Vector3(0, 0.35f, -3.85f)
            : cameraName == "side" ? new Vector3(3.85f, 0.35f, 0)
            : new Vector3(2.73f, 0.91f, 2.73f);
        cam.transform.position = target + offset;
        cam.transform.LookAt(target);
        cam.targetTexture = rt;
        cam.Render();
        RenderTexture.active = rt;
        tex.ReadPixels(new Rect(0, 0, 960, 540), 0, 0);
        tex.Apply();
        RenderTexture.active = null;
        string path = Path.Combine(captureDir, "frame" + frame.ToString("D8") + ".jpg");
        File.WriteAllBytes(path, tex.EncodeToJPG(88));
    }

    void BuildCourse()
    {
        var lightGo = new GameObject("Sun");
        var li = lightGo.AddComponent<Light>();
        li.type = LightType.Directional;
        li.intensity = 0.9f;
        li.shadows = LightShadows.Soft;
        lightGo.transform.rotation = Quaternion.Euler(50, -30, 0);
        RenderSettings.ambientLight = new Color(0.35f, 0.35f, 0.4f);

        // 格子地面（足滑りを目視できるよう0.5m格子）
        var ground = GameObject.CreatePrimitive(PrimitiveType.Plane);
        ground.transform.localScale = new Vector3(12, 1, 12);
        ground.transform.position = new Vector3(0, -0.01f, -10);
        var gridTex = new Texture2D(2, 2);
        gridTex.SetPixels(new[] { new Color(0.85f, 0.85f, 0.87f), new Color(0.55f, 0.57f, 0.62f), new Color(0.55f, 0.57f, 0.62f), new Color(0.85f, 0.85f, 0.87f) });
        gridTex.filterMode = FilterMode.Point;
        gridTex.wrapMode = TextureWrapMode.Repeat;
        gridTex.Apply();
        var gm = new Material(Shader.Find("Standard"));
        gm.mainTexture = gridTex;
        gm.mainTextureScale = new Vector2(120, 120);
        ground.GetComponent<Renderer>().sharedMaterial = gm;
        Destroy(ground.GetComponent<Collider>());

        var rampMat = new Material(Shader.Find("Standard"));
        rampMat.color = new Color(0.42f, 0.45f, 0.5f);
        var edgeMat = new Material(Shader.Find("Standard"));
        edgeMat.color = new Color(0.15f, 0.16f, 0.18f);
        if (mode == "preview")
        {
            // 坂: x -5..-9 で高さ0→1、台 -9..-11、階段 -11..-13
            AddBox(new Vector3(-7, 0.45f, -25), new Vector3(4.12f, 0.1f, 4), rampMat, new Vector3(0, 0, -14.04f));
            AddBox(new Vector3(-10, 0.5f, -25), new Vector3(2, 1, 4), rampMat, Vector3.zero);
            for (int i = 0; i < 5; i++)
            {
                float top = 1f - 0.2f * (i + 1);
                AddBox(new Vector3(-11.2f - 0.4f * i, top / 2f, -25),
                    new Vector3(0.4f, top, 4), rampMat, Vector3.zero);
                // 段鼻の濃色ストリップ（踏面と蹴上げの境目を見せる）
                AddBox(new Vector3(-11.03f - 0.4f * i, top - 0.025f, -25),
                    new Vector3(0.06f, 0.05f, 4), edgeMat, Vector3.zero);
            }
        }
        else
        {
            AddBox(new Vector3(0, 0.45f, -12), new Vector3(5, 0.1f, 4.12f), rampMat, new Vector3(14.04f, 0, 0));
            AddBox(new Vector3(0, 0.5f, -15), new Vector3(5, 1, 2), rampMat, Vector3.zero);
            for (int i = 0; i < 5; i++)
                AddBox(new Vector3(0, (1f - 0.2f * (i + 1)) / 2f, -16.2f - 0.4f * i),
                    new Vector3(5, 1f - 0.2f * (i + 1), 0.4f), rampMat, Vector3.zero);
        }
    }

    void AddBox(Vector3 pos, Vector3 scale, Material mat, Vector3 euler)
    {
        var box = GameObject.CreatePrimitive(PrimitiveType.Cube);
        box.transform.position = pos;
        box.transform.localScale = scale;
        box.transform.rotation = Quaternion.Euler(euler);
        box.GetComponent<Renderer>().sharedMaterial = mat;
        Destroy(box.GetComponent<Collider>()); // 見た目のみ。当たり判定は地面高さ関数
    }
}

// Humanoid内蔵IK（地形適応のみ。接地した足のXZ固定はしない）
public class IkDriver : MonoBehaviour
{
    public string mode = "none";
    public string replayMode = "measure";
    public float ankleHeight = 0.07f;

    void OnAnimatorIK(int layer)
    {
        if (mode != "humanoid") return;
        var an = GetComponent<Animator>();
        Apply(an, AvatarIKGoal.LeftFoot, HumanBodyBones.LeftFoot);
        Apply(an, AvatarIKGoal.RightFoot, HumanBodyBones.RightFoot);
    }

    void Apply(Animator an, AvatarIKGoal goal, HumanBodyBones bone)
    {
        Vector3 foot = an.GetBoneTransform(bone).position;
        float ground = Replay.GroundHeight(foot, replayMode);
        float w = Mathf.Clamp01(1f - (foot.y - ground - ankleHeight) / 0.12f);
        an.SetIKPositionWeight(goal, w);
        an.SetIKPosition(goal, new Vector3(foot.x, ground + ankleHeight, foot.z));
        // 回転はアニメーションのままにする。IK goalの回転は足側の座標系の量で、
        // ルート回転（進行方向+180度）を渡すと接地足のつま先が後方斜めを向く（実測137〜156度）
        an.SetIKRotationWeight(goal, 0f);
    }
}
