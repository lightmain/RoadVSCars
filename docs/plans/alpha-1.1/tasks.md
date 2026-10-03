# 任务：Alpha 1.1 车辆动力学与赛车线

所有行为任务遵循 RED、GREEN、REFACTOR。单个任务最多修改五个文件；
实现时如预计超限，必须先继续拆分。

## 阶段 1：确定性基准

### 任务 1：定义基准指标

**说明：** 增加纯指标汇总逻辑，用于稳定性和控制器对比。

**验收标准：**
- [ ] 先为横向误差 RMS/峰值、角速度峰值、落地恢复时间、失败分类和
  耗时百分位数编写失败测试。
- [ ] 空数据、非法数据和非有限采样返回明确失败结果。
- [ ] 指标名称和单位稳定，并在代码中说明。

**验证：**
- [ ] 指标专项测试通过。
- [ ] `git diff --check` 通过。

**依赖：** 无

**预计涉及文件：**
- `Scripts/Driving/vehicle_benchmark_metrics.gd`
- `tests/driving/vehicle_benchmark_metrics_test.gd`

**规模：** 小

### 任务 2：增加确定性场景运行器

**说明：** 增加固定种子和固定记录窗口的直道、持续弯、S 弯、飞坡
落地和动态道路长跑场景。

**验收标准：**
- [ ] 先为场景标识、输入和结束条件的确定性编写失败测试。
- [ ] 运行器向 `user://benchmarks/` 输出机器可读结果。
- [ ] 场景搭建不修改生产车辆调参。
- [ ] 结果包含 commit、引擎、平台、物理频率、种子、控制器、车辆实现
  和 Profile。

**验证：**
- [ ] 场景契约测试通过。
- [ ] 每个场景都能无头启动并正常结束。

**依赖：** 任务 1

**预计涉及文件：**
- `Scripts/Driving/vehicle_benchmark_scenarios.gd`
- `Scenes/Benchmarks/vehicle_benchmark.gd`
- `Scenes/Benchmarks/vehicle_benchmark.tscn`
- `tests/driving/vehicle_benchmark_test.gd`

**规模：** 中

### 任务 3：记录 Alpha 1.0 原生基线

**说明：** 在不修改原生车辆、道路碰撞和 60 Hz 物理行为的前提下运行
新基准，并锁定阈值与结果。

**验收标准：**
- [ ] 每个场景至少运行三次。
- [ ] 记录中位数、最差结果和失败次数。
- [ ] 在阶段 2 调参前锁定验收阈值。
- [ ] 原始生成文件不进入 Git。

**验证：**
- [ ] 相同种子的重复运行输入一致，结果处于记录的容差内。
- [ ] 基线文档明确引用 tag `alpha-1.0`。

**依赖：** 任务 2

**预计涉及文件：**
- `docs/plans/alpha-1.1/baseline.md`
- `docs/plans/alpha-1.1/checklist.md`

**规模：** 小

### 检查点 1

- [ ] 基准协议和阈值已锁定。
- [ ] 完整 GdUnit 和无头导入通过。
- [ ] 阶段 1 审查问题已解决。

## 阶段 2：道路接触与原生能力上限

### 任务 4：定义碰撞块与 120 Hz 行为

**说明：** 为碰撞块拓扑、清理和项目物理频率增加失败测试。

**验收标准：**
- [ ] 测试要求物理频率为 120 Hz。
- [ ] 测试要求连续顶面三角形、相邻块共享边界且无内部竖直端面。
- [ ] 测试覆盖未完成的活动尾块和清理边界。

**验证：**
- [ ] 新测试在逐路段碰撞实现上呈 RED。

**依赖：** 任务 3

**预计涉及文件：**
- `tests/driving/road_collision_chunk_test.gd`
- `tests/driving/dynamic_road_test.gd`

**规模：** 小

### 任务 5：实现分块静态道路碰撞

**说明：** 设置 120 Hz，并用连续顶面构成的有界静态凹面碰撞块替代
逐段凸体，同时保留原可视网格。

**验收标准：**
- [ ] 活动尾块更新和已完成块的工作量、内存均有界。
- [ ] 相邻块使用完全相同的边界顶点。
- [ ] 只清理完整落后于保留距离的碰撞块。
- [ ] 路径、网格和碰撞保持同一坐标空间。

**验证：**
- [ ] 任务 4 测试通过。
- [ ] 无头导入和完整 GdUnit 通过。
- [ ] 记录活动尾块重建的 profiler 成本。

**依赖：** 任务 4

**预计涉及文件：**
- `project.godot`
- `Scenes/Levels/dynamic_road.gd`
- `Scripts/Driving/road_collision_chunk.gd`
- `tests/driving/road_collision_chunk_test.gd`
- `tests/driving/dynamic_road_test.gd`

**规模：** 中

### 任务 6：量化原生车辆能力上限

**说明：** 重跑已锁定协议，只进行一次有边界的原生调参，并记录原生
节点能否通过 V2 门槛。

**验收标准：**
- [ ] 结果能区分 120 Hz/碰撞改进与可选调参的影响。
- [ ] 记录全部调参值和理由。
- [ ] 结论明确为“通过”“失败”或“无法判断”，并附指标证据。
- [ ] 不把进一步原生车辆重构加入范围。

**验证：**
- [ ] 每个场景汇总三次运行。
- [ ] 既有原生车辆测试保持通过。

**依赖：** 任务 5

**预计涉及文件：**
- `Scenes/Entities/BasicVehicle.tscn`
- `docs/plans/alpha-1.1/native-vehicle-ceiling.md`
- `docs/plans/alpha-1.1/checklist.md`

**规模：** 小

### 检查点 2

- [ ] 道路碰撞和 120 Hz 通过自动与运行时验证。
- [ ] 原生能力结论已记录。
- [ ] 阶段 2 审查问题已解决。

## 阶段 3：VehicleProfile 与 ArcadeVehicleV2

### 任务 7：增加 VehicleProfile

**说明：** 先定义不可变车辆调参数据及其校验，再接入场景。

**验收标准：**
- [ ] 先为质量、几何、悬挂、轮胎、动力、转向、空气动力和辅助参数的
  缺失/非法值编写失败测试。
- [ ] 校验结果给出具体字段错误。
- [ ] 平衡 Profile 能作为类型化资源加载并通过校验。

**验证：**
- [ ] Profile 专项测试通过。
- [ ] Profile 能通过 Godot 资源系统往返加载。

**依赖：** 检查点 2

**预计涉及文件：**
- `Scripts/Driving/vehicle_profile.gd`
- `Scripts/Driving/vehicle_profile_validator.gd`
- `Resources/Vehicles/trackmania_balanced.tres`
- `tests/driving/vehicle_profile_test.gd`

**规模：** 中

### 任务 8：抽离共享车辆契约

**说明：** 让原生和 V2 根节点共享车队、UI、相机、生命周期、命令和
遥测行为，同时不改变原生驾驶输出。

**验收标准：**
- [ ] 契约测试在抽离前失败、抽离后通过。
- [ ] 车队与 UI 改用共享类型。
- [ ] 原生专用属性只在 `BasicVehicle` 内访问。
- [ ] 既有相机、遥测、手动控制、选择和越界行为不变。

**验证：**
- [ ] 车队/UI 集成测试通过。
- [ ] 原生基准结果仍处于已锁定的重复运行容差内。

**依赖：** 任务 7

**预计涉及文件：**
- `Scenes/Entities/drive_vehicle_3d.gd`
- `Scenes/Entities/basic_vehicle.gd`
- `Scenes/Levels/vehicle_fleet.gd`
- `Scenes/Temp/ui.gd`
- `tests/driving/vehicle_fleet_test.gd`

**规模：** 中

### 任务 9：定义并实现 Arcade 动力学数学

**说明：** 增加车轮悬挂、轮胎力、转向、制动、空气动力和稳定辅助的
纯计算。

**验收标准：**
- [ ] 每项行为先有 RED 测试。
- [ ] 零压缩、零速度、腾空、反向速度和非法输入都保持有限。
- [ ] 轮胎力受法向载荷和 Profile 抓地力限制。
- [ ] 弹簧/阻尼力不会把车轮拉向道路。
- [ ] 空气动力与辅助输出遵守配置上限。

**验证：**
- [ ] 动力学专项测试通过。
- [ ] 基准热路径不存在持续堆分配增长。

**依赖：** 任务 7

**预计涉及文件：**
- `Scripts/Driving/arcade_vehicle_math.gd`
- `tests/driving/arcade_vehicle_math_test.gd`

**规模：** 中

### 任务 10：构建 ArcadeVehicleV2 场景

**说明：** 使用已测试数学实现自定义刚体、四个车轮探针、力施加和
可视车轮定位。

**验收标准：**
- [ ] V2 场景测试先呈 RED。
- [ ] 不使用 `VehicleWheel3D` 或原生车辆力。
- [ ] 在四个配置车轮位置分别施力。
- [ ] 物理命令仅在固定物理步采样和施加。
- [ ] 腾空与落地状态切换确定且有界。

**验证：**
- [ ] V2 场景契约测试通过。
- [ ] 直道和飞坡场景无非有限状态并正常结束。
- [ ] 无头导入通过。

**依赖：** 任务 8、9

**预计涉及文件：**
- `Scenes/Entities/arcade_vehicle_v2.gd`
- `Scenes/Entities/ArcadeVehicleV2.tscn`
- `Scenes/Entities/arcade_wheel_probe.gd`
- `tests/driving/arcade_vehicle_v2_test.gd`

**规模：** 大

### 任务 11：接入车队、UI 与 Profile

**说明：** 让车队可实例化任一车辆实现，并保留现有用户行为。

**验收标准：**
- [ ] 车辆实现和 Profile 可在编辑器中选择。
- [ ] V2 发出既有遥测值及基准诊断值。
- [ ] 两种实现都支持相机、观察切换、存活状态、UI 重绑定、清理和
  手动控制。
- [ ] 无需改代码即可重新选择 `BasicVehicle`。

**验证：**
- [ ] 每种实现各运行一遍集成测试。
- [ ] V2 能完成阶段 1 的五类场景。

**依赖：** 任务 10

**预计涉及文件：**
- `Scenes/Levels/vehicle_fleet.gd`
- `Scenes/Levels/level.tscn`
- `Scenes/Temp/ui.gd`
- `tests/driving/vehicle_fleet_test.gd`
- `tests/driving/vehicle_benchmark_test.gd`

**规模：** 中

### 检查点 3

- [ ] V2 通过稳定性和落地替换门槛。
- [ ] 原生与 V2 可独立选择。
- [ ] 完整 GdUnit 和无头导入通过。
- [ ] 阶段 3 审查问题已解决。

## 阶段 4：赛车线与控制器

### 任务 12：增加有符号曲率和道路坐标

**说明：** 扩展路径数据以表达转弯方向和稳定 `(s, d)` 投影，同时保持
旧消费者兼容。

**验收标准：**
- [x] 先为镜像左右曲率和有符号横向偏移编写失败测试。
- [x] 现有 `curvature` 保持非负。
- [x] `signed_curvature` 与 `d` 使用统一且有文档的符号约定。
- [x] 路径裁剪后投影仍连续。

**验证：**
- [x] 直道、左弯、右弯、S 弯和退化输入测试通过。

**依赖：** 检查点 3

**预计涉及文件：**
- `Scripts/Driving/road_path.gd`
- `Scripts/Driving/vehicle_control.gd`
- `tests/driving/road_path_test.gd`
- `tests/driving/vehicle_control_test.gd`

**规模：** 中

### 任务 13：实现滚动赛车线规划器

**说明：** 识别可见弯道并生成平滑、有边界的外-内-外轨迹。

**验收标准：**
- [x] 左弯、右弯、S 弯、边界、连续性和不完整前视先有 RED 测试。
- [x] 每个偏移边界都包含车辆半宽与安全距离。
- [x] 偏移量及其变化率受限，不产生目标跳变。
- [x] 不完整弯道平滑回归中心线。
- [x] 赛车线模式替代固定随机横向偏移。

**验证：**
- [x] 赛车线专项测试通过。
- [ ] 可视调试结果确认弯心和偏移方向正确。

**依赖：** 任务 12

**预计涉及文件：**
- `Scripts/Driving/racing_line_planner.gd`
- `Scripts/Driving/road_path.gd`
- `tests/driving/racing_line_planner_test.gd`
- `Scenes/Benchmarks/vehicle_benchmark.gd`

**规模：** 中

### 任务 14：统一控制器并增加前馈+反馈

**说明：** 定义单一控制器契约，适配 Pure Pursuit，并增加曲率前馈加
横向/航向误差反馈方案。

**验收标准：**
- [x] 两种控制器运行相同的契约测试。
- [x] 输出有限、有界，油门与刹车互斥。
- [x] 前馈转向符合有符号曲率方向。
- [ ] 反馈能从横向和航向误差收敛，且无持续转向抖动。

**验证：**
- [x] 控制器测试通过。
- [ ] 两种控制器都完成直道、持续弯和 S 弯场景。

**依赖：** 任务 13

**预计涉及文件：**
- `Scripts/Driving/path_controller.gd`
- `Scripts/Driving/pure_pursuit_controller.gd`
- `Scripts/Driving/feedforward_feedback_controller.gd`
- `Scenes/Entities/basic_ai.gd`
- `tests/driving/path_controller_test.gd`

**规模：** 中

### 任务 15：增加有界 MPC 原型

**说明：** 实现确定性的有限时域运动学自行车预测，并严格限制时域、
候选数量、更新间隔和代价项。

**验收标准：**
- [x] 预测、命令限幅、确定性选择和非法输入先有失败测试。
- [x] 搜索工作量严格受配置上限约束。
- [x] 规划更新之间稳定保持或插值命令。
- [x] 代价项覆盖路径误差、航向误差、控制量、转向变化率、速度误差和
  道路边缘惩罚。
- [x] 不增加外部求解器或 RL 依赖。

**验证：**
- [x] MPC 单元测试通过。
- [x] 场景结果记录规划耗时和候选数量。

**依赖：** 任务 14

**预计涉及文件：**
- `Scripts/Driving/mpc_path_controller.gd`
- `Scripts/Driving/kinematic_bicycle_model.gd`
- `Scenes/Entities/basic_ai.gd`
- `tests/driving/mpc_path_controller_test.gd`

**规模：** 大

### 检查点 4

- [x] 三种控制器使用同一轨迹契约。
- [x] 赛车线通过左弯、右弯和 S 弯几何检查。
- [x] 完整 GdUnit 和无头导入通过。
- [x] 阶段 4 审查问题已解决。

场景驾驶、可视调试与规划耗时落盘留在阶段 5；阶段 4 不新增依赖真实
物理运行的自动测试。

## 阶段 5：选择与发布

### 任务 16：运行控制器对比

**说明：** 用锁定的 V2 场景运行全部控制器并形成决策记录。

**验收标准：**
- [x] 全部控制器使用相同 Profile、轨迹、种子和场景。
- [ ] 每个场景三次运行，报告中位数和最差结果。
- [ ] 结果包含稳定性、精度、恢复、用时、失败和 p95 物理/规划成本。
- [ ] 默认控制器与未选方案均有数据依据。

**验证：**
- [x] 记录命令可复现结果表。
- [ ] 超过 120 Hz 预算的控制器不被选为默认。

首轮直道、持续弯和 S 弯结果见
[`controller-comparison.md`](controller-comparison.md)。飞坡、长跑、20
车压力和最终默认选择仍待完成，因此任务 16 尚未关闭。

**依赖：** 任务 15

**预计涉及文件：**
- `Scenes/Benchmarks/vehicle_benchmark.gd`
- `docs/plans/alpha-1.1/controller-comparison.md`
- `docs/plans/alpha-1.1/checklist.md`

**规模：** 中

### 任务 17：加固选定配置

**说明：** 设置选定的车辆/控制器默认值，完成单车长跑和 20 车压力
验证。

**验收标准：**
- [ ] 选定 V2 配置通过全部替换门槛。
- [ ] 车队超预算时错开或降低规划频率。
- [ ] 原生模式仍可正常回退。
- [ ] UI、相机、手动控制、碰撞和清理无回归。

**验证：**
- [ ] 完整自动测试和无头导入通过。
- [ ] 在 `checklist.md` 记录手工场景结果。
- [ ] 最终代码审查无未解决的必改问题。

**依赖：** 任务 16

**预计涉及文件：**
- `Scenes/Levels/level.tscn`
- `Scenes/Levels/vehicle_fleet.gd`
- `Scenes/Entities/ArcadeVehicleV2.tscn`
- `Resources/Vehicles/trackmania_balanced.tres`
- `docs/plans/alpha-1.1/checklist.md`

**规模：** 中

### 任务 18：发布 Alpha 1.1

**说明：** 只在任务 17 获得批准后整理发布记录。

**验收标准：**
- [ ] `VERSION` 从 `alpha-1.0` 更新为 `alpha-1.1`。
- [ ] `CHANGELOG.md` 总结已验证行为和已知限制。
- [ ] 全部 alpha-1.1 文档完成。
- [ ] 发布提交创建 annotated tag `alpha-1.1`。

**验证：**
- [ ] tag 指向发布提交。
- [ ] 发布后工作区干净。

**依赖：** 任务 17，且用户明确批准发布

**预计涉及文件：**
- `VERSION`
- `CHANGELOG.md`
- `docs/plans/alpha-1.1/checklist.md`

**规模：** 小

### 检查点 5

- [ ] `alpha-1.1` 验收清单完成。
- [ ] 发布提交和 annotated tag 已核验。
